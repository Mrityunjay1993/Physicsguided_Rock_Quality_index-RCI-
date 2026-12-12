function Q = readSequence(src, varargin)
%IRT.READSEQUENCE  Load a thermal image sequence as an HxWxN temperature stack.
%   Q = irt.readSequence(SRC) accepts any of:
%     - a folder of FLIR radiometric JPEGs   irt.readSequence('D:\test01')
%     - a wildcard pattern                    irt.readSequence('D:\test01\IR_*.jpg')
%     - a cell array of file names            irt.readSequence({'a.jpg','b.jpg'})
%     - a FLIR .seq file                      irt.readSequence('rec.seq')
%     - a thermal AVI video                   irt.readSequence('rec.avi', 'Preset', 'flir-tlinear-0.01k')
%       (all frames are extracted; see irt.readAVI for the conversion options
%       'Preset', 'Gain', 'Offset', 'Span', 'Palette', ...)
%     - CSV/TXT temperature exports (one file with several frames, or a folder
%       of files with 'Pattern','*.csv')
%     - a .mat file holding a temperature matrix/stack
%     - a numeric HxWxN array already in deg C (e.g. from another toolbox)
%
%   Output struct Q:
%     Temp        HxWxN temperature stack (single by default)
%     Time        Nx1 capture time (datenum) when known, else NaN
%     t           Nx1 elapsed seconds from the first frame
%     TimeSource  'timestamp' | 'framerate' | 'index'
%     Files       file name of each frame (JPEG/CSV input)
%     Meta, Params  metadata / radiometric parameters of the first frame
%     Source, Units
%
%   Options (plus the radiometric overrides of irt.readFLIR, e.g.
%   'Emissivity', 'ReflectedTemp', 'AtmosphericTemp', 'RelativeHumidity'):
%     'Pattern'    file pattern inside a folder, e.g. '*.jpg' or 'IR_*.csv'
%     'Frames'     subset of frames to read (indices after sorting)
%     'SortBy'     'name' (default, natural order: IR_2 before IR_10) | 'time'
%     'FrameRate'  frames per second; if given, defines Q.t (overrides
%                  timestamps). Needed for CSV/array input to get seconds.
%     'Class'      'single' (default) | 'double'
%     'ReturnRaw'  false (default) | true   (JPEG input: also keep raw counts)
%     'Verbose'    true (default) | false
%
%   Example:
%     Q = irt.readSequence('D:\UCS_test_07', 'Emissivity', 0.92);
%     plot(Q.t, squeeze(mean(mean(Q.Temp, 1), 2)))
%
%   See also irt.readFLIR, irt.readSEQ, irt.readCSV, irt.analyze

p = inputParser;
p.FunctionName = 'irt.readSequence';
irt.internal.addReadParams(p);
p.addParameter('Pattern', '');
p.addParameter('Frames', []);
p.addParameter('SortBy', 'name');
p.addParameter('FrameRate', []);
p.addParameter('Class', 'single');
p.addParameter('ReturnRaw', false);
p.addParameter('Verbose', true);
% AVI conversion options (ignored for other inputs), see irt.readAVI
p.addParameter('Mapping', 'auto');
p.addParameter('Gain', []);
p.addParameter('Offset', []);
p.addParameter('Preset', '');
p.addParameter('Span', []);
p.addParameter('Palette', []);
p.addParameter('PaletteTolerance', 30);
p.addParameter('Levels', []);
p.addParameter('PixelFormat', 'auto');
p.parse(varargin{:});
opt = p.Results;

% ---- numeric input -------------------------------------------------
if isnumeric(src)
    Q = baseStruct('array', opt);
    Q.Temp = src;
    if ~isempty(opt.Frames)
        Q.Temp = Q.Temp(:, :, opt.Frames);
    end
    Q = finishTime(Q, NaN(size(Q.Temp, 3), 1), opt);
    return
end

% ---- resolve the file list -------------------------------------------
if isa(src, 'string')
    src = cellstr(src);
    if numel(src) == 1, src = src{1}; end
end
if iscell(src)
    files = src(:);
