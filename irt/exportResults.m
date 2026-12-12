function exportResults(R, outDir, varargin)
%IRT.EXPORTRESULTS  Save irt.analyze results as CSV (Excel/Origin-ready) and MAT.
%   irt.exportResults(R, OUTDIR) writes:
%     timeseries.csv        one row per frame: frame, time_s, datetime, mean,
%                           max, min, median, std, range, entropy
%                           (+ d_* columns for differential images)
%     temperature.csv       pixel-wise temperature (single image)
%     mean_temperature.csv  per-pixel mean over time (sequence)
%     std_map.csv           pixel-wise std map (local or temporal)
%     entropy_map.csv       pixel-wise entropy map (local or temporal)
%     results.mat           the full struct R (including the temperature stack)
%
%   Options:
%     'Frames'  true: also write every frame's temperature matrix to
%               OUTDIR/frames/frame_00001.csv ... (default false)
%     'Mat'     true (default) | false
%     'Format'  number format for CSV, default '%.4f'

p = inputParser;
p.FunctionName = 'irt.exportResults';
p.addParameter('Frames', false);
p.addParameter('Mat', true);
p.addParameter('Format', '%.4f');
p.parse(varargin{:});
opt = p.Results;
fmt = opt.Format;

if exist(outDir, 'dir') ~= 7
    mkdir(outDir);
end
w = @(name, M) irt.internal.writeMatrixCSV(fullfile(outDir, name), M, fmt);

% ---- time series
N = R.NumFrames;
cols = {'mean', 'max', 'min', 'median', 'std', 'range', 'entropy'};
src = {'Mean', 'Max', 'Min', 'Median', 'Std', 'Range', 'Entropy'};
X = zeros(N, 0);
hdr = {};
for k = 1:numel(cols)
    X(:, end + 1) = R.Stats.(src{k}); %#ok<AGROW>
    hdr{end + 1} = cols{k}; %#ok<AGROW>
end
if isfield(R, 'DiffStats')
    for k = 1:numel(cols)
        X(:, end + 1) = R.DiffStats.(src{k}); %#ok<AGROW>
        hdr{end + 1} = ['d_', cols{k}]; %#ok<AGROW>
    end
end
ds = repmat({''}, N, 1);
ok = isfinite(R.Time);
if any(ok)
    ds(ok) = cellstr(datestr(R.Time(ok), 'yyyy-mm-dd HH:MM:SS.FFF'));
end
fid = fopen(fullfile(outDir, 'timeseries.csv'), 'w');
if fid < 0
    error('irt:io:write', 'Cannot write to %s', outDir);
end
fprintf(fid, 'frame,time_s,datetime,%s\n', strjoin(hdr, ','));
rowFmt = ['%d,%.4f,%s', repmat([',', fmt], 1, size(X, 2)), '\n'];
for k = 1:N
    fprintf(fid, rowFmt, k, R.t(k), ds{k}, X(k, :));
end
fclose(fid);

% ---- maps
if N == 1
    w('temperature.csv', R.Temp);
else
    w('mean_temperature.csv', R.MeanMap);
end
w('std_map.csv', R.StdMap(:, :, 1));
w('entropy_map.csv', R.EntropyMap(:, :, 1));

% ---- every frame
if opt.Frames
    fdir = fullfile(outDir, 'frames');
    if exist(fdir, 'dir') ~= 7
        mkdir(fdir);
    end
    for k = 1:N
        irt.internal.writeMatrixCSV(fullfile(fdir, sprintf('frame_%05d.csv', k)), ...
            R.Data.Temp(:, :, k), fmt);
    end
end

% ---- MAT
if opt.Mat
    info = whos('R');
    if info.bytes > 1.9e9
        save(fullfile(outDir, 'results.mat'), 'R', '-v7.3');
    else
        save(fullfile(outDir, 'results.mat'), 'R', '-v7');
    end
end
fprintf('irt.exportResults: results written to %s\n', outDir);
end
