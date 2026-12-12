function E = entropyMap(T, varargin)
%IRT.ENTROPYMAP  Pixel-wise thermal (Shannon) entropy maps.
%   E = irt.entropyMap(T) with T an HxW image or HxWxN stack (deg C).
%
%   Modes ('Mode', ...):
%     'temporal' (default for a stack) entropy of each pixel's temperature
%                history over the N frames -> HxW map. High values mark
%                pixels whose temperature visited many states (unstable,
%                fluctuating or strongly evolving regions).
%     'spatial'  (default for a single image) entropy of the temperature
%                histogram inside a 'Window' x 'Window' neighbourhood of
%                each pixel -> HxW (HxWxN for a stack). High values mark
%                locally disordered / heterogeneous temperature fields.
%
%   In both cases  H = -sum_k p_k log2(p_k)  with the same binning options
%   as irt.imageEntropy ('BinWidth' 0.1 deg C default, or 'NumBins' with
%   optional 'Range'; 'Base' 2 = bits). With 'NumBins' and no 'Range', the
%   bin span is each frame's min-max (spatial) or the whole stack's min-max
%   (temporal).
%
%   Other options:
%     'Window'     neighbourhood size in pixels, odd (default 7, spatial)
%     'Mask'       HxW logical region of interest
%     'ChunkSize'  pixels processed at once in temporal mode (memory control)
%
%   Example:
%     E = irt.entropyMap(Q.Temp, 'BinWidth', 0.05);       % temporal map
%     El = irt.entropyMap(S.Temp, 'Window', 9);           % local map
%
%   See also irt.imageEntropy, irt.stdMap, irt.analyze

p = inputParser;
p.FunctionName = 'irt.entropyMap';
irt.internal.addEntropyParams(p);
p.addParameter('Mode', '');
p.addParameter('Window', 7);
p.addParameter('Mask', []);
p.addParameter('ChunkSize', []);
p.parse(varargin{:});
opt = p.Results;

N = size(T, 3);
mode = lower(char(opt.Mode));
if isempty(mode)
    if N == 1, mode = 'spatial'; else, mode = 'temporal'; end
end
T = irt.internal.applyMask(T, opt.Mask);

switch mode
    case 'spatial'
        if N == 1
            E = localEntropy(T, opt);
        else
            E = zeros(size(T, 1), size(T, 2), N, 'single');
            for k = 1:N
                E(:, :, k) = localEntropy(T(:, :, k), opt);
            end
        end
    case 'temporal'
        if N < 2
            error('irt:entropyMap:frames', 'Temporal entropy needs at least 2 frames.');
        end
        E = temporalEntropy(T, opt);
    otherwise
        error('irt:entropyMap:mode', 'Mode must be ''temporal'' or ''spatial''.');
end
end

% =====================================================================
function E = localEntropy(x, opt)
q = irt.internal.quantize(x, opt.BinWidth, opt.NumBins, opt.Range);
v = ~isnan(q);
n = irt.internal.boxsum(double(v), opt.Window);
E = zeros(size(q));
for b = unique(q(v)).'
    c = irt.internal.boxsum(double(q == b), opt.Window);
    pk = c ./ n;
    m = pk > 0;
    E(m) = E(m) - pk(m) .* log(pk(m));
end
E = E / log(opt.Base);
E(~v | n == 0) = NaN;
end

% =====================================================================
function E = temporalEntropy(T, opt)
[H, W, N] = size(T);
P = H * W;
rng = opt.Range;
if ~isempty(opt.NumBins) && isempty(rng)
    lo = Inf;
    hi = -Inf;
    for k = 1:N
        f = double(T(:, :, k));
        f = f(~isnan(f));
        if ~isempty(f)
            lo = min(lo, min(f));
            hi = max(hi, max(f));
        end
    end
    rng = [lo, hi];
end
chunk = opt.ChunkSize;
if isempty(chunk)
    chunk = max(1000, floor(4e6 / N));
end
Tr = reshape(T, P, N);
E = NaN(P, 1);
for s = 1:chunk:P
    r = s:min(P, s + chunk - 1);
    nr = numel(r);
    X = sort(irt.internal.quantize(Tr(r, :), opt.BinWidth, opt.NumBins, rng), 2);  % NaN last
    v = ~isnan(X);
    n = sum(v, 2);
    B = [true(nr, 1), diff(X, 1, 2) ~= 0] & v;   % start of each run of equal bins
    id = cumsum(B, 2);
    rows = repmat((1:nr).', 1, N);
    C = accumarray([rows(v), id(v)], 1, [nr, N], [], 0, true);   % sparse counts
    [i, ~, c] = find(C);
    pk = c ./ n(i);
    e = accumarray(i, -pk .* log(pk), [nr, 1]);
    e(n == 0) = NaN;
    E(r) = e / log(opt.Base) + 0;
end
E = reshape(E, H, W);
end
