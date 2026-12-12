function S = stdMap(T, varargin)
%IRT.STDMAP  Pixel-wise standard deviation of temperature.
%   S = irt.stdMap(T) with T an HxW image or HxWxN stack (deg C).
%
%   Modes ('Mode', ...):
%     'temporal'  (default for a stack) std of each pixel over the N frames
%                 -> HxW map. Shows where the surface temperature fluctuated
%                 or drifted most during the test.
%     'spatial'   (default for a single image) std of the temperatures in a
%                 'Window' x 'Window' neighbourhood around each pixel
%                 -> HxW (or HxWxN for a stack). Highlights local thermal
%                 heterogeneity: edges of warm bands, cracks, hot spots.
%     'moving'    std of each pixel over a sliding window of 'Window' frames
%                 -> HxWxN. Tracks how temporal fluctuation evolves.
%
%   Options:
%     'Window'  spatial: odd neighbourhood size in pixels (default 5)
%               moving:  number of frames (default 10)
%     'Align'   moving window: 'trailing' (default; uses only past frames,
%               i.e. causal, suitable for early warning) | 'centered'
%     'Mask'    HxW logical; pixels outside are ignored (NaN in output)
%     'Weight'  0 (default): normalise by n-1 (sample std, as MATLAB std)
%               1: normalise by n (population std)
%
%   NaN pixels are ignored everywhere; outputs are NaN where fewer than two
%   valid values are available (one with 'Weight', 1).
%
%   Example:
%     Q = irt.readSequence('D:\test07');
%     Sd = irt.stdMap(Q.Temp);                       % temporal std map
%     Sl = irt.stdMap(Q.Temp(:,:,end), 'Window', 7); % local spatial std
%
%   See also irt.entropyMap, irt.frameStats, irt.analyze

p = inputParser;
p.FunctionName = 'irt.stdMap';
p.addParameter('Mode', '');
p.addParameter('Window', []);
p.addParameter('Align', 'trailing');
p.addParameter('Mask', []);
p.addParameter('Weight', 0);
p.parse(varargin{:});
opt = p.Results;

N = size(T, 3);
mode = lower(char(opt.Mode));
if isempty(mode)
    if N == 1, mode = 'spatial'; else, mode = 'temporal'; end
end
T = irt.internal.applyMask(T, opt.Mask);
flag = double(opt.Weight ~= 0);

switch mode
    case 'temporal'
        if N < 2
            error('irt:stdMap:frames', 'Temporal std needs at least 2 frames.');
        end
        S = temporalStd(T, flag);
    case 'spatial'
        w = opt.Window;
        if isempty(w), w = 5; end
        if N == 1
            S = localStd(double(T), w, flag);
        else
            S = zeros(size(T, 1), size(T, 2), N, 'single');
            for k = 1:N
                S(:, :, k) = localStd(double(T(:, :, k)), w, flag);
            end
        end
    case 'moving'
        w = opt.Window;
        if isempty(w), w = 10; end
        S = movingStd(T, w, lower(char(opt.Align)), flag);
    otherwise
        error('irt:stdMap:mode', 'Mode must be ''temporal'', ''spatial'' or ''moving''.');
end
end

% =====================================================================
function S = temporalStd(T, flag)
% Two-pass, frame-by-frame (memory friendly, numerically stable)
[H, W, N] = size(T);
n = zeros(H, W);
s1 = zeros(H, W);
for k = 1:N
    x = double(T(:, :, k));
    v = ~isnan(x);
    x(~v) = 0;
    n = n + v;
    s1 = s1 + x;
end
mu = s1 ./ n;
s2 = zeros(H, W);
for k = 1:N
    d = double(T(:, :, k)) - mu;
    d(isnan(d)) = 0;
    s2 = s2 + d .^ 2;
end
S = sqrt(s2 ./ (n - 1 + flag));
S(n < 2 - flag) = NaN;
end

% =====================================================================
function S = localStd(x, w, flag)
v = ~isnan(x);
if ~any(v(:))
    S = NaN(size(x));
    return
end
x0 = x - mean(x(v));                   % centre for numerical accuracy
x0(~v) = 0;
n  = irt.internal.boxsum(double(v), w);
s1 = irt.internal.boxsum(x0, w);
s2 = irt.internal.boxsum(x0 .^ 2, w);
va = (s2 - s1 .^ 2 ./ n) ./ (n - 1 + flag);
va(va < 0) = 0;
S = sqrt(va);
S(n < 2 - flag | ~v) = NaN;
end

% =====================================================================
function S = movingStd(T, w, align, flag)
[H, W, N] = size(T);
if w < 2 || w ~= round(w)
    error('irt:stdMap:window', 'Moving window must be an integer >= 2 frames.');
end
ref = double(T(:, :, 1));
ref = mean(ref(~isnan(ref)));
if isempty(ref) || isnan(ref), ref = 0; end
S = NaN(H, W, N, 'single');
n = zeros(H, W);
s1 = zeros(H, W);
s2 = zeros(H, W);
a = 1;
b = 0;
h = floor(w / 2);
for k = 1:N
    switch align
        case 'trailing'
            lo = max(1, k - w + 1);
            hi = k;
        case 'centered'
            lo = max(1, k - h);
            hi = min(N, k + h);
        otherwise
            error('irt:stdMap:align', 'Align must be ''trailing'' or ''centered''.');
    end
    while b < hi
        b = b + 1;
        [n, s1, s2] = update(n, s1, s2, T(:, :, b), ref, +1);
    end
    while a < lo
        [n, s1, s2] = update(n, s1, s2, T(:, :, a), ref, -1);
        a = a + 1;
    end
    va = (s2 - s1 .^ 2 ./ n) ./ (n - 1 + flag);
    va(va < 0) = 0;
    sk = sqrt(va);
    sk(n < 2 - flag) = NaN;
    S(:, :, k) = sk;
end
end

function [n, s1, s2] = update(n, s1, s2, frame, ref, sgn)
x = double(frame) - ref;
v = ~isnan(x);
x(~v) = 0;
n = n + sgn * v;
s1 = s1 + sgn * x;
s2 = s2 + sgn * x .^ 2;
end