else
    src = char(src);
    if exist(src, 'dir') == 7
        [files, kind] = listFolder(src, opt.Pattern);
        if strcmp(kind, 'seq')
            a = seqArgs(opt);
            Q = irt.readSEQ(files{1}, a{:});
            return
        elseif strcmp(kind, 'avi')
            a = aviArgs(opt);
            Q = irt.readAVI(files{1}, a{:});
            return
        end
    elseif any(src == '*') || any(src == '?')
        d = dir(src);
        d = d(~[d.isdir]);
        folder = fileparts(src);
        files = cellfun(@(n) fullfile(folder, n), {d.name}, 'UniformOutput', false).';
    elseif exist(src, 'file')
        [~, ~, ext] = fileparts(src);
        switch lower(ext)
            case '.seq'
                a = seqArgs(opt);
                Q = irt.readSEQ(src, a{:});
                return
            case '.avi'
                a = aviArgs(opt);
                Q = irt.readAVI(src, a{:});
                return
            case '.csq'
                error('irt:readSequence:csq', ['.csq files store JPEG-LS compressed frames, ' ...
                    'which this toolbox cannot decode. In FLIR Thermal Studio or ResearchIR, ' ...
                    'export the recording as .seq, radiometric JPEG frames or .csv, then load that.']);
            case '.mat'
                Q = fromMat(src, opt);
                return
            otherwise
                files = {src};
        end
    else
        error('irt:readSequence:notFound', 'Not found: %s', src);
    end
end
if isempty(files)
    error('irt:readSequence:noFiles', 'No files found for the given input.');
end

[~, names, exts] = cellfun(@fileparts, files, 'UniformOutput', false);
if strcmpi(opt.SortBy, 'name') && ~iscell(src)
    order = irt.internal.naturalSort(strcat(names, exts));
    files = files(order);
    exts = exts(order);
end
exts = lower(exts);

if all(ismember(exts, {'.csv', '.txt'}))
    Q = readCSVList(files, opt);
else
    Q = readJPEGList(files, opt);
end
end

% =====================================================================
function Q = readJPEGList(files, opt)
if ~isempty(opt.Frames)
    files = files(opt.Frames);
end
N = numel(files);
if opt.Verbose
    fprintf('irt.readSequence: reading %d radiometric images ...\n', N);
end
lut = [];
key = [];
Time = NaN(N, 1);
for k = 1:N
    b = irt.internal.readBytes(files{k});
    if numel(b) >= 2 && b(1) == 255 && b(2) == 216
        fff = irt.internal.jpegToFFF(b);
    else
        fff = b;
    end
    if isempty(fff)
        error('irt:readSequence:notRadiometric', 'No FLIR radiometric data in %s', files{k});
    end
    F = irt.parseFFF(fff, 'ByteSwap', opt.ByteSwap);
    if k == 1
        [H, W] = size(F.Raw);
        Temp = zeros(H, W, N, opt.Class);
        if opt.ReturnRaw
            Raw = zeros(H, W, N, 'uint16');
        end
        Meta = F.Meta;
    elseif ~isequal(size(F.Raw), [H, W])
        error('irt:readSequence:size', '%s is %dx%d; expected %dx%d like the first image.', ...
            files{k}, size(F.Raw, 1), size(F.Raw, 2), H, W);
    end
    newKey = irt.internal.paramKey(F.Meta, opt);
    if isempty(lut) || ~isequal(newKey, key)
        P = irt.internal.buildParams(F.Meta, opt);
        if k == 1, P1 = P; end
        lut = irt.internal.tempLUT(P, opt.Units);
        key = newKey;
    end
    Temp(:, :, k) = reshape(lut(double(F.Raw) + 1), H, W);
    if opt.ReturnRaw
        Raw(:, :, k) = F.Raw;
    end
    Time(k) = F.Meta.DateTime;
    if opt.Verbose && (mod(k, 100) == 0 || k == N)
        fprintf('  %d / %d\n', k, N);
    end
end
if strcmpi(opt.SortBy, 'time') && all(isfinite(Time))
    [Time, o] = sort(Time);
    Temp = Temp(:, :, o);
    files = files(o);
    if opt.ReturnRaw, Raw = Raw(:, :, o); end
end
Q = baseStruct('jpg', opt);
Q.Temp = Temp;
Q.Files = files(:);
Q.Meta = Meta;
Q.Params = P1;
if opt.ReturnRaw
    Q.Raw = Raw;
end
Q = finishTime(Q, Time, opt);
end

% =====================================================================
function Q = readCSVList(files, opt)
stack = {};
src = {};
for k = 1:numel(files)
    Tk = irt.readCSV(files{k}, 'Class', opt.Class);
    stack{end + 1} = Tk; %#ok<AGROW>
    src = [src; repmat(files(k), size(Tk, 3), 1)]; %#ok<AGROW>
end
sz = cellfun(@(m) [size(m, 1), size(m, 2)], stack, 'UniformOutput', false);
if numel(unique(cellfun(@(s) sprintf('%dx%d', s), sz, 'UniformOutput', false))) > 1
    error('irt:readSequence:size', 'CSV files contain matrices of different sizes.');
