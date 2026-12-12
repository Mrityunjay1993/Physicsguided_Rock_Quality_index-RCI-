function Q = readSEQ(file, varargin)
%IRT.READSEQ  Read a FLIR .seq radiometric video into a temperature stack.
%   Q = irt.readSEQ(FILE) reads every frame of a FLIR .seq file (as recorded
%   by ResearchIR / Thermal Studio / FLIR A- and T-series cameras) and returns
%   pixel temperatures. The file is streamed frame by frame, so only the
%   frames you request are held in memory.
%
%   Output struct Q:
%     Temp       HxWxN temperature stack (single by default), deg C
%     Time       Nx1 capture time per frame (datenum, camera local time)
%     t          Nx1 elapsed time in seconds from the first frame read
%     TimeSource 'timestamp' | 'framerate' | 'index'
%     Frames     indices of the frames read (into the file)
%     NumFramesInFile, FrameRate, Meta (first frame), Params, Units, File
%     Raw        HxWxN uint16 raw counts (only with 'ReturnRaw', true)
%
%   Options (plus all radiometric overrides of irt.readFLIR):
%     'Frames'     vector of frame indices, e.g. 1:10:2000 (default: all)
%     'Class'      'single' (default) | 'double'
%     'ReturnRaw'  false (default) | true
%     'Verbose'    true (default) | false
%
%   Note: compressed FLIR .csq files are not supported (JPEG-LS frames);
%   export them to .seq / radiometric JPEG / .csv first.
%
%   See also irt.readSequence, irt.readFLIR

p = inputParser;
p.FunctionName = 'irt.readSEQ';
irt.internal.addReadParams(p);
p.addParameter('Frames', []);
p.addParameter('Class', 'single');
p.addParameter('ReturnRaw', false);
p.addParameter('Verbose', true);
p.parse(varargin{:});
opt = p.Results;
file = char(file);

info = dir(file);
if isempty(info)
    error('irt:readSEQ:notFound', 'File not found: %s', file);
end
fileSize = info(1).bytes;
fid = fopen(file, 'r');
if fid < 0
    error('irt:readSEQ:open', 'Cannot open %s', file);
end
closer = onCleanup(@() fclose(fid));

% ---- 1) index the frames (reads only headers + record directories)
starts = zeros(0, 1);
lens = zeros(0, 1);
pos = 0;
while pos + 64 <= fileSize
    L = frameLengthAt(fid, pos, fileSize);
    if L > 0
        starts(end + 1, 1) = pos; %#ok<AGROW>
        lens(end + 1, 1) = L;     %#ok<AGROW>
        pos = pos + L;
    else
        pos = findNextFrame(fid, pos + 1, fileSize);
        if pos < 0
            break
        end
    end
end
nAll = numel(starts);
if nAll == 0
    error('irt:readSEQ:noFrames', 'No FLIR frames found in %s.', file);
end

frames = opt.Frames;
if isempty(frames)
    frames = 1:nAll;
end
frames = frames(:).';
if any(frames < 1 | frames > nAll | frames ~= round(frames))
    error('irt:readSEQ:frames', 'Frame indices must be integers between 1 and %d.', nAll);
end
N = numel(frames);
if opt.Verbose
    fprintf('irt.readSEQ: %d frames in file, reading %d ...\n', nAll, N);
end

