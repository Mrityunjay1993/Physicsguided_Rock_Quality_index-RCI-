function img = aviFrame(file, k, varargin)
%IRT.AVIFRAME  One frame of an AVI exactly as stored (no temperature conversion).
%   IMG = irt.aviFrame(FILE, K) returns frame K: HxW uint8 (8-bit grey or
%   palette index), HxW uint16 (16-bit), or HxWx3 uint8 (colour).
%   Option 'PixelFormat' 'auto' | 'gray16' | 'rgb555' for 16-bit DIBs.
%
%   See also irt.readAVI, irt.aviColourBar
p = inputParser;
p.addParameter('PixelFormat', 'auto');
p.parse(varargin{:});
if nargin < 2 || isempty(k), k = 1; end
info = irt.aviInfo(file);
if k < 1 || k > info.NumFrames
    error('irt:avi:frame', 'Frame %d does not exist (1..%d).', k, info.NumFrames);
end
r = irt.internal.aviOpen(info, p.Results.PixelFormat);
cleanup = onCleanup(@() closeReader(r));
img = irt.internal.aviReadRaw(r, k);
end

function closeReader(r)
if r.fid >= 0, fclose(r.fid); end
end