end
Temp = cat(3, stack{:});
if ~isempty(opt.Frames)
    Temp = Temp(:, :, opt.Frames);
    src = src(opt.Frames);
end
Q = baseStruct('csv', opt);
Q.Temp = Temp;
Q.Files = src;
Q = finishTime(Q, NaN(size(Temp, 3), 1), opt);
end

% =====================================================================
function Q = fromMat(file, opt)
S = load(file);
fn = fieldnames(S);
best = '';
bestN = 0;
for k = 1:numel(fn)
    v = S.(fn{k});
    if isnumeric(v) && ndims(v) <= 3 && min(size(v, 1), size(v, 2)) > 1 && numel(v) > bestN
        best = fn{k};
        bestN = numel(v);
    end
end
if isempty(best)
    error('irt:readSequence:mat', 'No 2-D/3-D numeric variable found in %s', file);
end
Q = baseStruct('mat', opt);
Q.Temp = S.(best);
if ~isempty(opt.Frames)
    Q.Temp = Q.Temp(:, :, opt.Frames);
end
Q.Files = {file};
Q.MatVariable = best;
Q = finishTime(Q, NaN(size(Q.Temp, 3), 1), opt);
end

% =====================================================================
function [files, kind] = listFolder(folder, pattern)
kind = 'files';
if ~isempty(pattern)
    d = dir(fullfile(folder, pattern));
    d = d(~[d.isdir]);
    files = cellfun(@(n) fullfile(folder, n), {d.name}, 'UniformOutput', false).';
    if numel(files) == 1 && strcmpi(files{1}(end-3:end), '.seq')
        kind = 'seq';
    elseif numel(files) == 1 && strcmpi(files{1}(end-3:end), '.avi')
        kind = 'avi';
    end
    return
end
d = dir(folder);
d = d(~[d.isdir]);
names = {d.name};
[~, ~, ext] = cellfun(@fileparts, names, 'UniformOutput', false);
ext = lower(ext);
for group = {{'.jpg', '.jpeg'}, {'.seq'}, {'.avi'}, {'.csv'}}
    hit = ismember(ext, group{1});
    if any(hit)
        files = cellfun(@(n) fullfile(folder, n), names(hit), 'UniformOutput', false).';
        g = group{1}{1};
        if any(strcmp(g, {'.seq', '.avi'}))
            if numel(files) > 1
                error('irt:readSequence:manyFiles', ...
                    'Folder holds several %s files; pass the one you want.', g);
            end
            kind = g(2:end);
        end
        return
    end
end
files = {};
end

% =====================================================================
function a = seqArgs(opt)
names = {'Emissivity', 'ObjectDistance', 'ReflectedTemp', 'AtmosphericTemp', ...
         'IRWindowTemp', 'IRWindowTransmission', 'RelativeHumidity', 'ByteSwap', ...
         'Units', 'Frames', 'Class', 'ReturnRaw', 'Verbose'};
a = {};
for k = 1:numel(names)
    a = [a, {names{k}, opt.(names{k})}]; %#ok<AGROW>
end
end

% =====================================================================
function a = aviArgs(opt)
names = {'Mapping', 'Gain', 'Offset', 'Preset', 'Span', 'Palette', 'PaletteTolerance', ...
         'Levels', 'PixelFormat', 'Frames', 'FrameRate', 'Class', 'ReturnRaw', 'Verbose'};
a = {};
for k = 1:numel(names)
    a = [a, {names{k}, opt.(names{k})}]; %#ok<AGROW>
end
end

% =====================================================================
function Q = baseStruct(source, opt)
Q = struct();
Q.Source = source;
Q.Temp = [];
Q.Time = [];
Q.t = [];
Q.TimeSource = '';
Q.Files = {};
Q.Meta = struct();
Q.Params = struct();
Q.Units = upper(char(opt.Units));
end

% =====================================================================
function Q = finishTime(Q, Time, opt)
N = size(Q.Temp, 3);
Q.Time = Time(:);
if ~isempty(opt.FrameRate)
    Q.t = (0:N - 1).' / opt.FrameRate;
    Q.TimeSource = 'framerate';
elseif all(isfinite(Time)) && N > 1 && any(diff(Time) ~= 0)
    Q.t = (Time(:) - Time(1)) * 86400;
    Q.TimeSource = 'timestamp';
else
    Q.t = (0:N - 1).';
    Q.TimeSource = 'index';
end
end
