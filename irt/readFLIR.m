function S = readFLIR(file, varargin)
%IRT.READFLIR  Read one FLIR radiometric image and return pixel temperatures.
%   S = irt.readFLIR(FILE) reads a FLIR radiometric JPEG (R-JPEG, as saved by
%   most FLIR cameras: E/T/Exx/Cx/AX8/A/SC series, FLIR ONE, Zenmuse XT/XTR)
%   or a bare .fff file, and converts every pixel to temperature.
%
%   Output struct S:
%     Temp        HxW double, object temperature per pixel (deg C by default)
%     Raw         HxW uint16 raw sensor counts
%     Params      radiometric parameters actually used (file values + overrides)
%     Meta        everything decoded from the camera record (model, lens,
%                 Planck constants, temperature range, date/time, ...)
%     Time        capture time as a MATLAB datenum (camera local time)
%     File, Units, RawFormat ('RAW' or 'PNG'), ByteSwapped
%
%   Override the settings stored in the file (e.g. a corrected emissivity
%   for your rock type, or the measured air temperature/humidity):
%     S = irt.readFLIR(FILE, 'Emissivity', 0.93, 'ObjectDistance', 0.8, ...
%                      'ReflectedTemp', 22.5, 'AtmosphericTemp', 23, ...
%                      'RelativeHumidity', 55);
%
%   Other options:
%     'Units'     'C' (default) | 'K'
%     'ByteSwap'  'auto' (default) | true | false
%
%   Example:
%     S = irt.readFLIR('IR_0001.jpg');
%     imagesc(S.Temp); axis image; colorbar; title('Temperature (deg C)')
%
%   See also irt.readSequence, irt.raw2temp, irt.analyze

p = inputParser;
p.FunctionName = 'irt.readFLIR';
irt.internal.addReadParams(p);
p.parse(varargin{:});
opt = p.Results;
file = char(file);

b = irt.internal.readBytes(file);
if numel(b) >= 2 && b(1) == 255 && b(2) == 216
    fff = irt.internal.jpegToFFF(b);
    if isempty(fff)
        error('irt:readFLIR:notRadiometric', ['No FLIR radiometric data in "%s". ' ...
            'The JPEG was probably saved without radiometry (e.g. edited, ' ...
            're-saved, or exported as a plain image).'], file);
    end
elseif numel(b) >= 4 && any(strcmp(char(b(1:3).'), {'FFF', 'AFF'})) && b(4) == 0
    fff = b;
else
    error('irt:readFLIR:format', ['"%s" is not a FLIR radiometric JPEG or FFF file. ' ...
        'For .seq use irt.readSEQ; for exported .csv use irt.readCSV.'], file);
end

F = irt.parseFFF(fff, 'ByteSwap', opt.ByteSwap);
P = irt.internal.buildParams(F.Meta, opt);

S = struct();
S.File = file;
S.Temp = irt.raw2temp(F.Raw, P, 'Units', opt.Units);
S.Raw = F.Raw;
S.Units = upper(char(opt.Units));
S.Params = P;
S.Meta = F.Meta;
S.Time = F.Meta.DateTime;
S.RawFormat = F.RawFormat;
S.ByteSwapped = F.ByteSwapped;
end
