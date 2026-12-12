function figs = plotResults(R)
%IRT.PLOTRESULTS  Figures for the output of irt.analyze.
%   FIGS = irt.plotResults(R)
%   Single image: temperature, local std and local entropy maps.
%   Sequence:     mean-temperature, temporal-std and temporal-entropy maps,
%                 plus time series of mean/max/min, spatial std and entropy
%                 (and of the differential images when available).

if strcmpi(R.Units, 'K')
    u = 'K';
elseif strcmpi(R.Units, 'C')
    u = '^{\circ}C';                      % TeX degree sign (MATLAB and Octave)
else
    u = R.Units;                          % e.g. 'level' for unconverted video
end
bu = baseUnit(R.Settings.Base);
w = R.Settings.Window;
figs = [];

if R.NumFrames == 1
    figs = figure('Name', 'irt: thermogram', 'Color', 'w', 'Position', [60 200 1250 400]);
    ax = subplot(1, 3, 1);
    showMap(ax, R.Temp, sprintf('Temperature (%s)', u), hot(256));
    ax = subplot(1, 3, 2);
    showMap(ax, R.StdMap, sprintf('Local std %dx%d (%s)', w, w, u), seqMap());
    ax = subplot(1, 3, 3);
    showMap(ax, R.EntropyMap, sprintf('Local entropy %dx%d (%s)', w, w, bu), seqMap());
    return
end

f1 = figure('Name', 'irt: pixel-wise maps', 'Color', 'w', 'Position', [60 200 1250 400]);
ax = subplot(1, 3, 1);
showMap(ax, R.MeanMap, sprintf('Mean temperature (%s)', u), hot(256));
ax = subplot(1, 3, 2);
showMap(ax, R.StdMap, sprintf('Temporal std (%s)', u), seqMap());
ax = subplot(1, 3, 3);
showMap(ax, R.EntropyMap, sprintf('Temporal entropy (%s)', bu), seqMap());

if any(strcmp(R.TimeSource, {'timestamp', 'framerate'}))
    x = R.t;
    xl = 'Time (s)';
else
    x = R.t + 1;
    xl = 'Frame';
end
hasDiff = isfield(R, 'DiffStats');
nr = 3 + hasDiff;
f2 = figure('Name', 'irt: time series', 'Color', 'w', 'Position', [100 60 850 220 * nr]);
subplot(nr, 1, 1);
plot(x, R.Stats.Max, 'r-', x, R.Stats.Mean, 'k-', x, R.Stats.Min, 'b-');
ylabel(sprintf('T (%s)', u));
legend('Max', 'Mean', 'Min', 'Location', 'northwest');
title('Frame temperature');
grid on;
subplot(nr, 1, 2);
if hasDiff
    plot(x, R.Stats.Std, 'k-', x, R.DiffStats.Std, 'm-');
    legend('T', ['\Delta', 'T'], 'Location', 'northwest');
else
    plot(x, R.Stats.Std, 'k-');
end
ylabel(sprintf('Std (%s)', u));
title('Spatial standard deviation');
grid on;
subplot(nr, 1, 3);
if hasDiff
    plot(x, R.Stats.Entropy, 'k-', x, R.DiffStats.Entropy, 'm-');
    legend('T', ['\Delta', 'T'], 'Location', 'northwest');
else
    plot(x, R.Stats.Entropy, 'k-');
end
ylabel(sprintf('Entropy (%s)', bu));
title('Thermal entropy');
grid on;
if hasDiff
    subplot(nr, 1, 4);
    plot(x, R.DiffStats.Max, 'r-', x, R.DiffStats.Mean, 'k-', x, R.DiffStats.Min, 'b-');
    ylabel(sprintf('\\DeltaT (%s)', u));
    legend('Max', 'Mean', 'Min', 'Location', 'northwest');
    title(['Differential image: ', R.DiffDefinition]);
    grid on;
end
xlabel(xl);
figs = [f1, f2];
end

% =====================================================================
function showMap(ax, M, ttl, cmap)
imagesc(ax, M);
axis(ax, 'image');
axis(ax, 'off');
colormap(ax, cmap);
colorbar(ax);
v = M(isfinite(M));
if ~isempty(v)
    lim = [min(v), max(v)];
    if lim(2) > lim(1)
        caxis(ax, lim);
    end
end
title(ax, ttl);
end

function c = seqMap()
if exist('parula', 'file') || exist('parula', 'builtin')
    c = parula(256);
elseif exist('viridis', 'file')
    c = viridis(256);
else
    c = jet(256);
end
end

function s = baseUnit(b)
if abs(b - 2) < eps
    s = 'bits';
elseif abs(b - exp(1)) < 1e-12
    s = 'nats';
else
    s = sprintf('log_{%g}', b);
end
end
