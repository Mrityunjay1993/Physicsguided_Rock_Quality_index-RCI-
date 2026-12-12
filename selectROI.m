function [M, xy] = selectROI(T)
%IRT.SELECTROI  Draw a polygon region of interest on a thermogram with the mouse.
%   [M, XY] = irt.selectROI(T) shows T (first frame if T is a stack), lets you
%   click the polygon corners (left click), and finishes when you press
%   Enter. Returns the HxW logical mask M and the vertices XY = [x y].
%   Needs only base MATLAB (ginput), no Image Processing Toolbox.
%
%   See also irt.makeMask

img = double(T(:, :, 1));
fig = figure('Name', 'irt.selectROI', 'Color', 'w');
imagesc(img);
axis image;
colormap(hot);
colorbar;
title('Click polygon corners, press Enter to finish');
[x, y] = ginput();
if numel(x) < 3
    close(fig);
    error('irt:selectROI:points', 'At least 3 points are needed for a polygon.');
end
xy = [x(:), y(:)];
M = irt.makeMask(size(img), 'poly', xy);
hold on;
plot([x; x(1)], [y; y(1)], 'c-', 'LineWidth', 1.5);
hold off;
title(sprintf('ROI: %d pixels', nnz(M)));
end
