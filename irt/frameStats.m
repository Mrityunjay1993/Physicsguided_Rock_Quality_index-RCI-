function S = frameStats(T, varargin)
%IRT.FRAMESTATS  Whole-frame (or ROI) temperature statistics for every frame.
%   S = irt.frameStats(T) for an HxW image or HxWxN stack returns Nx1 series:
%     Mean     average temperature                    (AIRT in rock-IRT papers)
%     Max      maximum temperature                    (MIRT)
%     Min      minimum temperature
%     Median   median temperature
%     Std      spatial standard deviation of the frame (SDIRT); n-1 normalised
%     Range    Max - Min
%     Entropy  thermal (Shannon) entropy of the frame's temperature histogram
%     NumPixels valid pixels used
%
%   Options:
%     'Mask'      HxW logical region of interest (e.g. the specimen face only)
%     'BinWidth', 'NumBins', 'Range', 'Base'  entropy binning, see irt.imageEntropy
%
%   Example:
%     S = irt.frameStats(Q.Temp, 'Mask', M);
%     plot(Q.t, S.Std)
%
%   See also irt.imageEntropy, irt.analyze

p = inputParser;
p.FunctionName = 'irt.frameStats';
irt.internal.addEntropyParams(p);
p.addParameter('Mask', []);
p.parse(varargin{:});
opt = p.Results;

N = size(T, 3);
mask = opt.Mask;
if ~isempty(mask)
    mask = logical(mask);
    if ~isequal(size(mask), [size(T, 1), size(T, 2)])
        error('irt:mask', 'Mask must be %dx%d.', size(T, 1), size(T, 2));
    end
end
z = NaN(N, 1);
S = struct('Mean', z, 'Max', z, 'Min', z, 'Median', z, 'Std', z, ...
           'Range', z, 'Entropy', z, 'NumPixels', zeros(N, 1));
for k = 1:N
    x = double(T(:, :, k));
    if ~isempty(mask)
        x = x(mask);
    end
    x = x(~isnan(x));
    S.NumPixels(k) = numel(x);
    if isempty(x)
        continue
    end
    S.Mean(k) = mean(x);
    S.Max(k) = max(x);
    S.Min(k) = min(x);
    S.Median(k) = median(x);
    if numel(x) > 1
        S.Std(k) = std(x);
    end
    S.Range(k) = S.Max(k) - S.Min(k);
end
S.Entropy = irt.imageEntropy(T, 'Mask', mask, 'BinWidth', opt.BinWidth, ...
    'NumBins', opt.NumBins, 'Range', opt.Range, 'Base', opt.Base);
end
