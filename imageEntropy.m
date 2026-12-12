function [H, info] = imageEntropy(T, varargin)
%IRT.IMAGEENTROPY  Thermal (Shannon) entropy of each frame's temperature field.
%   H = irt.imageEntropy(T) returns one value per frame (Nx1) for an HxW
%   image or HxWxN stack:
%
%       H = - sum_k p_k * log2(p_k)
%
%   where p_k is the fraction of (valid) pixels whose temperature falls in
%   histogram bin k. Low H: the surface is thermally uniform (few bins
%   occupied). High H: temperatures are spread over many bins, i.e. the
%   field is heterogeneous / disordered. Units: bits (with 'Base', 2).
%
%   Binning choices (these change the absolute value, so keep them fixed
%   when comparing frames, specimens or experiments):
%     'BinWidth' 0.1 (default) fixed bins of 0.1 deg C anchored at 0 deg C.
%                Physically interpretable and comparable across frames.
%                Use ~1-2x your camera's NETD (thermal sensitivity), e.g.
%                0.05 for a 0.03-0.05 K research camera; narrower bins
%                mostly measure sensor noise.
%     'NumBins'  K equal bins spanning each frame's own min-max (adaptive,
%                scale-free, like the grey-level "image entropy" of a
%                palette image when K = 256). Add 'Range', [lo hi] to fix
%                the span for all frames instead.
%     'Base'     2 (bits, default) | exp(1) (nats) | 10
%     'Mask'     HxW logical region of interest
%
%   [H, INFO] also returns INFO.NumBinsOccupied and INFO.NumPixels per frame.
%
%   See also irt.entropyMap, irt.frameStats

p = inputParser;
p.FunctionName = 'irt.imageEntropy';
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
H = NaN(N, 1);
nOcc = zeros(N, 1);
nPix = zeros(N, 1);
for k = 1:N
    x = double(T(:, :, k));
    if ~isempty(mask)
        x = x(mask);
    end
    q = irt.internal.quantize(x(:), opt.BinWidth, opt.NumBins, opt.Range);
    q = q(~isnan(q));
    nPix(k) = numel(q);
    if isempty(q)
        continue
    end
    c = accumarray(q - min(q) + 1, 1);
    c = c(c > 0);
    pk = c / numel(q);
    H(k) = -sum(pk .* log(pk)) / log(opt.Base) + 0;   % + 0 avoids printing -0
    nOcc(k) = numel(c);
end
info = struct('NumBinsOccupied', nOcc, 'NumPixels', nPix, ...
    'BinWidth', opt.BinWidth, 'NumBins', opt.NumBins, 'Range', opt.Range, 'Base', opt.Base);
end
