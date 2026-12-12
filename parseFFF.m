function F = parseFFF(b, varargin)
%IRT.PARSEFFF  Decode a FLIR "FFF" data block (raw thermal image + calibration).
%   F = irt.parseFFF(BYTES) decodes a uint8 vector that starts with the FLIR
%   "FFF" header. This is the container used inside radiometric JPEGs (in the
%   APP1 segments) and for each frame of a .seq file. Most users should call
%   irt.readFLIR or irt.readSequence instead.
%
%   Output struct F:
%     Raw          HxW uint16 raw sensor counts (byte order resolved)
%     Meta         camera / radiometric metadata from the CameraInfo record
%                  (emissivity, distance, Planck constants R1 R2 B F O,
%                  atmospheric constants, camera & lens model, date/time, ...)
%     RawFormat    'RAW' (uncompressed 16-bit) or 'PNG'
%     ByteSwapped  true if the 16-bit values were byte-swapped
%     BlockLength  length of the FFF block in bytes
%
%   Options:
%     'ByteSwap'  'auto' (default) | true | false
%                 Many FLIR cameras write PNG-coded raw data in the wrong byte
%                 order. 'auto' keeps whichever byte order gives the smoother
%                 image (a byte-swapped image is extremely noisy).
%     'ReadRaw'   true (default) | false  - false reads metadata only.
%
%   Layout reference: Phil Harvey's ExifTool FLIR tag documentation.

p = inputParser;
p.FunctionName = 'irt.parseFFF';
p.addParameter('ByteSwap', 'auto');
p.addParameter('ReadRaw', true);
p.parse(varargin{:});
opt = p.Results;
if isa(opt.ByteSwap, 'string'), opt.ByteSwap = char(opt.ByteSwap); end

rd = @irt.internal.rd;
b = uint8(b(:));
if numel(b) < 64
    error('irt:parseFFF:tooShort', 'FFF block is too short (%d bytes).', numel(b));
