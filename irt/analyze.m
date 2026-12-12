function R = analyze(src, varargin)
%IRT.ANALYZE  One-call pipeline: temperatures, std and entropy (maps + time series).
%   R = irt.analyze(SRC) where SRC is a FLIR radiometric JPEG, a folder /
%   pattern / list of JPEGs, a .seq or .csv file, a numeric HxWxN array, or
%   a struct already returned by irt.readFLIR / irt.readSequence.
%
%   Single image -> R.Temp        HxW temperature (deg C)
%                   R.StdMap      local spatial std ('Window' x 'Window')
%                   R.EntropyMap  local thermal entropy ('Window' x 'Window')
%                   R.Stats       mean/max/min/median/std/range/entropy of the frame
%
%   Sequence     -> R.Data.Temp   HxWxN temperature stack (pixel-wise data)
%                   R.MeanMap     per-pixel mean temperature over time
%                   R.StdMap      per-pixel temporal std
%                   R.EntropyMap  per-pixel temporal entropy
%                   R.Stats       Nx1 series: Mean (AIRT), Max (MIRT), Min,
%                                 Median, Std (SDIRT), Range, Entropy
%                   R.DiffStats   same series for the differential images
%                                 (only if 'Differential' is set)
%                   R.t, R.Time   elapsed seconds / datenum per frame
%
%   Options:
%     'Mask'          HxW logical ROI (see irt.makeMask / irt.selectROI)
%     'Window'        spatial neighbourhood, odd, pixels (default 7)
%     'BinWidth'      entropy bin width, deg C (default 0.1)
%     'NumBins', 'Range', 'Base'   other entropy binning options
%     'Differential'  'none' (default) | 'first' (T - frame 1) |
%                     'previous' (T(k) - T(k-1)) | n (T - mean of first n frames)
%                     Removing the initial field cancels fixed emissivity and
%                     background patterns, leaving the thermal response.
%     'MovingWindow'  frames; also compute R.MovingStd (sliding temporal std)
%     'LocalMaps'     true: also per-frame local std/entropy maps (HxWxN)
%     'Plot'          true (default) | false
%     'ExportDir'     folder: write CSV + MAT results there (irt.exportResults)
%   Any reader option is passed through, e.g. 'Emissivity', 0.92,
%   'ReflectedTemp', 21, 'Frames', 1:5:1000, 'FrameRate', 25.
%
%   Example:
%     R = irt.analyze('D:\granite_UCS_03', 'Emissivity', 0.93, ...
%                     'Differential', 'first', 'BinWidth', 0.05, ...
%                     'ExportDir', 'D:\granite_UCS_03\irt_results');
%
%   See also irt.readSequence, irt.stdMap, irt.entropyMap, irt.frameStats

p = inputParser;
p.FunctionName = 'irt.analyze';
p.KeepUnmatched = true;
p.addParameter('Mask', []);
p.addParameter('Window', 7);
irt.internal.addEntropyParams(p);
p.addParameter('Differential', 'none');
p.addParameter('MovingWindow', []);
p.addParameter('LocalMaps', false);
p.addParameter('Plot', true);
p.addParameter('ExportDir', '');
p.parse(varargin{:});
opt = p.Results;
readArgs = nvPairs(p.Unmatched);

% ---- 1) load ---------------------------------------------------------
if isstruct(src) && isfield(src, 'Temp')
    D = src;
    if ~isempty(readArgs)
        warning('irt:analyze:ignored', 'Reader options are ignored when SRC is already loaded data.');
    end
elseif (ischar(src) || isa(src, 'string')) && isSingleImage(char(src))
    D = irt.readFLIR(char(src), readArgs{:});
else
    D = irt.readSequence(src, readArgs{:});
end
if ~isfield(D, 't') || isempty(D.t)
    D.t = (0:size(D.Temp, 3) - 1).';
end
if ~isfield(D, 'TimeSource') || isempty(D.TimeSource)
    D.TimeSource = 'index';
end
if ~isfield(D, 'Units') || isempty(D.Units)
    D.Units = 'C';
end
if ~isfield(D, 'Time') || isempty(D.Time)
    D.Time = NaN(size(D.Temp, 3), 1);
end

T = D.Temp;
N = size(T, 3);
mask = opt.Mask;
if ~isempty(mask)
    mask = logical(mask);
    if ~isequal(size(mask), [size(T, 1), size(T, 2)])
        error('irt:mask', 'Mask must be %dx%d.', size(T, 1), size(T, 2));
    end
end
ent = {'BinWidth', opt.BinWidth, 'NumBins', opt.NumBins, 'Range', opt.Range, 'Base', opt.Base};

