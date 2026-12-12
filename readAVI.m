function Q = readAVI(file, varargin)
%IRT.READAVI  Read a thermal AVI video into a temperature stack (all frames).
%   Q = irt.readAVI(FILE, ...) extracts every frame of the AVI and converts
%   the pixel values to temperature. Output fields match irt.readSequence
%   (Temp HxWxN, t, Time, Frames, Meta, Params, Units, Source='avi'), so the
%   result goes straight into irt.analyze, irt.ssl.autoLabel, irtApp, ...
%
%   An AVI stores pixel VALUES, not temperatures. How to convert depends on
%   how the video was made:
%
%   A) 16-bit radiometric video (FLIR ResearchIR / Thermal Studio "TLinear"
%      export, Optris, many scientific cameras): values map linearly to
%      temperature. Use a preset or your own gain/offset:
%        Q = irt.readAVI(f, 'Preset', 'flir-tlinear-0.01k');  % T = 0.01*v - 273.15
%        Q = irt.readAVI(f, 'Preset', 'flir-tlinear-0.1k');   % T = 0.1*v  - 273.15
%        Q = irt.readAVI(f, 'Preset', 'optris');              % T = (v - 1000)/10
%        Q = irt.readAVI(f, 'Gain', 0.04, 'Offset', -20);     % T = Gain*v + Offset
%      Check the export settings of your software - presets are common
%      conventions, not guaranteed for every camera.
%
%   B) 8-bit grey or false-colour video (screen recording / "visual" AVI):
%      each grey level or colour stands for a temperature between the
%      colour-scale limits shown in the video. Give the limits, and for
%      colour videos the colour bar:
%        Q = irt.readAVI(f, 'Span', [20 45]);                 % grey video
%        F = irt.aviFrame(f, 1);  image(F); [x, y] = ginput(2);  % cold end, hot end
%        pal = irt.aviColourBar(F, [x y]);
%        Q = irt.readAVI(f, 'Span', [20 45], 'Palette', pal); % colour video
%      Pixels whose colour is not in the bar (text, crosshair) become NaN.
%      IMPORTANT: the scale must have been LOCKED during recording. With
%      automatic range (AGC) each frame has its own scale and the values are
%      not comparable between frames.
%
%   C) Without any of these, pixel levels are returned (Q.Units = 'level').
%
%   Options:
%     'Mapping'           'auto' (default) | 'linear' | 'span' | 'none'
%     'Gain', 'Offset'    linear conversion T = Gain*value + Offset
%     'Preset'            'flir-tlinear-0.01k' | 'flir-tlinear-0.1k' | 'optris'
%     'Span'              [Tmin Tmax] of the video's colour scale
%     'Palette'           Kx3 colour bar (0-255 or 0-1), or a colormap name
%     'PaletteTolerance'  max RGB distance to accept a colour (default 30)
%     'Levels'            number of grey levels for 'span' (default 256 / 65536)
%     'PixelFormat'       16-bit DIB: 'auto' (= grey) | 'gray16' | 'rgb555'
%     'Frames'            frame indices to read (default all)
%     'FrameStep'         read every n-th frame (default 1)
%     'FrameRate'         override the frame rate stored in the file
%     'Class'             'single' (default) | 'double'
%     'ReturnRaw'         also return the stored pixel values (Q.Raw)
%     'Verbose'           true (default)
%
%   Uncompressed AVIs (8/16-bit grey, 8-bit palette, 24/32-bit colour) are
%   decoded directly, bit-exactly, including OpenDML files > 4 GB.
%   Compressed AVIs (MJPEG, H.264, ...) use MATLAB's VideoReader; their
%   compression adds errors, so prefer uncompressed exports for measurement.
%
%   See also irt.aviExtract, irt.aviInfo, irt.aviFrame, irt.aviColourBar

p = inputParser;
p.FunctionName = 'irt.readAVI';
addAviParams(p);
p.addParameter('Frames', []);
p.addParameter('FrameStep', 1);
p.addParameter('FrameRate', []);
p.addParameter('Class', 'single');
p.addParameter('ReturnRaw', false);
p.addParameter('Verbose', true);
p.parse(varargin{:});
opt = p.Results;
file = char(file);

info = irt.aviInfo(file);
if info.NumFrames == 0
    error('irt:avi:empty', 'No video frames found in %s', file);
end
frames = opt.Frames;
if isempty(frames)
    frames = 1:opt.FrameStep:info.NumFrames;
end
frames = frames(:).';
if any(frames < 1 | frames > info.NumFrames | frames ~= round(frames))
    error('irt:avi:frames', 'Frame indices must be integers in 1..%d.', info.NumFrames);
end
N = numel(frames);
if opt.Verbose
    fprintf('irt.readAVI: %s, %dx%d, %d-bit %s, %.4g fps, %d frames; reading %d ...\n', ...
        info.File, info.Width, info.Height, info.BitCount, info.Codec, info.FrameRate, ...
        info.NumFrames, N);
end
r = irt.internal.aviOpen(info, opt.PixelFormat);
cleanup = onCleanup(@() closeReader(r));

[first, r] = irt.internal.aviReadRaw(r, frames(1));
conv = irt.internal.aviConverter(info, first, opt);
[H, W, ~] = size(first);
Temp = zeros(H, W, N, opt.Class);
if opt.ReturnRaw
    Raw = zeros([size(first), N], class(first));
end
for k = 1:N
    if k == 1
        raw = first;
    else
        [raw, r] = irt.internal.aviReadRaw(r, frames(k));
    end
    Temp(:, :, k) = irt.internal.aviConvert(raw, conv);
    if opt.ReturnRaw
        if ndims(first) == 3, Raw(:, :, :, k) = raw; else, Raw(:, :, k) = raw; end
    end
    if opt.Verbose && (mod(k, 500) == 0 || k == N)
        fprintf('  %d / %d frames\n', k, N);
    end
end
if ~isempty(conv.warning)
    warning('irt:avi:conversion', '%s', conv.warning);
end

fr = info.FrameRate;
if ~isempty(opt.FrameRate), fr = opt.FrameRate; end
Q = struct();
Q.File = file;
Q.Source = 'avi';
Q.Temp = Temp;
Q.Time = NaN(N, 1);
if isfinite(fr) && fr > 0
    Q.t = (frames(:) - frames(1)) / fr;
    Q.TimeSource = 'framerate';
else
    Q.t = frames(:) - frames(1);
    Q.TimeSource = 'index';
end
Q.Files = {file};
Q.Frames = frames(:);
Q.NumFramesInFile = info.NumFrames;
Q.FrameRate = fr;
meta = rmfield(info, {'FrameOffsets', 'FrameSizes'});
meta.Conversion = conv.desc;
Q.Meta = meta;
Q.Params = struct('Mapping', conv.mode, 'Description', conv.desc, 'Gain', conv.gain, ...
    'Offset', conv.offset, 'Span', conv.span, 'Levels', conv.levels, ...
    'Palette', conv.palette, 'SuggestedPreset', conv.suggestedPreset);
Q.Units = conv.units;
if opt.ReturnRaw
    Q.Raw = Raw;
end
end

function closeReader(r)
if r.fid >= 0, fclose(r.fid); end
end

function addAviParams(p)
p.addParameter('Mapping', 'auto');
p.addParameter('Gain', []);
p.addParameter('Offset', []);
p.addParameter('Preset', '');
p.addParameter('Span', []);
p.addParameter('Palette', []);
p.addParameter('PaletteTolerance', 30);
p.addParameter('Levels', []);
p.addParameter('PixelFormat', 'auto');
end