end
if ~(any(strcmp(char(b(1:3).'), {'FFF', 'AFF'})) && b(4) == 0)
    error('irt:parseFFF:badMagic', 'Data do not start with a FLIR "FFF" header.');
end

% Header byte order: the format version (offset 0x14) is 100..199
be = true;
ver = double(rd(b, 20, 'uint32', 1, be));
if ~(ver >= 100 && ver < 200)
    be = false;
    ver = double(rd(b, 20, 'uint32', 1, be));
    if ~(ver >= 100 && ver < 200)
        error('irt:parseFFF:version', 'Unrecognised FFF format version.');
    end
end
dirOff = double(rd(b, 24, 'uint32', 1, be));
nEnt   = double(rd(b, 28, 'uint32', 1, be));

% Record directory: 32-byte entries (type, subtype, version, id, offset, length, ...)
rawRec = [];
camRec = [];
blockEnd = dirOff + 32 * nEnt;
for k = 0:nEnt - 1
    e = dirOff + 32 * k;
    if e + 32 > numel(b), break; end
    typ = double(rd(b, e,      'uint16', 1, be));
    off = double(rd(b, e + 12, 'uint32', 1, be));
    len = double(rd(b, e + 16, 'uint32', 1, be));
    if typ == 0 || len == 0, continue; end
    blockEnd = max(blockEnd, off + len);
    if off + len > numel(b), continue; end          % truncated record
    if typ == 1  && isempty(rawRec), rawRec = [off, len]; end   % RawData
    if typ == 32 && isempty(camRec), camRec = [off, len]; end   % CameraInfo
end
if isempty(camRec)
    error('irt:parseFFF:noCameraInfo', ...
        'The FLIR data contain no CameraInfo record (radiometric calibration missing).');
end

F = struct();
F.Meta = parseCameraInfo(b(camRec(1) + 1 : camRec(1) + camRec(2)));
F.FormatVersion = ver;
F.BlockLength = blockEnd;
F.Raw = [];
F.RawFormat = '';
F.ByteSwapped = false;
if opt.ReadRaw
    if isempty(rawRec)
        error('irt:parseFFF:noRawData', 'The FLIR data contain no RawData record (no thermal image).');
    end
    [F.Raw, F.RawFormat, F.ByteSwapped] = parseRawData( ...
        b(rawRec(1) + 1 : rawRec(1) + rawRec(2)), opt.ByteSwap);
    F.Meta.RawWidth = size(F.Raw, 2);
    F.Meta.RawHeight = size(F.Raw, 1);
end
end

% =====================================================================
function be = recordByteOrder(r)
% FLIR records start with the 16-bit value 2; if it reads as >= 0x100 the
% record is big-endian (same rule as ExifTool).
v = irt.internal.rd(r, 0, 'uint16', 1, false);
be = ~isempty(v) && v >= 256;
end

% =====================================================================
function [img, fmt, swapped] = parseRawData(r, swapOpt)
rd = @irt.internal.rd;
be = recordByteOrder(r);
W = double(rd(r, 2, 'uint16', 1, be));
H = double(rd(r, 4, 'uint16', 1, be));
if numel(r) <= 40 || isempty(W) || isempty(H) || W == 0 || H == 0
    error('irt:parseFFF:badRaw', 'The RawData record is empty or malformed.');
end
d = r(33:end);                         % image data start at byte 0x20
autoSwap = ischar(swapOpt) && strcmpi(swapOpt, 'auto');
if isequal(double(d(1:4)).', [137 80 78 71])          % '\x89PNG'
    fmt = 'PNG';
    img = decodePNG(d);
    if autoSwap
        doSwap = roughness(swapbytes(img)) < roughness(img);
    else
        doSwap = logical(swapOpt);
    end
elseif d(1) == 255 && d(2) == 216
    error('irt:parseFFF:compressed', ['The raw thermal data are JPEG-LS compressed ' ...
        '(this is how FLIR .csq files store frames). This format is not supported: ' ...
        'export the recording as .seq, as radiometric JPEG frames, or as .csv/.mat ' ...
        'from FLIR Thermal Studio / ResearchIR, then read that.']);
else
    fmt = 'RAW';
    need = 2 * W * H;
    if numel(d) < need
        error('irt:parseFFF:truncated', 'RawData record is shorter than %dx%d pixels.', W, H);
    end
    v = typecast(reshape(d(1:need), 1, []), 'uint16');
    if be ~= irt.internal.hostIsBigEndian()
        v = swapbytes(v);
    end
    img = reshape(v, W, H).';
    doSwap = ~autoSwap && logical(swapOpt);
end
swapped = false;
if doSwap
    img = swapbytes(img);
    swapped = true;
end
end

% =====================================================================
function img = decodePNG(d)
tmp = [tempname(), '.png'];
fid = fopen(tmp, 'w');
if fid < 0
    error('irt:parseFFF:tmp', 'Cannot write temporary file for PNG decoding.');
end
fwrite(fid, d, 'uint8');
fclose(fid);
try
    img = imread(tmp);
catch err
    delete(tmp);
    rethrow(err);
end
delete(tmp);
if ~isa(img, 'uint16')
    error('irt:parseFFF:png8bit', ['The embedded 16-bit PNG decoded as %s. ' ...
        'This MATLAB/Octave image reader does not support 16-bit PNG.'], class(img));
end
if ndims(img) > 2
    img = img(:, :, 1);
end
end

% =====================================================================
function r = roughness(img)
x = double(img);
r = mean(mean(abs(diff(x, 1, 2)))) + mean(mean(abs(diff(x, 1, 1))));
end

% =====================================================================
function M = parseCameraInfo(c)
% Byte offsets follow the ExifTool FLIR::CameraInfo table.
be = recordByteOrder(c);
K = 273.15;
M = struct();
M.Emissivity           = num(c, 32,  'single', be);        % 0x20
M.ObjectDistance       = num(c, 36,  'single', be);        % 0x24  (m)
M.ReflectedTemp        = num(c, 40,  'single', be) - K;    % 0x28  (stored in K)
M.AtmosphericTemp      = num(c, 44,  'single', be) - K;    % 0x2C
M.IRWindowTemp         = num(c, 48,  'single', be) - K;    % 0x30
M.IRWindowTransmission = num(c, 52,  'single', be);        % 0x34
rh = num(c, 60, 'single', be);                             % 0x3C
if rh > 2, rh = rh / 100; end
M.RelativeHumidity     = rh;                               % fraction 0-1
M.PlanckR1             = num(c, 88,  'single', be);        % 0x58
M.PlanckB              = num(c, 92,  'single', be);        % 0x5C
M.PlanckF              = num(c, 96,  'single', be);        % 0x60
M.AtmTransAlpha1       = num(c, 112, 'single', be);        % 0x70
M.AtmTransAlpha2       = num(c, 116, 'single', be);        % 0x74
M.AtmTransBeta1        = num(c, 120, 'single', be);        % 0x78
M.AtmTransBeta2        = num(c, 124, 'single', be);        % 0x7C
M.AtmTransX            = num(c, 128, 'single', be);        % 0x80
M.CameraRangeMax       = num(c, 144, 'single', be) - K;    % 0x90
M.CameraRangeMin       = num(c, 148, 'single', be) - K;    % 0x94
M.CameraModel          = str(c, 212, 32);                  % 0xD4
M.CameraPartNumber     = str(c, 244, 16);                  % 0xF4
M.CameraSerialNumber   = str(c, 260, 16);                  % 0x104
M.CameraSoftware       = str(c, 276, 16);                  % 0x114
M.LensModel            = str(c, 368, 32);                  % 0x170
M.LensPartNumber       = str(c, 400, 16);                  % 0x190
M.LensSerialNumber     = str(c, 416, 16);                  % 0x1A0
M.FieldOfView          = num(c, 436, 'single', be);        % 0x1B4 (deg)
M.FilterModel          = str(c, 492, 16);                  % 0x1EC
M.PlanckO              = num(c, 776, 'int32',  be);        % 0x308
M.PlanckR2             = num(c, 780, 'single', be);        % 0x30C
M.RawValueRangeMin     = num(c, 784, 'uint16', be);        % 0x310
M.RawValueRangeMax     = num(c, 786, 'uint16', be);        % 0x312
M.RawValueMedian       = num(c, 824, 'uint16', be);        % 0x338
M.RawValueRange        = num(c, 828, 'uint16', be);        % 0x33C
sec = num(c, 900, 'uint32', be);                           % 0x384 Unix seconds
ms  = num(c, 904, 'uint32', be);                           % 0x388 milliseconds
tz  = num(c, 908, 'int16',  be);                           % 0x38C minutes
if ~isnan(sec) && sec > 0
    if isnan(ms), ms = 0; else, ms = mod(ms, 65536); end
    if isnan(tz), tz = 0; end
    M.DateTime = datenum(1970, 1, 1) + (sec - tz * 60) / 86400 + ms / 86400000;  % camera local time
    M.UTCOffsetMinutes = -tz;
else
    M.DateTime = NaN;
    M.UTCOffsetMinutes = NaN;
end
M.FocusDistance        = num(c, 1116, 'single', be);       % 0x45C (m)
M.FrameRate            = num(c, 1124, 'uint16', be);       % 0x464 (Hz)
end

function v = num(c, off, type, be)
v = irt.internal.rd(c, off, type, 1, be);
if isempty(v)
    v = NaN;
else
    v = double(v);
end
end

function s = str(c, off, len)
if off >= numel(c)
    s = '';
    return
end
x = c(off + 1 : min(off + len, numel(c)));
z = find(x == 0, 1);
if ~isempty(z)
    x = x(1:z - 1);
end
s = strtrim(char(reshape(x, 1, [])));
end
