function info = aviInfo(file)
%IRT.AVIINFO  Inspect an AVI video: size, bit depth, codec, frame rate, frames.
%   INFO = irt.aviInfo(FILE) reads the AVI headers and indexes every video
%   frame without decoding the images. Works for files larger than 4 GB
%   (OpenDML / AVI 2.0, as written by FLIR ResearchIR and most recorders)
%   and for truncated recordings (frames up to the cut are kept).
%
%   INFO fields:
%     Width, Height, BitCount     image size and bits per pixel (8, 16, 24, 32)
%     Codec                       'RAW' for uncompressed DIB, otherwise the
%                                 four-character code (e.g. 'Y800', 'MJPG')
%     Uncompressed                true if frames can be read bit-exactly
%     IsGray, IsIndexed           8/16-bit grey, or 8-bit with a colour palette
%     Palette                     Kx3 colour table (0-255) of 8-bit videos
%     FrameRate, NumFrames        frames per second, number of video frames
%     Duration                    seconds
%     FrameOffsets, FrameSizes    position and size of each frame in the file
%     TopDown, Stride             row order and bytes per row
%
%   See also irt.readAVI, irt.aviExtract

file = char(file);
d = dir(file);
if isempty(d)
    error('irt:avi:notFound', 'File not found: %s', file);
end
fileSize = d(1).bytes;
fid = fopen(file, 'r', 'ieee-le');
if fid < 0
    error('irt:avi:open', 'Cannot open %s', file);
end
closer = onCleanup(@() fclose(fid));
hdr = fread(fid, 12, '*uint8').';
if numel(hdr) < 12 || ~strcmp(char(hdr(1:4)), 'RIFF') || ~strcmp(char(hdr(9:12)), 'AVI ')
    error('irt:avi:format', '%s is not an AVI (RIFF) file.', file);
end

st = struct('streams', {{}}, 'vid', -1, 'avih', [], 'offsets', zeros(0, 1), ...
            'sizes', zeros(0, 1), 'ids', {{}});
