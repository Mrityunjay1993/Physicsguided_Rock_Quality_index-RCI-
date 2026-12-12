function T = raw2temp(raw, P, varargin)
%IRT.RAW2TEMP  Convert FLIR raw sensor counts to object temperature.
%   T = irt.raw2temp(RAW, P) converts raw counts (any numeric array) to
%   object surface temperature in deg C, using the radiometric parameter
%   struct P (as returned in S.Params by irt.readFLIR):
%
%     Emissivity, ObjectDistance (m), ReflectedTemp (C), AtmosphericTemp (C),
%     IRWindowTemp (C), IRWindowTransmission, RelativeHumidity (0-1),
%     PlanckR1, PlanckR2, PlanckB, PlanckF, PlanckO,
%     AtmTransAlpha1, AtmTransAlpha2, AtmTransBeta1, AtmTransBeta2, AtmTransX
%
%   T = irt.raw2temp(RAW, P, 'Units', 'K') returns kelvin.
%
%   Method (same model as ExifTool / the R package Thermimage, after
%   Minkina & Dudzik, "Infrared Thermography: Errors and Uncertainties"):
%     1. Atmospheric transmission tau from distance, humidity and air temp.
%     2. Radiance of the reflected surroundings, the atmosphere and an
%        optional external IR window is expressed in raw units with the
%        camera's Planck curve  raw(T) = R1 / (R2*(exp(B/T) - F)) - O.
%     3. These contributions are removed and the remainder is scaled by
%        emissivity and transmission to obtain the object's own radiance.
%     4. The Planck curve is inverted:  T = B / log(R1/(R2*(raw_obj+O)) + F).
%   Pixels where the inversion is undefined return NaN.

p = inputParser;
p.FunctionName = 'irt.raw2temp';
p.addParameter('Units', 'C');
p.parse(varargin{:});
units = upper(char(p.Results.Units));

raw = double(raw);
E   = P.Emissivity;
OD  = P.ObjectDistance;
RT  = P.ReflectedTemp;
AT  = P.AtmosphericTemp;
WT  = P.IRWindowTemp;
WTr = P.IRWindowTransmission;
RH  = P.RelativeHumidity;
if RH > 1, RH = RH / 100; end
R1 = P.PlanckR1; R2 = P.PlanckR2; B = P.PlanckB; F = P.PlanckF; O = P.PlanckO;
A1 = P.AtmTransAlpha1; A2 = P.AtmTransAlpha2;
B1 = P.AtmTransBeta1;  B2 = P.AtmTransBeta2;  X = P.AtmTransX;

% 1) Atmospheric transmission (window assumed half-way: two equal paths)
h2o = RH * exp(1.5587 + 0.06939 * AT - 0.00027816 * AT^2 + 0.00000068455 * AT^3);
tau = X * exp(-sqrt(OD / 2) * (A1 + B1 * sqrt(h2o))) + ...
      (1 - X) * exp(-sqrt(OD / 2) * (A2 + B2 * sqrt(h2o)));
tau1 = tau;
tau2 = tau;

% 2) Radiance of each disturbing source expressed in raw counts
planckRaw = @(tC) R1 / (R2 * (exp(B / (tC + 273.15)) - F)) - O;
rawRefl = planckRaw(RT);
rawAtm  = planckRaw(AT);
rawWin  = planckRaw(WT);
emisWin = 1 - WTr;
reflWin = 0;                                  % anti-reflective window assumed

attRefl1 = (1 - E) / E * rawRefl;
attAtm1  = (1 - tau1) / E / tau1 * rawAtm;
attWin   = emisWin / E / tau1 / WTr * rawWin;
attRefl2 = reflWin / E / tau1 / WTr * rawRefl;
attAtm2  = (1 - tau2) / E / tau1 / WTr / tau2 * rawAtm;

% 3) Object radiance in raw counts
rawObj = raw / E / tau1 / WTr / tau2 - attAtm1 - attAtm2 - attWin - attRefl1 - attRefl2;

% 4) Invert the Planck curve
T = NaN(size(raw));
den = R2 * (rawObj + O);
ok = den > 0;
arg = NaN(size(raw));
arg(ok) = R1 ./ den(ok) + F;
ok = ok & arg > 1;
T(ok) = B ./ log(arg(ok));                    % kelvin
if strcmp(units, 'C')
    T = T - 273.15;
elseif ~strcmp(units, 'K')
    error('irt:raw2temp:units', 'Units must be ''C'' or ''K''.');
end
end