% ---- 2) decode the requested frames
lut = [];
key = [];
Time = NaN(N, 1);
for k = 1:N
    fseek(fid, starts(frames(k)), 'bof');
    b = fread(fid, lens(frames(k)), '*uint8');
    F = irt.parseFFF(b, 'ByteSwap', opt.ByteSwap);
    if k == 1
        [H, W] = size(F.Raw);
        Temp = zeros(H, W, N, opt.Class);
        if opt.ReturnRaw
            Raw = zeros(H, W, N, 'uint16');
        end
        Meta = F.Meta;
    elseif ~isequal(size(F.Raw), [H, W])
        error('irt:readSEQ:size', 'Frame %d has a different size from frame %d.', frames(k), frames(1));
    end
    newKey = irt.internal.paramKey(F.Meta, opt);
    if isempty(lut) || ~isequal(newKey, key)
        P = irt.internal.buildParams(F.Meta, opt);
        lut = irt.internal.tempLUT(P, opt.Units);
        key = newKey;
    end
    Temp(:, :, k) = reshape(lut(double(F.Raw) + 1), H, W);
    if opt.ReturnRaw
        Raw(:, :, k) = F.Raw;
    end
    Time(k) = F.Meta.DateTime;
    if opt.Verbose && (mod(k, 200) == 0 || k == N)
        fprintf('  %d / %d frames\n', k, N);
    end
end

Q = struct();
Q.File = file;
Q.Source = 'seq';
Q.Temp = Temp;
Q.Time = Time;
[Q.t, Q.TimeSource] = elapsedTime(Time, frames, Meta.FrameRate);
Q.Frames = frames(:);
Q.NumFramesInFile = nAll;
Q.FrameRate = Meta.FrameRate;
Q.Meta = Meta;
Q.Params = P;
Q.Units = upper(char(opt.Units));
if opt.ReturnRaw
    Q.Raw = Raw;
end
end

% =====================================================================
function L = frameLengthAt(fid, pos, fileSize)
% Length in bytes of the FFF frame starting at POS, or 0 if none starts there.
rd = @irt.internal.rd;
L = 0;
if fseek(fid, pos, 'bof') ~= 0
    return
end
h = fread(fid, 64, '*uint8');
if numel(h) < 64 || ~any(strcmp(char(h(1:3).'), {'FFF', 'AFF'})) || h(4) ~= 0
    return
end
be = true;
ver = double(rd(h, 20, 'uint32', 1, be));
if ~(ver >= 100 && ver < 200)
    be = false;
    ver = double(rd(h, 20, 'uint32', 1, be));
    if ~(ver >= 100 && ver < 200)
        return
    end
end
dirOff = double(rd(h, 24, 'uint32', 1, be));
nEnt   = double(rd(h, 28, 'uint32', 1, be));
if nEnt < 1 || nEnt > 4096 || pos + dirOff + 32 * nEnt > fileSize
    return
end
fseek(fid, pos + dirOff, 'bof');
d = fread(fid, 32 * nEnt, '*uint8');
len = dirOff + 32 * nEnt;
for k = 0:nEnt - 1
    if double(rd(d, 32 * k, 'uint16', 1, be)) == 0
        continue
    end
    off = double(rd(d, 32 * k + 12, 'uint32', 1, be));
    rl  = double(rd(d, 32 * k + 16, 'uint32', 1, be));
    len = max(len, off + rl);
end
if pos + len <= fileSize
    L = len;
end
end

% =====================================================================
function nxt = findNextFrame(fid, from, fileSize)
% Scan forward for the next valid "FFF\0" frame header (handles padding).
nxt = -1;
chunk = 8 * 2^20;
pos = from;
magic = ['FFF', char(0)];
while pos < fileSize - 64
    fseek(fid, pos, 'bof');
    b = fread(fid, min(chunk, fileSize - pos), '*uint8');
    hits = strfind(char(b.'), magic);
    for h = hits
        cand = pos + h - 1;
        if frameLengthAt(fid, cand, fileSize) > 0
            nxt = cand;
            return
        end
    end
    if numel(b) < chunk
        break
    end
    pos = pos + chunk - 3;
end
end

% =====================================================================
function [t, src] = elapsedTime(Time, frames, fr)
Time = Time(:);
if all(isfinite(Time)) && numel(Time) > 1 && any(diff(Time) ~= 0)
    t = (Time - Time(1)) * 86400;
    src = 'timestamp';
elseif ~isnan(fr) && fr > 0
    t = (frames(:) - frames(1)) / fr;
    src = 'framerate';
else
    t = frames(:) - frames(1);
    src = 'index';
end
end