% top level: RIFF 'AVI ' followed by optional RIFF 'AVIX' extensions (OpenDML)
pos = 0;
while pos + 12 <= fileSize
    fseek(fid, pos, 'bof');
    id = char(fread(fid, 4, '*uint8').');
    sz = double(fread(fid, 1, 'uint32'));
    if ~strcmp(id, 'RIFF')
        break
    end
    stop = min(fileSize, pos + 8 + sz);
    if sz == 0, stop = fileSize; end
    st = scanList(fid, pos + 12, stop, st, fileSize);
    pos = pos + 8 + sz + mod(sz, 2);
    if sz == 0, break; end
end
if st.vid < 0
    error('irt:avi:noVideo', 'No video stream found in %s', file);
end

s = st.streams{st.vid + 1};
bi = s.strf(:).';
info = struct();
info.File = file;
info.Width = double(typecast(bi(5:8), 'int32'));
h = double(typecast(bi(9:12), 'int32'));
info.Height = abs(h);
info.BitCount = double(typecast(bi(15:16), 'uint16'));
comp = bi(17:20);
cval = double(typecast(comp, 'uint32'));
if cval == 0 || cval == 3
    info.Codec = 'RAW';                          % BI_RGB / BI_BITFIELDS
    fourcc = '';
else
    fourcc = char(comp);
    info.Codec = fourcc;
end
rawFourcc = {'Y800', 'Y8  ', 'GREY', 'Y16 ', ['Y1', char(0), char(16)], 'B16g', 'Y8', 'RAW '};
info.Uncompressed = strcmp(info.Codec, 'RAW') || any(strcmp(fourcc, rawFourcc)) || ...
                    any(strcmp(deblank(fourcc), {'Y8', 'Y800', 'GREY'}));
info.FourCC = fourcc;
% row order: DIB (BI_RGB) with positive height is stored bottom-up
info.TopDown = ~strcmp(info.Codec, 'RAW') || h < 0;
% palette for <= 8-bit DIBs
info.Palette = [];
biSize = double(typecast(bi(1:4), 'uint32'));
nClr = double(typecast(bi(33:36), 'uint32'));
if info.BitCount <= 8 && numel(bi) > biSize
    if nClr == 0, nClr = 2 ^ info.BitCount; end
    q = bi(biSize + 1:end);
    nClr = min(nClr, floor(numel(q) / 4));
    q = reshape(double(q(1:4 * nClr)), 4, nClr).';
    info.Palette = q(:, [3 2 1]);                % BGRA -> RGB
end
info.IsIndexed = ~isempty(info.Palette) && ...
    any(any(abs(info.Palette - repmat((0:size(info.Palette, 1) - 1).' * 255 / max(1, size(info.Palette, 1) - 1), 1, 3)) > 1));
info.IsGray = (info.BitCount == 8 && ~info.IsIndexed) || info.BitCount == 16;
% timing
sh = s.strh(:).';
scale = double(typecast(sh(21:24), 'uint32'));
rate = double(typecast(sh(25:28), 'uint32'));
if scale > 0 && rate > 0
    info.FrameRate = rate / scale;
elseif ~isempty(st.avih) && typecast(st.avih(1:4).', 'uint32') > 0
    info.FrameRate = 1e6 / double(typecast(st.avih(1:4).', 'uint32'));
else
    info.FrameRate = NaN;
end
keep = st.sizes > 0;                             % empty chunks = dropped/duplicate frames
info.FrameOffsets = st.offsets(keep);
info.FrameSizes = st.sizes(keep);
info.NumFrames = numel(info.FrameOffsets);
info.Duration = info.NumFrames / info.FrameRate;
bpp = info.BitCount / 8;
info.Stride = 4 * ceil(info.Width * info.BitCount / 32);   % DIB rows are 4-byte aligned
if info.Uncompressed && info.NumFrames > 0
    sz1 = info.FrameSizes(1);
    if mod(sz1, info.Height) == 0 && sz1 / info.Height >= info.Width * bpp
        info.Stride = sz1 / info.Height;          % trust the actual frame size
    end
end
if info.Uncompressed && info.NumFrames > 0
    full = info.FrameSizes >= info.Stride * info.Height;   % drop a cut-off last frame
    if ~all(full)
        info.FrameOffsets = info.FrameOffsets(full);
        info.FrameSizes = info.FrameSizes(full);
        info.NumFrames = numel(info.FrameOffsets);
        info.Duration = info.NumFrames / info.FrameRate;
        info.DroppedIncomplete = sum(~full);
    end
end
if ~isfield(info, 'DroppedIncomplete'), info.DroppedIncomplete = 0; end
info.FileSize = fileSize;
end

% =====================================================================
function st = scanList(fid, pos, stop, st, fileSize)
while pos + 8 <= stop
    fseek(fid, pos, 'bof');
    id = char(fread(fid, 4, '*uint8').');
    sz = double(fread(fid, 1, 'uint32'));
    if numel(id) < 4 || isempty(sz)
        break
    end
    dataPos = pos + 8;
    if dataPos + sz > fileSize                   % truncated recording
        sz = fileSize - dataPos;
    end
    if strcmp(id, 'LIST')
        typ = char(fread(fid, 4, '*uint8').');
        switch typ
            case {'hdrl', 'movi', 'rec '}
                st = scanList(fid, dataPos + 4, dataPos + sz, st, fileSize);
            case 'strl'
                st = parseStrl(fid, dataPos + 4, dataPos + sz, st);
        end
    elseif strcmp(id, 'avih')
        st.avih = fread(fid, min(sz, 56), '*uint8');
    elseif st.vid >= 0 && numel(id) == 4 && strcmp(id(1:2), sprintf('%02d', st.vid)) && ...
            any(strcmp(id(3:4), {'db', 'dc'}))
        st.offsets(end + 1, 1) = dataPos;
        st.sizes(end + 1, 1) = sz;
    end
    pos = dataPos + sz + mod(sz, 2);
end
end

% =====================================================================
function st = parseStrl(fid, pos, stop, st)
s = struct('strh', [], 'strf', []);
while pos + 8 <= stop
    fseek(fid, pos, 'bof');
    id = char(fread(fid, 4, '*uint8').');
    sz = double(fread(fid, 1, 'uint32'));
    if strcmp(id, 'strh')
        s.strh = fread(fid, sz, '*uint8');
    elseif strcmp(id, 'strf')
        s.strf = fread(fid, sz, '*uint8');
    end
    pos = pos + 8 + sz + mod(sz, 2);
end
st.streams{end + 1} = s;
if st.vid < 0 && ~isempty(s.strh) && strcmp(char(s.strh(1:4).'), 'vids')
    st.vid = numel(st.streams) - 1;
end
end