% ---- 2) metrics ------------------------------------------------------
R = struct();
R.Data = D;
R.NumFrames = N;
R.t = D.t(:);
R.Time = D.Time(:);
R.TimeSource = D.TimeSource;
R.Units = D.Units;
R.Mask = mask;
R.Stats = irt.frameStats(T, 'Mask', mask, ent{:});

if N == 1
    R.MapType = 'spatial';
    R.Temp = irt.internal.applyMask(double(T), mask);
    R.StdMap = irt.stdMap(T, 'Mode', 'spatial', 'Window', opt.Window, 'Mask', mask);
    R.EntropyMap = irt.entropyMap(T, 'Mode', 'spatial', 'Window', opt.Window, 'Mask', mask, ent{:});
else
    R.MapType = 'temporal';
    R.MeanMap = meanOverTime(T, mask);
    R.StdMap = irt.stdMap(T, 'Mode', 'temporal', 'Mask', mask);
    R.EntropyMap = irt.entropyMap(T, 'Mode', 'temporal', 'Mask', mask, ent{:});
    if opt.LocalMaps
        R.LocalStd = irt.stdMap(T, 'Mode', 'spatial', 'Window', opt.Window, 'Mask', mask);
        R.LocalEntropy = irt.entropyMap(T, 'Mode', 'spatial', 'Window', opt.Window, 'Mask', mask, ent{:});
    end
    if ~isempty(opt.MovingWindow)
        R.MovingStd = irt.stdMap(T, 'Mode', 'moving', 'Window', opt.MovingWindow, 'Mask', mask);
    end
    if ~(ischar(opt.Differential) && strcmpi(opt.Differential, 'none'))
        [R.DiffStats, R.DiffDefinition] = diffStats(T, opt.Differential, mask, ent);
    end
end

settings = rmfield(opt, {'Mask', 'Plot', 'ExportDir'});
settings.ReaderOptions = p.Unmatched;
R.Settings = settings;

% ---- 3) outputs ------------------------------------------------------
if opt.Plot
    irt.plotResults(R);
end
if ~isempty(opt.ExportDir)
    irt.exportResults(R, opt.ExportDir);
end
end

% =====================================================================
function tf = isSingleImage(s)
tf = false;
if exist(s, 'file') == 2
    [~, ~, ext] = fileparts(s);
    tf = any(strcmpi(ext, {'.jpg', '.jpeg', '.fff'}));
end
end

% =====================================================================
function a = nvPairs(s)
fn = fieldnames(s);
a = cell(1, 2 * numel(fn));
for k = 1:numel(fn)
    a{2 * k - 1} = fn{k};
    a{2 * k} = s.(fn{k});
end
end

% =====================================================================
function M = meanOverTime(T, mask)
[H, W, N] = size(T);
n = zeros(H, W);
s = zeros(H, W);
for k = 1:N
    x = double(T(:, :, k));
    v = ~isnan(x);
    x(~v) = 0;
    n = n + v;
    s = s + x;
end
M = s ./ n;
if ~isempty(mask)
    M(~mask) = NaN;
end
end

% =====================================================================
function [S, def] = diffStats(T, ref, mask, ent)
N = size(T, 3);
if ischar(ref) && strcmpi(ref, 'first')
    base = double(T(:, :, 1));
    def = 'T(k) - T(1)';
elseif ischar(ref) && strcmpi(ref, 'previous')
    base = [];
    def = 'T(k) - T(k-1)';
elseif isnumeric(ref) && isscalar(ref) && ref >= 1
    n = min(N, round(ref));
    base = zeros(size(T, 1), size(T, 2));
    for k = 1:n
        base = base + double(T(:, :, k));
    end
    base = base / n;
    def = sprintf('T(k) - mean(T(1:%d))', n);
else
    error('irt:analyze:differential', ...
        'Differential must be ''none'', ''first'', ''previous'' or a number of frames.');
end
fields = {'Mean', 'Max', 'Min', 'Median', 'Std', 'Range', 'Entropy', 'NumPixels'};
S = struct();
for f = 1:numel(fields)
    S.(fields{f}) = NaN(N, 1);
end
for k = 1:N
    if isempty(base)
        if k == 1, continue; end
        d = double(T(:, :, k)) - double(T(:, :, k - 1));
    else
        d = double(T(:, :, k)) - base;
    end
    s = irt.frameStats(d, 'Mask', mask, ent{:});
    for f = 1:numel(fields)
        S.(fields{f})(k) = s.(fields{f});
    end
end
end
