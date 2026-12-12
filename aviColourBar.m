function pal = aviColourBar(frame, xy)
%IRT.AVICOLOURBAR  Read the colour scale (palette) from the colour bar in a video frame.
%   PAL = irt.aviColourBar(FRAME, XY) samples the RGB frame along the line
%   from XY(1,:) = [x y] at the COLD end of the on-screen colour bar to
%   XY(2,:) at the HOT end, and returns the colours in order (Kx3, 0-255).
%   Use it with irt.readAVI(..., 'Mapping','span', 'Span',[Tmin Tmax],
%   'Palette', PAL), where Tmin/Tmax are the scale limits printed at the
%   two ends of the bar.
%
%   Get a frame with  F = irt.aviFrame(file, 1);  and find the bar ends
%   with  image(F); axis image; [x,y] = ginput(2);
%
%   See also irt.readAVI, irt.aviFrame
f = double(frame);
if size(f, 3) < 3
    error('irt:avi:bar', 'A colour bar can only be read from a colour (RGB) frame.');
end
n = max(2, ceil(hypot(xy(2, 1) - xy(1, 1), xy(2, 2) - xy(1, 2))) + 1);
xs = min(max(round(linspace(xy(1, 1), xy(2, 1), n)), 1), size(f, 2));
ys = min(max(round(linspace(xy(1, 2), xy(2, 2), n)), 1), size(f, 1));
pal = zeros(n, 3);
for c = 1:3
    pal(:, c) = f(sub2ind(size(f), ys, xs, c * ones(1, n)));
end
keep = [true; any(diff(pal, 1, 1) ~= 0, 2)];     % drop repeated neighbours
pal = pal(keep, :);
if size(pal, 1) < 2
    error('irt:avi:bar', 'The selected line has a single colour - click the two ends of the colour bar.');
end
end
