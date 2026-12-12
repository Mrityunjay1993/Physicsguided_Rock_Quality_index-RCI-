function out = aviExtract(file, outDir, varargin)
%IRT.AVIEXTRACT  Extract all frames of a thermal AVI to image and/or temperature files.
%   OUT = irt.aviExtract(FILE, OUTDIR) writes every frame of the AVI to
%   OUTDIR, one file per frame, streaming (the video never has to fit in
%   memory):
%     frame_00001.png  the frame exactly as stored, lossless (16-bit PNG
%                      for 16-bit video, grey/indexed/RGB PNG otherwise)
%     frame_00001.csv  pixel-wise temperature matrix (deg C), when a
%                      temperature conversion is given (see irt.readAVI)
%     frames.csv       index: frame number, time (s), file names
%
%   Conversion options are those of irt.readAVI ('Preset', 'Gain',
%   'Offset', 'Span', 'Palette', ...). Example:
%     irt.aviExtract('test07.avi', 'D:\test07_frames', 'Preset', 'flir-tlinear-0.01k');
%
%   Other options:
%     'Format'       'auto' (default: PNG, plus CSV when temperatures are
%                    defined) | 'png' | 'csv' | 'both'
%     'Frames', 'FrameStep'   subset of frames
%     'Prefix'       file name prefix (default 'frame_')
%     'CSVFormat'    number format (default '%.3f')
%     'ProgressFcn'  called as fcn(k, N) after each frame
%     'Verbose'      true (default)
%   OUT reports the number of frames, the folder and the conversion used.
%
%   See also irt.readAVI, irt.aviInfo

p = inputParser;
p.FunctionName = 'irt.aviExtract';
p.addParameter('Mapping', 'auto');
p.addParameter('Gain', []);
p.addParameter('Offset', []);
p.addParameter('Preset', '');
p.addParameter('Span', []);
p.addParameter('Palette', []);
p.addParameter('PaletteTolerance', 30);
p.addParameter('Levels', []);
p.addParameter('PixelFormat', 'auto');
p.addParameter('Frames', []);
p.addParameter('FrameStep', 1);
p.addParameter('FrameRate', []);
p.addParameter('Format', 'auto');
p.addParameter('Prefix', 'frame_');
p.addParameter('CSVFormat', '%.3f');
p.addParameter('ProgressFcn', []);
p.addParameter('Verbose', true);
p.parse(varargin{:});
opt = p.Results;
file = char(file);

info = irt.aviInfo(file);
frames = opt.Frames;
if isempty(frames)
    frames = 1:opt.FrameStep:info.NumFrames;
end
frames = frames(:).';
N = numel(frames);
if exist(outDir, 'dir') ~= 7
    mkdir(outDir);
end
r = irt.internal.aviOpen(info, opt.PixelFormat);
cleanup = onCleanup(@() closeReader(r));
[first, r] = irt.internal.aviReadRaw(r, frames(1));
conv = irt.internal.aviConverter(info, first, opt);
fmt = lower(char(opt.Format));
if strcmp(fmt, 'auto')
    if strcmp(conv.units, 'level'), fmt = 'png'; else, fmt = 'both'; end
end
doPNG = any(strcmp(fmt, {'png', 'both'}));
doCSV = any(strcmp(fmt, {'csv', 'both'}));
fr = info.FrameRate;
if ~isempty(opt.FrameRate), fr = opt.FrameRate; end
nd = max(5, numel(sprintf('%d', info.NumFrames)));
nameFmt = sprintf('%s%%0%dd', opt.Prefix, nd);
if opt.Verbose
    fprintf('irt.aviExtract: %d frames -> %s (%s; %s)\n', N, outDir, fmt, conv.desc);
end

idx = fopen(fullfile(outDir, 'frames.csv'), 'w');
fprintf(idx, 'frame,time_s,png_file,csv_file\n');
for k = 1:N
    if k == 1
        raw = first;
    else
        [raw, r] = irt.internal.aviReadRaw(r, frames(k));
    end
    base = sprintf(nameFmt, frames(k));
    pngName = '';
    csvName = '';
    if doPNG
        pngName = [base, '.png'];
        if size(raw, 3) == 1 && info.IsIndexed && ~isempty(info.Palette) && r.fid >= 0
            imwrite(raw, info.Palette / 255, fullfile(outDir, pngName));   % keep palette
        else
            imwrite(raw, fullfile(outDir, pngName));
        end
    end
    if doCSV
        csvName = [base, '.csv'];
        irt.internal.writeMatrixCSV(fullfile(outDir, csvName), irt.internal.aviConvert(raw, conv), opt.CSVFormat);
    end
    fprintf(idx, '%d,%.6f,%s,%s\n', frames(k), (frames(k) - 1) / fr, pngName, csvName);
    if ~isempty(opt.ProgressFcn)
        opt.ProgressFcn(k, N);
    end
    if opt.Verbose && (mod(k, 500) == 0 || k == N)
        fprintf('  %d / %d frames written\n', k, N);
    end
end
fclose(idx);
out = struct('NumFrames', N, 'Folder', outDir, 'Format', fmt, 'Conversion', conv.desc, ...
    'Units', conv.units, 'FrameRate', fr, 'Info', rmfield(info, {'FrameOffsets', 'FrameSizes'}));
end

function closeReader(r)
if r.fid >= 0, fclose(r.fid); end
end
