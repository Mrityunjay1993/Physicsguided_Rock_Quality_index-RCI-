function M = makeMask(sz, shape, params)
%IRT.MAKEMASK  Logical region-of-interest mask without any extra toolbox.
%   M = irt.makeMask(SZ, SHAPE, PARAMS), SZ = [H W] or an image/stack.
%     'rect'    PARAMS = [x y w h]   top-left column x, row y, width, height
%     'circle'  PARAMS = [xc yc r]   centre (column, row) and radius, pixels
%     'poly'    PARAMS = [x1 y1; x2 y2; ...] polygon vertices (columns, rows)
%
%   Example: keep only a cylindrical specimen's face
%     M = irt.makeMask(Q.Temp, 'rect', [210 60 220 380]);
%     R = irt.analyze(Q, 'Mask', M);
%
%   Tip: a threshold mask also works, e.g. M = mean(Q.Temp,3) > 24;
%
%   See also irt.selectROI

if numel(sz) == 2 && isvector(sz)
    H = sz(1);
    W = sz(2);
else
    H = size(sz, 1);
    W = size(sz, 2);
end
[X, Y] = meshgrid(1:W, 1:H);
switch lower(shape)
    case 'rect'
        x = params(1); y = params(2); w = params(3); h = params(4);
        M = X >= x & X < x + w & Y >= y & Y < y + h;
    case 'circle'
        M = (X - params(1)) .^ 2 + (Y - params(2)) .^ 2 <= params(3) ^ 2;
    case {'poly', 'polygon'}
        M = inpolygon(X, Y, params(:, 1), params(:, 2));
    otherwise
        error('irt:makeMask:shape', 'Shape must be ''rect'', ''circle'' or ''poly''.');
end
end
