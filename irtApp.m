function fig = irtApp()
%IRTAPP  Point-and-click user interface for the FLIR Thermal Toolbox.
%   irtApp opens a window with two tabs:
%
%   1. THERMAL ANALYSIS
%      Load a FLIR radiometric image, a folder of images, a .seq video or a
%      CSV/MAT export; adjust emissivity and other settings; draw a region of
%      interest; then view pixel-wise temperature, differential images, local
%      and temporal std / entropy maps, per-frame time series and the
%      temperature history of any pixel you click. Export everything to CSV,
%      MAT and PNG.
%
%   2. SELF-SUPERVISED LEARNING
%      Add one test per specimen, auto-label patches (thermal entropy,
%      squared LBP error, std, sample ID), train the network with live
%      learning curves, save/load the model, and let it label a new test.
%
%   FIG = irtApp returns the figure handle. getappdata(FIG, 'api') gives
%   functions for scripting the app (used by the tests).
%
%   Works in MATLAB (R2016b or newer, no toolboxes) and GNU Octave 8+.
%
%   See also irt.analyze, irt.ssl.train

addpath(fileparts(mfilename('fullpath')));
scr = get(0, 'ScreenSize');
W = min(1400, scr(3) - 40);
H = min(860, scr(4) - 90);
fig = figure('Name', 'FLIR Thermal Toolbox', 'NumberTitle', 'off', ...
    'MenuBar', 'none', 'ToolBar', 'figure', 'Color', [0.94 0.94 0.94], ...
    'Units', 'pixels', 'Position', [20, max(40, scr(4) - H - 60), W, H], ...
    'HandleVisibility', 'callback', 'CloseRequestFcn', @(s, e) delete(s));
h = buildUI(fig);
setappdata(fig, 'h', h);
setappdata(fig, 'S', initState());
setappdata(fig, 'busy', false);
setappdata(fig, 'stop', false);
setappdata(fig, 'api', makeApi(fig));
switchTab(fig, 1);
drawEmpty(fig);
status(fig, 'Ready. Step 1: load a FLIR image, a folder of images, or a .seq / .csv file.');
if nargout == 0
    clear fig
end
end

% =====================================================================
%  STATE
% =====================================================================
function S = initState()
S = struct();
S.Q = [];            % loaded data (struct from irt.readSequence)
S.src = '';          % source path
S.R = [];            % analysis result (irt.analyze)
S.mask = [];         % ROI mask
S.roiXY = [];        % ROI outline
S.frame = 1;
S.pixel = [];        % [row col]
S.localKey = '';     % cache key for local maps
S.localStd = [];
S.localEnt = [];
S.climT = [];        % fixed colour range for temperature
S.samples = struct('src', {}, 'name', {}, 'mask', {});
S.D = [];            % self-labelled dataset
S.model = [];
S.liveHist = [];
S.L = [];            % labelled sequence
S.sslFrame = 1;
S.aviPalette = [];  % colour bar of a false-colour AVI
end

% =====================================================================
%  USER INTERFACE
% =====================================================================
function h = buildUI(fig)
h = struct();
cb = @(fn) @(s, e) runSafe(fig, fn);
d = uchar('deg');

% ---- top bar and status bar
h.tab1 = uicontrol(fig, 'Style', 'togglebutton', 'String', '1  Thermal analysis', ...
    'Units', 'normalized', 'Position', [0.005 0.955 0.16 0.04], 'FontWeight', 'bold', ...
    'Callback', @(s, e) switchTab(fig, 1));
h.tab2 = uicontrol(fig, 'Style', 'togglebutton', 'String', '2  Self-supervised learning', ...
    'Units', 'normalized', 'Position', [0.168 0.955 0.18 0.04], 'FontWeight', 'bold', ...
    'Callback', @(s, e) switchTab(fig, 2));
uicontrol(fig, 'Style', 'pushbutton', 'String', 'Help', 'Units', 'normalized', ...
    'Position', [0.935 0.955 0.06 0.04], 'Callback', @(s, e) showHelp());
h.status = uicontrol(fig, 'Style', 'text', 'String', '', 'Units', 'normalized', ...
    'Position', [0.005 0.003 0.99 0.03], 'HorizontalAlignment', 'left', ...
    'BackgroundColor', [0.86 0.90 0.96]);

% =========================== TAB 1 ===================================
h.p1L = uipanel(fig, 'Units', 'normalized', 'Position', [0.005 0.04 0.245 0.91]);
h.p1R = uipanel(fig, 'Units', 'normalized', 'Position', [0.253 0.04 0.742 0.91], 'Title', 'Results');
P = h.p1L;
R = 34;
hdr(P, 1, R, '1. Load data');
btn(P, 2, R, 0.00, 0.32, 'Image...', cb(@onOpenImage));
btn(P, 2, R, 0.34, 0.32, 'Folder...', cb(@onOpenFolder));
btn(P, 2, R, 0.68, 0.32, '.seq .avi .csv...', cb(@onOpenFile));
h.srcInfo = txt(P, 3, R, 0, 1, 'No data loaded', 2);

hdr(P, 6, R, '2. Radiometric settings (blank = value in file)');
txt(P, 7, R, 0.00, 0.30, 'Emissivity');
h.eEmis = edt(P, 7, R, 0.30, 0.18, '');
txt(P, 7, R, 0.52, 0.30, 'Distance (m)');
h.eDist = edt(P, 7, R, 0.82, 0.18, '');
txt(P, 8, R, 0.00, 0.30, ['Reflected (', d, 'C)']);
h.eRefl = edt(P, 8, R, 0.30, 0.18, '');
txt(P, 8, R, 0.52, 0.30, ['Air (', d, 'C)']);
h.eAir = edt(P, 8, R, 0.82, 0.18, '');
txt(P, 9, R, 0.00, 0.30, 'Humidity (%)');
h.eRH = edt(P, 9, R, 0.30, 0.18, '');
txt(P, 9, R, 0.52, 0.30, 'Frames/s');
h.eFR = edt(P, 9, R, 0.82, 0.18, '');
btn(P, 10, R, 0.30, 0.70, 'Apply & reload', cb(@onReload));
h.paramInfo = txt(P, 11, R, 0, 1, '', 2);

hdr(P, 14, R, '3. Analysis settings');
txt(P, 15, R, 0.00, 0.30, 'Window (px)');
h.eWin = edt(P, 15, R, 0.30, 0.18, '7');
txt(P, 15, R, 0.52, 0.30, ['Bin width (', d, 'C)']);
h.eBin = edt(P, 15, R, 0.82, 0.18, '0.1');
txt(P, 16, R, 0.00, 0.30, 'Differential');
h.pDiff = pop(P, 16, R, 0.30, 0.70, {'none', 'T(k) - T(first frame)', 'T(k) - T(previous frame)'}, []);
txt(P, 17, R, 0.00, 0.30, 'ROI');
btn(P, 17, R, 0.30, 0.23, 'Rectangle', cb(@onRoiRect));
btn(P, 17, R, 0.535, 0.23, 'Polygon', cb(@onRoiPoly));
btn(P, 17, R, 0.77, 0.23, 'Clear', cb(@onRoiClear));
h.roiInfo = txt(P, 18, R, 0, 1, 'ROI: whole image');
h.bRun = btn(P, 19.3, R, 0.1, 0.8, 'RUN ANALYSIS', cb(@onRun), 1.4);
set(h.bRun, 'FontWeight', 'bold', 'BackgroundColor', [0.80 0.92 0.80]);

hdr(P, 22, R, '4. Export');
btn(P, 23, R, 0.00, 0.49, 'Results (CSV + MAT)...', cb(@onExport));
btn(P, 23, R, 0.51, 0.49, 'Shown map (CSV)...', cb(@onSaveCSV));
btn(P, 24, R, 0.00, 0.49, 'View (PNG)...', cb(@onSavePNG));
btn(P, 24, R, 0.51, 0.49, 'Time series (CSV)...', cb(@onSaveSeries));

hdr(P, 26, R, '5. AVI video -> temperature');
txt(P, 27, R, 0.00, 0.30, 'Conversion');
h.pAviMode = pop(P, 27, R, 0.30, 0.70, {'Auto', 'Linear: gain x value + offset', ...
    'Colour scale: Tmin to Tmax', 'None: keep pixel levels'}, []);
txt(P, 28, R, 0.00, 0.30, 'Preset');
h.pPreset = pop(P, 28, R, 0.30, 0.70, {'(none)', 'FLIR TLinear 0.01 K (16-bit)', ...
    'FLIR TLinear 0.1 K (16-bit)', 'Optris (16-bit)'}, cb(@onPreset));
txt(P, 29, R, 0.00, 0.30, 'Gain');
h.eGain = edt(P, 29, R, 0.30, 0.18, '');
txt(P, 29, R, 0.52, 0.30, 'Offset');
h.eOffset = edt(P, 29, R, 0.82, 0.18, '');
txt(P, 30, R, 0.00, 0.30, ['Tmin (', d, 'C)']);
h.eTmin = edt(P, 30, R, 0.30, 0.18, '');
txt(P, 30, R, 0.52, 0.30, ['Tmax (', d, 'C)']);
h.eTmax = edt(P, 30, R, 0.82, 0.18, '');
btn(P, 31, R, 0.00, 0.49, 'Pick colour bar', cb(@onPickBar));
btn(P, 31, R, 0.51, 0.49, 'Clear colour bar', cb(@onClearBar));
h.barInfo = txt(P, 32, R, 0, 1, 'Colour bar: none');
h.bExtract = btn(P, 33.1, R, 0.00, 1.00, 'Extract all frames of the AVI (PNG + CSV)...', cb(@onExtract));
set(h.bExtract, 'Enable', 'off');

% ---- right side
P = h.p1R;
uicontrol(P, 'Style', 'text', 'String', 'Show:', 'Units', 'normalized', ...
    'Position', [0.01 0.945 0.05 0.035], 'HorizontalAlignment', 'left');
h.pShow = uicontrol(P, 'Style', 'popupmenu', 'Units', 'normalized', ...
    'Position', [0.06 0.95 0.30 0.035], 'String', showOptions(), ...
    'Callback', cb(@onShow));
uicontrol(P, 'Style', 'text', 'String', 'Colours:', 'Units', 'normalized', ...
    'Position', [0.38 0.945 0.06 0.035], 'HorizontalAlignment', 'left');
h.pCmap = uicontrol(P, 'Style', 'popupmenu', 'Units', 'normalized', ...
    'Position', [0.44 0.95 0.10 0.035], 'String', {'hot', 'jet', 'parula', 'gray', 'bone'}, ...
    'Callback', cb(@onShow));
h.cFixed = uicontrol(P, 'Style', 'checkbox', 'String', 'Same scale, all frames', ...
    'Units', 'normalized', 'Position', [0.56 0.95 0.22 0.035], 'Value', 1, ...
    'Callback', cb(@onShow));
h.ax = axes('Parent', P, 'Units', 'normalized', 'Position', [0.04 0.33 0.55 0.60]);
h.axCb = axes('Parent', P, 'Units', 'normalized', 'Position', [0.60 0.33 0.015 0.60]);
h.info = uicontrol(P, 'Style', 'listbox', 'Units', 'normalized', ...
    'Position', [0.665 0.56 0.33 0.375], 'String', {}, 'FontName', fixedFont(), ...
    'BackgroundColor', 'w', 'Max', 2, 'Min', 0, 'Value', []);
h.axPix = axes('Parent', P, 'Units', 'normalized', 'Position', [0.70 0.335 0.285 0.18]);
h.slider = uicontrol(P, 'Style', 'slider', 'Units', 'normalized', ...
    'Position', [0.10 0.255 0.42 0.03], 'Min', 1, 'Max', 2, 'Value', 1, ...
    'Enable', 'off', 'Callback', cb(@onSlider));
h.bPrev = uicontrol(P, 'Style', 'pushbutton', 'String', '<', 'Units', 'normalized', ...
    'Position', [0.04 0.255 0.03 0.03], 'Callback', cb(@onPrev));
h.bNext = uicontrol(P, 'Style', 'pushbutton', 'String', '>', 'Units', 'normalized', ...
    'Position', [0.07 0.255 0.03 0.03], 'Callback', cb(@onNext));
h.frameInfo = uicontrol(P, 'Style', 'text', 'String', '', 'Units', 'normalized', ...
    'Position', [0.53 0.25 0.20 0.035], 'HorizontalAlignment', 'left');
uicontrol(P, 'Style', 'text', 'String', 'Series:', 'Units', 'normalized', ...
    'Position', [0.74 0.25 0.05 0.035], 'HorizontalAlignment', 'left');
h.pSeries = uicontrol(P, 'Style', 'popupmenu', 'Units', 'normalized', ...
    'Position', [0.79 0.255 0.20 0.035], 'String', seriesOptions(), 'Callback', cb(@onSeries));
h.axTS = axes('Parent', P, 'Units', 'normalized', 'Position', [0.06 0.06 0.92 0.16]);

% =========================== TAB 2 ===================================
h.p2L = uipanel(fig, 'Units', 'normalized', 'Position', [0.005 0.04 0.245 0.91]);
h.p2R = uipanel(fig, 'Units', 'normalized', 'Position', [0.253 0.04 0.742 0.91], 'Title', 'Results');
P = h.p2L;
hdr(P, 1, R, '1. Training specimens (one test each)');
h.lbSamples = uicontrol(P, 'Style', 'listbox', 'Units', 'normalized', ...
    'Position', gp(2, R, 0, 1, 4), 'String', {}, 'BackgroundColor', 'w', ...
    'Max', 2, 'Min', 0, 'Value', []);
btn(P, 6, R, 0.00, 0.32, 'Add folder...', cb(@onAddFolder));
btn(P, 6, R, 0.34, 0.32, 'Add file...', cb(@onAddFile));
btn(P, 6, R, 0.68, 0.32, 'Add loaded', cb(@onAddLoaded));
h.eName = edt(P, 7, R, 0.00, 0.40, '');
btn(P, 7, R, 0.42, 0.26, 'Rename', cb(@onRename));
btn(P, 7, R, 0.70, 0.30, 'Remove', cb(@onRemove));
txt(P, 8, R, 0, 1, 'Radiometric settings of tab 1 are applied.');

hdr(P, 9, R, '2. Automatic labels');
txt(P, 10, R, 0.00, 0.30, 'Patch (px)');
h.ePatch = edt(P, 10, R, 0.30, 0.18, '32');
txt(P, 10, R, 0.52, 0.30, 'Frames/test');
h.eMaxF = edt(P, 10, R, 0.82, 0.18, '200');
txt(P, 11, R, 0.00, 0.30, 'Per frame');
h.eMaxP = edt(P, 11, R, 0.30, 0.18, '40');
txt(P, 11, R, 0.52, 0.30, ['Bin (', d, 'C)']);
h.eBin2 = edt(P, 11, R, 0.82, 0.18, '0.1');
txt(P, 12, R, 0.00, 0.30, 'LBP error');
h.pMetric = pop(P, 12, R, 0.30, 0.22, {'sse', 'chi2', 'mse'}, []);
txt(P, 12, R, 0.52, 0.30, ['LBP thr. (', d, 'C)']);
h.eLBPthr = edt(P, 12, R, 0.82, 0.18, '0');
h.bLabel = btn(P, 13.2, R, 0.1, 0.8, 'AUTO-LABEL', cb(@onAutoLabel), 1.2);
set(h.bLabel, 'FontWeight', 'bold', 'BackgroundColor', [0.85 0.88 0.97]);
h.dInfo = txt(P, 14.6, R, 0, 1, 'No dataset yet');

hdr(P, 16, R, '3. Training');
txt(P, 17, R, 0.00, 0.30, 'Hidden layers');
h.eHidden = edt(P, 17, R, 0.30, 0.18, '256 64');
txt(P, 17, R, 0.52, 0.30, 'Epochs');
h.eEpochs = edt(P, 17, R, 0.82, 0.18, '60');
txt(P, 18, R, 0.00, 0.30, 'Mask ratio');
h.eMask = edt(P, 18, R, 0.30, 0.18, '0.25');
txt(P, 18, R, 0.52, 0.30, 'Learn rate');
h.eLR = edt(P, 18, R, 0.82, 0.18, '0.001');
h.bTrain = btn(P, 19.2, R, 0.0, 0.62, 'TRAIN', cb(@onTrain), 1.2);
set(h.bTrain, 'FontWeight', 'bold', 'BackgroundColor', [0.80 0.92 0.80]);
h.bStop = btn(P, 19.2, R, 0.66, 0.34, 'Stop', @(s, e) setappdata(fig, 'stop', true), 1.2);
btn(P, 20.6, R, 0.00, 0.49, 'Save model...', cb(@onSaveModel));
btn(P, 20.6, R, 0.51, 0.49, 'Load model...', cb(@onLoadModel));
h.mInfo = txt(P, 21.6, R, 0, 1, 'No model yet');

hdr(P, 23, R, '4. Let the model label a test');
btn(P, 24, R, 0.00, 0.32, 'Folder...', cb(@onLabelFolder));
btn(P, 24, R, 0.34, 0.32, 'File...', cb(@onLabelFile));
btn(P, 24, R, 0.68, 0.32, 'Loaded data', cb(@onLabelLoaded));
h.lInfo = txt(P, 25, R, 0, 1, '', 2);
btn(P, 27, R, 0.00, 0.49, 'Export labels (CSV)...', cb(@onExportLabels));

P = h.p2R;
uicontrol(P, 'Style', 'text', 'String', 'View:', 'Units', 'normalized', ...
    'Position', [0.01 0.945 0.05 0.035], 'HorizontalAlignment', 'left');
h.pView = uicontrol(P, 'Style', 'popupmenu', 'Units', 'normalized', ...
    'Position', [0.06 0.95 0.34 0.035], 'String', {'Learning curves', ...
    'Held-out check: model vs computed labels', 'Labelled test: time series', ...
    'Labelled test: maps'}, 'Callback', cb(@onView));
h.sslSlider = uicontrol(P, 'Style', 'slider', 'Units', 'normalized', ...
    'Position', [0.45 0.955 0.30 0.03], 'Min', 1, 'Max', 2, 'Value', 1, ...
    'Visible', 'off', 'Callback', cb(@onSSLSlider));
h.sslFrameInfo = uicontrol(P, 'Style', 'text', 'String', '', 'Units', 'normalized', ...
    'Position', [0.76 0.95 0.22 0.035], 'HorizontalAlignment', 'left', 'Visible', 'off');
h.sslPlot = uipanel(P, 'Units', 'normalized', 'Position', [0.005 0.21 0.99 0.73], ...
    'BorderType', 'none', 'BackgroundColor', 'w');
h.sslSummary = uicontrol(P, 'Style', 'listbox', 'Units', 'normalized', ...
    'Position', [0.01 0.01 0.98 0.19], 'String', {}, 'FontName', fixedFont(), ...
    'BackgroundColor', 'w', 'Max', 2, 'Min', 0, 'Value', []);
end

% ---- small layout helpers (normalized grid inside a panel) -------------
function p = gp(row, R, c0, w, nr)
if nargin < 5, nr = 1; end
rh = 1 / R;
m = 0.03;
bottom = 1 - (row - 1 + nr) * rh;
p = [m + c0 * (1 - 2 * m), bottom + 0.08 * rh, w * (1 - 2 * m), nr * rh - 0.16 * rh];
end

function c = hdr(P, row, R, s)
c = uicontrol(P, 'Style', 'text', 'String', s, 'Units', 'normalized', ...
    'Position', gp(row, R, 0, 1), 'HorizontalAlignment', 'left', 'FontWeight', 'bold');
end

function c = txt(P, row, R, c0, w, s, nr)
if nargin < 7, nr = 1; end
c = uicontrol(P, 'Style', 'text', 'String', s, 'Units', 'normalized', ...
    'Position', gp(row, R, c0, w, nr), 'HorizontalAlignment', 'left');
end

function c = edt(P, row, R, c0, w, s)
c = uicontrol(P, 'Style', 'edit', 'String', s, 'Units', 'normalized', ...
    'Position', gp(row, R, c0, w), 'BackgroundColor', 'w');
end

function c = btn(P, row, R, c0, w, s, fn, nr)
if nargin < 8, nr = 1; end
c = uicontrol(P, 'Style', 'pushbutton', 'String', s, 'Units', 'normalized', ...
    'Position', gp(row, R, c0, w, nr), 'Callback', fn);
end

function c = pop(P, row, R, c0, w, items, fn)
c = uicontrol(P, 'Style', 'popupmenu', 'String', items, 'Units', 'normalized', ...
    'Position', gp(row, R, c0, w), 'BackgroundColor', 'w');
if ~isempty(fn), set(c, 'Callback', fn); end
end

function o = showOptions()
o = {'Temperature', 'Differential: T - first frame', 'Local std (current frame)', ...
     'Local entropy (current frame)', 'Temporal std map (whole test)', ...
     'Temporal entropy map (whole test)', 'Mean temperature (whole test)'};
end

function o = seriesOptions()
o = {'Mean / max / min temperature', 'Std (SDIRT)', 'Thermal entropy', ...
     'Differential: std', 'Differential: entropy', 'Differential: mean / max / min'};
end

function f = fixedFont()
if exist('OCTAVE_VERSION', 'builtin') > 0
    f = 'monospace';
else
    f = 'FixedWidth';
end
end

function s = uchar(name)
% Special characters that display correctly in both MATLAB and Octave
octave = exist('OCTAVE_VERSION', 'builtin') > 0;
switch name
    case 'deg',   u = 176;  b = [194 176];
    case 'delta', u = 916;  b = [206 148];
    otherwise,    u = 63;   b = 63;
end
if octave, s = char(b); else, s = char(u); end
end

% =====================================================================
%  INFRASTRUCTURE
% =====================================================================
function runSafe(fig, fn)
if getappdata(fig, 'busy')
    status(fig, 'Busy - please wait for the current step to finish.');
    return
end
setappdata(fig, 'busy', true);
set(fig, 'Pointer', 'watch');
drawnow;
try
    fn(fig);
catch err
    status(fig, ['Error: ', err.message]);
    errordlg(err.message, 'FLIR Thermal Toolbox');
end
if ishandle(fig)
    setappdata(fig, 'busy', false);
    set(fig, 'Pointer', 'arrow');
end
end

function status(fig, s)
h = getappdata(fig, 'h');
set(h.status, 'String', ['  ', s]);
drawnow;
end

function switchTab(fig, k)
h = getappdata(fig, 'h');
on = {'off', 'on'};
set([h.p1L, h.p1R], 'Visible', on{(k == 1) + 1});
set([h.p2L, h.p2R], 'Visible', on{(k == 2) + 1});
set(h.tab1, 'Value', double(k == 1));
set(h.tab2, 'Value', double(k == 2));
end

function showHelp()
msg = {'THERMAL ANALYSIS', ...
    '1. Load a FLIR radiometric JPEG, a folder of them, or a .seq/.csv/.mat file.', ...
    '2. Optionally enter emissivity etc. (blank = camera value) and press Apply & reload.', ...
    '3. Optionally draw an ROI on the specimen face, set window and bin width.', ...
    '4. RUN ANALYSIS, then choose what to Show. Click pixels / time series.', ...
    '5. Export results (CSV + MAT), maps, figures.', '', ...
    'AVI VIDEO', ...
    '16-bit radiometric AVI: choose a preset or enter gain/offset (T = gain x value + offset).', ...
    'Grey or colour AVI: enter Tmin/Tmax of the on-screen scale; for colour, pick the colour bar.', ...
    'The scale must have been locked (no auto-range) during recording.', ...
    'Extract all frames writes one PNG (exact pixels) + one temperature CSV per frame.', '', ...
    'SELF-SUPERVISED LEARNING', ...
    '1. Add one test per specimen (folders, files, or the data loaded in tab 1).', ...
    '2. AUTO-LABEL: every patch gets entropy, squared LBP error, std, sample ID.', ...
    '3. TRAIN: watch the learning curves; Stop keeps the best model so far.', ...
    '4. Let the model label a new test; compare with computed labels.', '', ...
    'See README.md for methods and guidance.'};
msgbox(msg, 'Help');
end

function v = num(hEdit)
s = strtrim(get(hEdit, 'String'));
if isempty(s)
    v = [];
else
    v = str2double(s);
    if isnan(v)
        error('"%s" is not a number.', s);
    end
end
end

function a = readOverrides(h)
names = {'Emissivity', 'ObjectDistance', 'ReflectedTemp', 'AtmosphericTemp', 'RelativeHumidity', 'FrameRate'};
eds = [h.eEmis, h.eDist, h.eRefl, h.eAir, h.eRH, h.eFR];
a = {};
for k = 1:numel(names)
    v = num(eds(k));
    if ~isempty(v)
        a = [a, {names{k}, v}]; %#ok<AGROW>
    end
end
end

function s = shortName(src)
if isstruct(src)
    s = 'loaded data';
    return
end
[p, n, e] = fileparts(src);
if exist(src, 'dir') == 7
    [~, n] = fileparts(src);
    if isempty(n), [~, n] = fileparts(p); end
    s = n;
else
    s = [n, e];
end
end

% =====================================================================
%  TAB 1 - LOADING
% =====================================================================
function onOpenImage(fig)
[f, p] = uigetfile({'*.jpg;*.jpeg;*.JPG;*.JPEG;*.fff', 'FLIR radiometric image'}, 'Open FLIR image');
if isequal(f, 0), return; end
doLoad(fig, fullfile(p, f));
end

function onOpenFolder(fig)
d = uigetdir(pwd, 'Folder of FLIR radiometric JPEGs');
if isequal(d, 0), return; end
doLoad(fig, d);
end

function onOpenFile(fig)
[f, p] = uigetfile({'*.seq;*.avi;*.csv;*.txt;*.mat', 'FLIR .seq, AVI video, CSV/TXT export or MAT'}, 'Open sequence');
if isequal(f, 0), return; end
src = fullfile(p, f);
if isAviFile(src)
    if ~promptAvi(fig, src), return; end
end
doLoad(fig, src);
end

function onReload(fig)
S = getappdata(fig, 'S');
if isempty(S.src) || ~ischar(S.src)
    error('Load data from a file or folder first.');
end
doLoad(fig, S.src);
end

function doLoad(fig, src)
h = getappdata(fig, 'h');
S = getappdata(fig, 'S');
status(fig, sprintf('Loading %s ...', shortName(src)));
args = readOverrides(h);
if isAviFile(src)
    args = [args, aviArgsUI(fig)];
end
Q = irt.readSequence(src, args{:}, 'Verbose', false);
oldSize = [];
if ~isempty(S.Q), oldSize = [size(S.Q.Temp, 1), size(S.Q.Temp, 2)]; end
S.Q = Q;
S.src = src;
S.R = [];
S.frame = 1;
S.localKey = '';
if ~isequal(oldSize, [size(Q.Temp, 1), size(Q.Temp, 2)])
    S.mask = [];
    S.roiXY = [];
    S.pixel = [];
end
S.climT = robustRange(Q.Temp);
setappdata(fig, 'S', S);
N = size(Q.Temp, 3);
if N > 1
    set(h.slider, 'Enable', 'on', 'Min', 1, 'Max', N, 'Value', 1, ...
        'SliderStep', [1 / (N - 1), min(1, 10 / (N - 1))]);
else
    set(h.slider, 'Enable', 'off', 'Min', 1, 'Max', 2, 'Value', 1);
end
set(h.srcInfo, 'String', {shortName(src), sprintf('%d x %d px, %d frame(s)', ...
    size(Q.Temp, 1), size(Q.Temp, 2), N)});
d = uchar('deg');
isAvi = isfield(Q, 'Source') && strcmp(Q.Source, 'avi');
set(h.bExtract, 'Enable', ternary(isAvi, 'on', 'off'));
if isAvi
    m = Q.Meta;
    set(h.paramInfo, 'String', {sprintf('AVI %dx%d, %d-bit %s, %.4g fps', m.Width, m.Height, ...
        m.BitCount, m.Codec, m.FrameRate), ['Conversion: ', Q.Params.Description]});
elseif isfield(Q, 'Params') && isfield(Q.Params, 'Emissivity')
    P = Q.Params;
    set(h.paramInfo, 'String', {sprintf('Used: e %.3g, d %.3g m, RH %.0f%%', ...
        P.Emissivity, P.ObjectDistance, 100 * P.RelativeHumidity), ...
        sprintf('Refl. %.1f %sC, air %.1f %sC', P.ReflectedTemp, d, P.AtmosphericTemp, d)});
else
    set(h.paramInfo, 'String', {'Temperatures taken as stored in the file', ''});
end
updateRoiInfo(fig);
refreshAll(fig);
if isAvi && strcmp(Q.Units, 'level')
    hint = '';
    if ~isempty(Q.Params.SuggestedPreset)
        hint = sprintf(' Values look like preset %s.', Q.Params.SuggestedPreset);
    end
    status(fig, sprintf(['Loaded %s as PIXEL LEVELS (no temperature scale yet).%s Set gain/offset, ' ...
        'a preset or Tmin/Tmax in section 5, then Apply & reload.'], shortName(src), hint));
else
    status(fig, sprintf('Loaded %s: %d frame(s). Next: set ROI / settings and press RUN ANALYSIS.', ...
        shortName(src), N));
end
end

% =====================================================================
%  TAB 1 - AVI VIDEO
% =====================================================================
function tf = isAviFile(src)
tf = ischar(src) && numel(src) > 4 && strcmpi(src(end - 3:end), '.avi');
end

function a = aviArgsUI(fig)
h = getappdata(fig, 'h');
S = getappdata(fig, 'S');
modes = {'auto', 'linear', 'span', 'none'};
a = {'Mapping', modes{get(h.pAviMode, 'Value')}};
g = num(h.eGain);
o = num(h.eOffset);
if ~isempty(g), a = [a, {'Gain', g}]; end
if ~isempty(o), a = [a, {'Offset', o}]; end
t1 = num(h.eTmin);
t2 = num(h.eTmax);
if ~isempty(t1) && ~isempty(t2), a = [a, {'Span', [t1 t2]}]; end
if ~isempty(S.aviPalette), a = [a, {'Palette', S.aviPalette}]; end
end

function ok = promptAvi(fig, src)
% Ask for the missing conversion settings when an AVI is opened in Auto mode.
ok = true;
h = getappdata(fig, 'h');
if get(h.pAviMode, 'Value') ~= 1 || ~isempty(num(h.eGain)) || ~isempty(num(h.eOffset)) || ...
        (~isempty(num(h.eTmin)) && ~isempty(num(h.eTmax)))
    return
end
F = irt.aviFrame(src, 1);
if size(F, 3) == 1 && isa(F, 'uint16')
    m = median(double(F(:)));
    g0 = ''; o0 = ''; hint = 'No standard format recognised - check your export settings.';
    if m >= 25000 && m <= 40000
        g0 = '0.01'; o0 = '-273.15'; hint = 'Values look like FLIR TLinear 0.01 K (please confirm).';
    elseif m >= 2500 && m < 4500
        g0 = '0.1'; o0 = '-273.15'; hint = 'Values look like FLIR TLinear 0.1 K (please confirm).';
    elseif m >= 1000 && m < 2500
        g0 = '0.1'; o0 = '-100'; hint = 'Values look like Optris (T = (v-1000)/10) (please confirm).';
    end
    a = inputdlg({sprintf(['16-bit video: temperature = gain x value + offset.\n%s\n' ...
        'Cancel = load raw pixel levels.\n\nGain:'], hint), 'Offset:'}, 'AVI conversion', 1, {g0, o0});
    if isempty(a) || isempty(strtrim(a{1})), return; end
    set(h.eGain, 'String', strtrim(a{1}));
    set(h.eOffset, 'String', strtrim(a{2}));
    set(h.pAviMode, 'Value', 2);
    return
end
isColour = size(F, 3) == 3 && any(any(max(abs(double(F(:, :, 1)) - double(F(:, :, 2))), ...
    abs(double(F(:, :, 2)) - double(F(:, :, 3)))) > 3));
S = getappdata(fig, 'S');
if isColour && isempty(S.aviPalette)
    if ~pickBarInteractive(fig, F), return; end
end
a = inputdlg({sprintf(['Colour-scale limits shown in the video (the scale must have been\n' ...
    'LOCKED during recording). Cancel = load raw pixel levels.\n\nTmin (deg C) at the cold end:']), ...
    'Tmax (deg C) at the hot end:'}, 'AVI colour scale', 1, {'', ''});
if isempty(a) || isempty(strtrim(a{1})) || isempty(strtrim(a{2})), return; end
set(h.eTmin, 'String', strtrim(a{1}));
set(h.eTmax, 'String', strtrim(a{2}));
set(h.pAviMode, 'Value', 3);
end

function ok = pickBarInteractive(fig, F)
h = getappdata(fig, 'h');
cla(h.ax);
image(F, 'Parent', h.ax);
axis(h.ax, 'image');
title(h.ax, 'Click the COLD end, then the HOT end of the colour bar', 'FontWeight', 'bold', 'Color', 'r');
status(fig, 'Colour video: click the COLD end, then the HOT end of the on-screen colour bar.');
axes(h.ax);
[x, y] = ginput(2);
ok = numel(x) == 2;
if ok
    setBar(fig, irt.aviColourBar(F, [x(:), y(:)]));
end
end

function setBar(fig, pal)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
S.aviPalette = pal;
setappdata(fig, 'S', S);
if isempty(pal)
    set(h.barInfo, 'String', 'Colour bar: none');
else
    set(h.barInfo, 'String', sprintf('Colour bar: %d colours (cold -> hot)', size(pal, 1)));
end
end

function onPreset(fig)
h = getappdata(fig, 'h');
S = getappdata(fig, 'S');
g = {'', '0.01', '0.1', '0.1'};
o = {'', '-273.15', '-273.15', '-100'};
k = get(h.pPreset, 'Value');
if k == 1, return; end
set(h.eGain, 'String', g{k});
set(h.eOffset, 'String', o{k});
set(h.pAviMode, 'Value', 2);
if isAviFile(S.src)
    doLoad(fig, S.src);
end
end

function onPickBar(fig)
S = getappdata(fig, 'S');
if ~isAviFile(S.src), error('Load a colour AVI video first.'); end
F = irt.aviFrame(S.src, 1);
if size(F, 3) < 3, error('This video is not in colour: no colour bar needed.'); end
if pickBarInteractive(fig, F)
    reloadIfReady(fig);
else
    refreshAll(fig);
end
end

function pickBarXY(fig, xy)
S = getappdata(fig, 'S');
if ~isAviFile(S.src), error('Load a colour AVI video first.'); end
setBar(fig, irt.aviColourBar(irt.aviFrame(S.src, 1), xy));
reloadIfReady(fig);
end

function reloadIfReady(fig)
h = getappdata(fig, 'h');
S = getappdata(fig, 'S');
if ~isempty(num(h.eTmin)) && ~isempty(num(h.eTmax))
    if get(h.pAviMode, 'Value') == 1, set(h.pAviMode, 'Value', 3); end
    doLoad(fig, S.src);
else
    refreshAll(fig);
    status(fig, 'Colour bar set. Enter Tmin and Tmax (section 5), then Apply & reload.');
end
end

function onClearBar(fig)
setBar(fig, []);
status(fig, 'Colour bar cleared.');
end

function onExtract(fig)
S = getappdata(fig, 'S');
if ~isAviFile(S.src), error('Load an AVI video first.'); end
d = uigetdir(pwd, 'Folder for the extracted frames');
if isequal(d, 0), return; end
doExtract(fig, d);
end

function doExtract(fig, d)
S = getappdata(fig, 'S');
a = aviArgsUI(fig);
h = getappdata(fig, 'h');
fr = num(h.eFR);
if ~isempty(fr), a = [a, {'FrameRate', fr}]; end
out = irt.aviExtract(S.src, d, a{:}, 'Verbose', false, ...
    'ProgressFcn', @(k, n) extractProgress(fig, k, n));
if strcmp(out.Units, 'level')
    what = 'PNG images (no temperature scale set, so no CSV)';
else
    what = 'PNG images + temperature CSV files';
end
status(fig, sprintf('Extracted %d frames to %s: %s, index in frames.csv.', out.NumFrames, d, what));
end

function extractProgress(fig, k, n)
if mod(k, 25) == 0 || k == n
    status(fig, sprintf('Extracting frames: %d / %d', k, n));
end
end

function r = robustRange(T)
N = size(T, 3);
st = max(1, floor(size(T, 1) / 120));
v = T(1:st:end, 1:st:end, 1:max(1, ceil(N / 60)):N);
v = sort(double(v(isfinite(v))));
if isempty(v)
    r = [0 1];
    return
end
r = [v(max(1, round(0.002 * numel(v)))), v(max(1, round(0.998 * numel(v))))];
if r(2) <= r(1), r = r(1) + [-0.5 0.5]; end
end

% =====================================================================
%  TAB 1 - ANALYSIS AND ROI
% =====================================================================
function onRun(fig)
doAnalyze(fig);
h = getappdata(fig, 'h');
msg = get(h.status, 'String');
refreshAll(fig);
set(h.status, 'String', msg);
end

function doAnalyze(fig)
h = getappdata(fig, 'h');
S = getappdata(fig, 'S');
if isempty(S.Q)
    error('Load data first.');
end
status(fig, 'Running analysis ...');
diffs = {'none', 'first', 'previous'};
R = irt.analyze(S.Q, 'Mask', S.mask, 'Window', round(num(h.eWin)), ...
    'BinWidth', num(h.eBin), 'Differential', diffs{get(h.pDiff, 'Value')}, 'Plot', false);
S.R = R;
S.localKey = '';
setappdata(fig, 'S', S);
if R.NumFrames > 1
    status(fig, sprintf('Analysis done: %d frames. Temporal std/entropy maps and time series ready.', R.NumFrames));
else
    status(fig, 'Analysis done: local std / entropy maps ready.');
end
end

function onRoiRect(fig)
h = getappdata(fig, 'h');
S = getappdata(fig, 'S');
if isempty(S.Q), error('Load data first.'); end
status(fig, 'Click two opposite corners of the rectangle on the image.');
axes(h.ax);
[x, y] = ginput(2);
x = round(x); y = round(y);
setRoi(fig, [min(x) max(x) max(x) min(x); min(y) min(y) max(y) max(y)].');
end

function onRoiPoly(fig)
h = getappdata(fig, 'h');
S = getappdata(fig, 'S');
if isempty(S.Q), error('Load data first.'); end
status(fig, 'Click the polygon corners on the image, then press Enter.');
axes(h.ax);
[x, y] = ginput();
if numel(x) < 3, error('A polygon needs at least 3 points.'); end
setRoi(fig, [x(:), y(:)]);
end

function setRoi(fig, xy)
S = getappdata(fig, 'S');
[H, W, ~] = size(S.Q.Temp);
S.mask = irt.makeMask([H W], 'poly', xy);
if nnz(S.mask) < 4
    error('The ROI is too small.');
end
S.roiXY = xy;
S.R = [];
S.localKey = '';
setappdata(fig, 'S', S);
updateRoiInfo(fig);
refreshAll(fig);
status(fig, sprintf('ROI set (%d pixels). Press RUN ANALYSIS to update the results.', nnz(S.mask)));
end

function onRoiClear(fig)
S = getappdata(fig, 'S');
S.mask = [];
S.roiXY = [];
S.R = [];
S.localKey = '';
setappdata(fig, 'S', S);
updateRoiInfo(fig);
refreshAll(fig);
status(fig, 'ROI cleared: whole image used.');
end

function updateRoiInfo(fig)
h = getappdata(fig, 'h');
S = getappdata(fig, 'S');
if isempty(S.mask)
    set(h.roiInfo, 'String', 'ROI: whole image');
else
    set(h.roiInfo, 'String', sprintf('ROI: %d pixels', nnz(S.mask)));
end
end

% =====================================================================
%  TAB 1 - DISPLAY
% =====================================================================
function onShow(fig)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
k = get(h.pShow, 'Value');
if k >= 5 && ~isempty(S.Q) && isempty(S.R) && size(S.Q.Temp, 3) > 1
    doAnalyze(fig);
end
refreshImage(fig);
end

function onSlider(fig)
h = getappdata(fig, 'h');
setFrame(fig, round(get(h.slider, 'Value')));
end

function onPrev(fig)
S = getappdata(fig, 'S');
setFrame(fig, S.frame - 1);
end

function onNext(fig)
S = getappdata(fig, 'S');
setFrame(fig, S.frame + 1);
end

function setFrame(fig, k)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
if isempty(S.Q), return; end
N = size(S.Q.Temp, 3);
k = min(max(1, round(k)), N);
S.frame = k;
setappdata(fig, 'S', S);
if N > 1, set(h.slider, 'Value', k); end
refreshImage(fig);
updateMarkers(fig);
updateInfo(fig);
end

function onSeries(fig)
drawSeries(fig);
end

function onImageClick(fig)
h = getappdata(fig, 'h');
S = getappdata(fig, 'S');
cp = get(h.ax, 'CurrentPoint');
c = round(cp(1, 1));
r = round(cp(1, 2));
[H, W, ~] = size(S.Q.Temp);
if r < 1 || c < 1 || r > H || c > W, return; end
S.pixel = [r c];
setappdata(fig, 'S', S);
refreshImage(fig);
drawPixel(fig);
updateInfo(fig);
end

function onSeriesClick(fig)
h = getappdata(fig, 'h');
S = getappdata(fig, 'S');
if isempty(S.Q) || size(S.Q.Temp, 3) < 2, return; end
cp = get(h.axTS, 'CurrentPoint');
[~, k] = min(abs(timeAxis(S.Q) - cp(1, 1)));
setFrame(fig, k);
end

function refreshAll(fig)
refreshImage(fig);
drawSeries(fig);
drawPixel(fig);
updateInfo(fig);
end

function drawEmpty(fig)
h = getappdata(fig, 'h');
for a = [h.ax, h.axCb, h.axPix, h.axTS]
    cla(a);
    set(a, 'XTick', [], 'YTick', [], 'Box', 'on');
end
text(0.5, 0.5, 'Load data to begin', 'Parent', h.ax, 'HorizontalAlignment', 'center', ...
    'Units', 'normalized', 'FontSize', 14, 'Color', [0.5 0.5 0.5]);
end

function u = tempUnit(Q)
if isfield(Q, 'Units') && strcmpi(Q.Units, 'K')
    u = 'K';
elseif isfield(Q, 'Units') && strcmpi(Q.Units, 'level')
    u = 'level';
else
    u = [uchar('deg'), 'C'];
end
end

function [M, ttl, unit, isTemp] = currentMap(fig)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
d = uchar('deg');
T = S.Q.Temp;
k = S.frame;
N = size(T, 3);
unit = tempUnit(S.Q);
isTemp = false;
w = round(num(h.eWin));
bw = num(h.eBin);
switch get(h.pShow, 'Value')
    case 1
        M = double(T(:, :, k));
        if strcmp(unit, 'level')
            ttl = sprintf('Pixel level (no temperature scale), frame %d', k);
        else
            ttl = sprintf('Temperature, frame %d', k);
        end
        isTemp = true;
    case 2
        M = double(T(:, :, k)) - double(T(:, :, 1));
        ttl = sprintf('%sT = T(frame %d) - T(frame 1)', uchar('delta'), k);
    case {3, 4}
        key = sprintf('%d_%d_%g_%d', k, w, bw, nnz(S.mask));
        if ~strcmp(S.localKey, key)
            status(fig, 'Computing local maps for this frame ...');
            S.localStd = irt.stdMap(T(:, :, k), 'Mode', 'spatial', 'Window', w, 'Mask', S.mask);
            S.localEnt = irt.entropyMap(T(:, :, k), 'Mode', 'spatial', 'Window', w, ...
                'BinWidth', bw, 'Mask', S.mask);
            S.localKey = key;
            setappdata(fig, 'S', S);
            status(fig, 'Local maps ready.');
        end
        if get(h.pShow, 'Value') == 3
            M = S.localStd;
            ttl = sprintf('Local std (%dx%d px), frame %d', w, w, k);
        else
            M = S.localEnt;
            unit = 'bits';
            ttl = sprintf('Local thermal entropy (%dx%d px, bin %g %sC), frame %d', w, w, bw, d, k);
        end
    otherwise
        if N < 2
            error('Temporal maps need an image sequence (more than one frame).');
        end
        if isempty(S.R)
            doAnalyze(fig);
            S = getappdata(fig, 'S');
        end
        switch get(h.pShow, 'Value')
            case 5
                M = S.R.StdMap;
                ttl = sprintf('Temporal std of each pixel (%d frames)', N);
            case 6
                M = S.R.EntropyMap;
                unit = 'bits';
                ttl = sprintf('Temporal entropy of each pixel (%d frames)', N);
            otherwise
                M = S.R.MeanMap;
                ttl = 'Mean temperature over the test';
                isTemp = true;
        end
end
if ~isempty(S.mask) && get(h.pShow, 'Value') <= 2
    M(~S.mask) = NaN;
end
end

function refreshImage(fig)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
if isempty(S.Q)
    drawEmpty(fig);
    return
end
[M, ttl, unit, isTemp] = currentMap(fig);
names = get(h.pCmap, 'String');
cm = cmapByName(names{get(h.pCmap, 'Value')});
v = M(isfinite(M));
if isTemp && get(h.cFixed, 'Value') == 1 && get(h.pShow, 'Value') == 1
    lim = S.climT;
elseif isempty(v)
    lim = [0 1];
else
    lim = [min(v), max(v)];
end
if lim(2) <= lim(1), lim = lim(1) + [-0.5 0.5]; end
cla(h.ax);
im = imagesc(M, 'Parent', h.ax);
set(im, 'AlphaData', double(isfinite(M)));
set(h.ax, 'Color', [0.75 0.75 0.75], 'CLim', lim);
axis(h.ax, 'image');
colormap(h.ax, cm);
title(h.ax, ttl, 'FontWeight', 'normal');
hold(h.ax, 'on');
if ~isempty(S.roiXY)
    xy = S.roiXY;
    plot(h.ax, xy([1:end, 1], 1), xy([1:end, 1], 2), 'c-', 'LineWidth', 1.5, 'HitTest', 'off');
end
if ~isempty(S.pixel)
    plot(h.ax, S.pixel(2), S.pixel(1), 'c+', 'MarkerSize', 14, 'LineWidth', 2, 'HitTest', 'off');
end
hold(h.ax, 'off');
set(im, 'ButtonDownFcn', @(s, e) runSafe(fig, @onImageClick));
drawColorbar(h.axCb, lim, cm, unit);
N = size(S.Q.Temp, 3);
[~, ~, isSec] = timeAxis(S.Q);
if N > 1 && isSec
    set(h.frameInfo, 'String', sprintf('Frame %d / %d   t = %.2f s', S.frame, N, S.Q.t(S.frame)));
elseif N > 1
    set(h.frameInfo, 'String', sprintf('Frame %d / %d', S.frame, N));
else
    set(h.frameInfo, 'String', 'Single image');
end
end

function drawColorbar(ax, lim, cm, unit)
cla(ax);
imagesc([0 1], lim, linspace(lim(1), lim(2), 256).', 'Parent', ax);
set(ax, 'YDir', 'normal', 'XTick', [], 'YAxisLocation', 'right', 'CLim', lim, 'Box', 'on');
colormap(ax, cm);
ylabel(ax, unit);
end

function c = cmapByName(n)
switch n
    case 'jet',  c = jet(256);
    case 'gray', c = gray(256);
    case 'bone', c = bone(256);
    case 'parula'
        if exist('parula') > 0 %#ok<EXIST>
            c = parula(256);
        else
            c = viridis(256);
        end
    otherwise, c = hot(256);
end
end

function [x, xl, isSec] = timeAxis(Q)
N = size(Q.Temp, 3);
isSec = isfield(Q, 'TimeSource') && any(strcmp(Q.TimeSource, {'timestamp', 'framerate'}));
if isSec
    x = Q.t(:);
    xl = 'Time (s)';
else
    x = (1:N).';
    xl = 'Frame';
end
end

function drawSeries(fig)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
ax = h.axTS;
cla(ax);
try
    legend(ax, 'off');          % (errors in Octave when there is no legend)
catch
end
if isempty(S.Q), return; end
d = uchar('deg');
N = size(S.Q.Temp, 3);
if N == 1
    % single image: histogram of the temperatures used for the entropy
    x = double(S.Q.Temp);
    if ~isempty(S.mask), x = x(S.mask); end
    x = x(isfinite(x));
    bw = num(h.eBin);
    q = floor(x / bw + 1e-9);
    c = accumarray(q - min(q) + 1, 1);
    e = (min(q):max(q)) * bw;
    bar(ax, e + bw / 2, c / numel(x), 1, 'EdgeColor', 'none');
    if strcmp(tempUnit(S.Q), 'level')
        xlabel(ax, 'Pixel level');
    else
        xlabel(ax, ['Temperature (', tempUnit(S.Q), ')']);
    end
    ylabel(ax, 'Fraction of pixels');
    title(ax, sprintf('Temperature histogram (bin %g %sC) - basis of the thermal entropy', bw, d), ...
        'FontWeight', 'normal');
    set(ax, 'ButtonDownFcn', '');
    return
end
[t, xl] = timeAxis(S.Q);
if isempty(S.R)
    text(0.5, 0.5, 'Press RUN ANALYSIS for frame statistics over time', 'Parent', ax, ...
        'Units', 'normalized', 'HorizontalAlignment', 'center', 'Color', [0.5 0.5 0.5]);
    set(ax, 'XTick', [], 'YTick', []);
    xlabel(ax, ''); ylabel(ax, ''); title(ax, '');
    return
end
st = S.R.Stats;
hasD = isfield(S.R, 'DiffStats');
k = get(h.pSeries, 'Value');
if k >= 4 && ~hasD
    text(0.5, 0.5, 'Choose a Differential option and RUN ANALYSIS', 'Parent', ax, ...
        'Units', 'normalized', 'HorizontalAlignment', 'center', 'Color', [0.5 0.5 0.5]);
    set(ax, 'XTick', [], 'YTick', []);
    xlabel(ax, ''); ylabel(ax, ''); title(ax, '');
    return
end
switch k
    case 1
        hl = plot(ax, t, st.Max, 'r-', t, st.Mean, 'k-', t, st.Min, 'b-');
        ylabel(ax, tempUnit(S.Q));
        lg = {'Max', 'Mean', 'Min'};
    case 2
        hl = plot(ax, t, st.Std, 'k-');
        ylabel(ax, tempUnit(S.Q));
        lg = {'Spatial std'};
    case 3
        hl = plot(ax, t, st.Entropy, 'k-');
        ylabel(ax, 'bits');
        lg = {'Thermal entropy'};
    case 4
        hl = plot(ax, t, S.R.DiffStats.Std, 'm-');
        ylabel(ax, tempUnit(S.Q));
        lg = {['Std of ', uchar('delta'), 'T']};
    case 5
        hl = plot(ax, t, S.R.DiffStats.Entropy, 'm-');
        ylabel(ax, 'bits');
        lg = {['Entropy of ', uchar('delta'), 'T']};
    otherwise
        ds = S.R.DiffStats;
        hl = plot(ax, t, ds.Max, 'r-', t, ds.Mean, 'k-', t, ds.Min, 'b-');
        ylabel(ax, [uchar('delta'), 'T (', tempUnit(S.Q), ')']);
        lg = {'Max', 'Mean', 'Min'};
end
set(hl, 'HitTest', 'off');
grid(ax, 'on');
xlabel(ax, xl);
if numel(t) > 1 && t(end) > t(1), xlim(ax, [t(1), t(end)]); end
hold(ax, 'on');
yl = get(ax, 'YLim');
h.tsMarker = plot(ax, [1 1] * t(S.frame), yl, 'g-', 'LineWidth', 1.5, 'HitTest', 'off');
hold(ax, 'off');
set(ax, 'YLim', yl);
legend(hl, lg, 'Location', 'northwest');   % explicit handles: marker not in legend
setappdata(fig, 'h', h);
set(ax, 'ButtonDownFcn', @(s, e) runSafe(fig, @onSeriesClick));
end

function drawPixel(fig)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
ax = h.axPix;
cla(ax);
if isempty(S.Q) || isempty(S.pixel)
    text(0.5, 0.5, 'Click a pixel', 'Parent', ax, 'Units', 'normalized', ...
        'HorizontalAlignment', 'center', 'Color', [0.5 0.5 0.5]);
    set(ax, 'XTick', [], 'YTick', []);
    return
end
r = S.pixel(1);
c = S.pixel(2);
N = size(S.Q.Temp, 3);
if N == 1
    text(0.5, 0.5, 'Pixel history needs a sequence', 'Parent', ax, 'Units', 'normalized', ...
        'HorizontalAlignment', 'center', 'Color', [0.5 0.5 0.5]);
    set(ax, 'XTick', [], 'YTick', []);
    return
end
y = squeeze(double(S.Q.Temp(r, c, :)));
t = timeAxis(S.Q);
plot(ax, t, y, 'k-');
hold(ax, 'on');
h.pixMarker = plot(ax, t(S.frame), y(S.frame), 'go', 'MarkerFaceColor', 'g');
hold(ax, 'off');
setappdata(fig, 'h', h);
grid(ax, 'on');
title(ax, sprintf('Pixel (%d, %d) over time', r, c), 'FontWeight', 'normal');
ylabel(ax, tempUnit(S.Q));
end

function updateMarkers(fig)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
if isempty(S.Q) || size(S.Q.Temp, 3) < 2, return; end
t = timeAxis(S.Q);
tk = t(S.frame);
if isfield(h, 'tsMarker') && ishandle(h.tsMarker)
    set(h.tsMarker, 'XData', [tk tk]);
end
if isfield(h, 'pixMarker') && ishandle(h.pixMarker) && ~isempty(S.pixel)
    set(h.pixMarker, 'XData', tk, 'YData', double(S.Q.Temp(S.pixel(1), S.pixel(2), S.frame)));
end
end

function updateInfo(fig)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
if isempty(S.Q)
    set(h.info, 'String', {});
    return
end
Q = S.Q;
tu = tempUnit(Q);
[H, W, N] = size(Q.Temp);
L = {};
L{end + 1} = 'DATA';
L{end + 1} = sprintf(' %s', shortName(S.src));
L{end + 1} = sprintf(' %d x %d px, %d frame(s)', H, W, N);
[~, ~, isSec] = timeAxis(Q);
if N > 1 && isSec
    L{end + 1} = sprintf(' duration %.2f s (%s)', Q.t(end) - Q.t(1), Q.TimeSource);
elseif N > 1
    L{end + 1} = ' no time stamps: enter a frame rate';
end
if isfield(Q, 'Meta') && isfield(Q.Meta, 'CameraModel') && ~isempty(Q.Meta.CameraModel)
    L{end + 1} = sprintf(' camera %s', Q.Meta.CameraModel);
end
if isfield(Q, 'Time') && ~isempty(Q.Time) && isfinite(Q.Time(1))
    L{end + 1} = sprintf(' recorded %s', datestr(Q.Time(1), 'yyyy-mm-dd HH:MM:SS'));
end
fs = irt.frameStats(Q.Temp(:, :, S.frame), 'Mask', S.mask, 'BinWidth', num(h.eBin));
L{end + 1} = '';
L{end + 1} = sprintf('FRAME %d  (%s)', S.frame, ternary(isempty(S.mask), 'whole image', 'ROI'));
L{end + 1} = sprintf(' mean   %8.3f %s', fs.Mean, tu);
L{end + 1} = sprintf(' max    %8.3f %s', fs.Max, tu);
L{end + 1} = sprintf(' min    %8.3f %s', fs.Min, tu);
L{end + 1} = sprintf(' std    %8.3f %s', fs.Std, tu);
L{end + 1} = sprintf(' entropy %7.3f bits', fs.Entropy);
if ~isempty(S.pixel)
    r = S.pixel(1);
    c = S.pixel(2);
    L{end + 1} = '';
    L{end + 1} = sprintf('PIXEL (row %d, col %d)', r, c);
    L{end + 1} = sprintf(' T      %8.3f %s', Q.Temp(r, c, S.frame), tu);
    if N > 1
        L{end + 1} = sprintf(' %sT     %8.3f %s', uchar('delta'), Q.Temp(r, c, S.frame) - Q.Temp(r, c, 1), tu);
    end
    if strncmp(S.localKey, sprintf('%d_', S.frame), numel(sprintf('%d_', S.frame))) && ~isempty(S.localStd)
        L{end + 1} = sprintf(' local std     %7.3f %s', S.localStd(r, c), tu);
        L{end + 1} = sprintf(' local entropy %7.3f bits', S.localEnt(r, c));
    end
    if ~isempty(S.R) && N > 1
        L{end + 1} = sprintf(' temporal std     %6.3f %s', S.R.StdMap(r, c), tu);
        L{end + 1} = sprintf(' temporal entropy %6.3f bits', S.R.EntropyMap(r, c));
    end
end
set(h.info, 'String', L, 'Value', []);
end

function s = ternary(c, a, b)
if c, s = a; else, s = b; end
end

% =====================================================================
%  TAB 1 - EXPORT
% =====================================================================
function onExport(fig)
S = getappdata(fig, 'S');
if isempty(S.Q), error('Load data first.'); end
d = uigetdir(pwd, 'Folder for the results');
if isequal(d, 0), return; end
doExport(fig, d);
end

function doExport(fig, d)
S = getappdata(fig, 'S');
if isempty(S.R)
    doAnalyze(fig);
    S = getappdata(fig, 'S');
end
irt.exportResults(S.R, d);
status(fig, ['Results written to ', d]);
end

function onSaveCSV(fig)
S = getappdata(fig, 'S');
if isempty(S.Q), error('Load data first.'); end
[f, p] = uiputfile('*.csv', 'Save the displayed map as CSV', 'map.csv');
if isequal(f, 0), return; end
M = currentMap(fig);
irt.internal.writeMatrixCSV(fullfile(p, f), M, '%.4f');
status(fig, ['Map saved: ', fullfile(p, f)]);
end

function onSavePNG(fig)
S = getappdata(fig, 'S');
if isempty(S.Q), error('Load data first.'); end
[f, p] = uiputfile('*.png', 'Save the current view as PNG', 'view.png');
if isequal(f, 0), return; end
savePNG(fig, fullfile(p, f));
end

function savePNG(fig, file)
h = getappdata(fig, 'h');
tmp = figure('Visible', 'off', 'Color', 'w', 'Position', [100 100 1000 760]);
a1 = copyobj(h.ax, tmp);
a2 = copyobj(h.axCb, tmp);
a3 = copyobj(h.axTS, tmp);
set(a1, 'Units', 'normalized', 'Position', [0.07 0.36 0.80 0.58]);
set(a2, 'Units', 'normalized', 'Position', [0.89 0.36 0.025 0.58]);
set(a3, 'Units', 'normalized', 'Position', [0.07 0.07 0.88 0.20]);
print(tmp, file, '-dpng', '-r150');
close(tmp);
status(fig, ['Figure saved: ', file]);
end

function onSaveSeries(fig)
S = getappdata(fig, 'S');
if isempty(S.Q), error('Load data first.'); end
if isempty(S.R)
    doAnalyze(fig);
end
[f, p] = uiputfile('*.csv', 'Save the time series as CSV', 'timeseries.csv');
if isequal(f, 0), return; end
d = tempname();
S = getappdata(fig, 'S');
irt.exportResults(S.R, d, 'Mat', false);
copyfile(fullfile(d, 'timeseries.csv'), fullfile(p, f));
delete(fullfile(d, '*.csv'));
rmdir(d);
status(fig, ['Time series saved: ', fullfile(p, f)]);
end

% =====================================================================
%  TAB 2 - SPECIMENS AND AUTO-LABELLING
% =====================================================================
function onAddFolder(fig)
d = uigetdir(pwd, 'Folder with one test (FLIR radiometric JPEGs)');
if isequal(d, 0), return; end
addSample(fig, d, shortName(d), []);
end

function onAddFile(fig)
[f, p] = uigetfile({'*.seq;*.avi;*.csv;*.mat', 'FLIR .seq, AVI, CSV or MAT'}, 'One test');
if isequal(f, 0), return; end
[~, n] = fileparts(f);
addSample(fig, fullfile(p, f), n, []);
end

function onAddLoaded(fig)
S = getappdata(fig, 'S');
if isempty(S.Q), error('Load a test in tab 1 first.'); end
addSample(fig, S.Q, shortName(S.src), S.mask);
end

function addSample(fig, src, name, mask)
S = getappdata(fig, 'S');
S.samples(end + 1) = struct('src', {src}, 'name', {name}, 'mask', {mask});
S.D = [];
setappdata(fig, 'S', S);
refreshSamples(fig);
status(fig, sprintf('%d specimen(s) in the list. Add at least 2 for the sample-ID label.', numel(S.samples)));
end

function onRemove(fig)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
k = get(h.lbSamples, 'Value');
if isempty(S.samples) || isempty(k), return; end
S.samples(k) = [];
S.D = [];
setappdata(fig, 'S', S);
refreshSamples(fig);
end

function onRename(fig)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
k = get(h.lbSamples, 'Value');
nm = strtrim(get(h.eName, 'String'));
if isempty(S.samples) || isempty(k) || isempty(nm), return; end
S.samples(k(1)).name = nm;
setappdata(fig, 'S', S);
refreshSamples(fig);
end

function refreshSamples(fig)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
items = cell(1, numel(S.samples));
for k = 1:numel(S.samples)
    sr = S.samples(k).src;
    if isstruct(sr)
        where = sprintf('loaded data, %d frames', size(sr.Temp, 3));
    else
        where = sr;
    end
    items{k} = sprintf('%d  %s   [%s]', k, S.samples(k).name, where);
end
v = get(h.lbSamples, 'Value');
v = v(v <= numel(items));
if isempty(v) && ~isempty(items), v = numel(items); end
set(h.lbSamples, 'String', items, 'Value', v);
end

function onAutoLabel(fig)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
if isempty(S.samples), error('Add at least one test.'); end
status(fig, sprintf('Auto-labelling %d test(s) ... (reading data, computing LBP / entropy / std)', numel(S.samples)));
srcs = {S.samples.src};
masks = {S.samples.mask};
metrics = get(h.pMetric, 'String');
args = [readOverrides(h), aviArgsUI(fig)];
D = irt.ssl.autoLabel(srcs, 'SampleNames', {S.samples.name}, 'Masks', masks, ...
    'PatchSize', round(num(h.ePatch)), 'MaxFrames', round(num(h.eMaxF)), ...
    'MaxPatchesPerFrame', round(num(h.eMaxP)), 'BinWidth', num(h.eBin2), ...
    'LBPMetric', metrics{get(h.pMetric, 'Value')}, 'LBPThreshold', num(h.eLBPthr), ...
    'Verbose', false, args{:});
S.D = D;
setappdata(fig, 'S', S);
nPer = accumarray(D.SampleID, 1).';
set(h.dInfo, 'String', sprintf('%d patches from %d test(s) [%s]', size(D.Y, 1), D.NumSamples, ...
    sprintf('%d ', nPer)));
summaryDataset(fig);
status(fig, 'Dataset ready. Next: TRAIN.');
end

function summaryDataset(fig)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
D = S.D;
L = {'AUTOMATIC LABELS (no manual annotation)', ...
    sprintf('  %-18s %10s %10s %10s', 'label', 'min', 'median', 'max')};
for j = 1:3
    y = D.Y(:, j);
    L{end + 1} = sprintf('  %-18s %10.4g %10.4g %10.4g  %s', D.LabelNames{j}, min(y), median(y), max(y), D.LabelUnits{j}); %#ok<AGROW>
end
L{end + 1} = sprintf('  %-18s %s', 'SampleID', strjoin(D.SampleNames(:).', ', '));
set(h.sslSummary, 'String', L, 'Value', []);
end

% =====================================================================
%  TAB 2 - TRAINING
% =====================================================================
function onTrain(fig)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
if isempty(S.D), error('Press AUTO-LABEL first.'); end
hidden = sscanf(get(h.eHidden, 'String'), '%f').';
if isempty(hidden) || any(hidden < 1)
    error('Hidden layers: give sizes such as  256 64');
end
setappdata(fig, 'stop', false);
set(h.pView, 'Value', 1);
setSSLSlider(fig, 'off');
status(fig, 'Training ... (Stop keeps the best model so far)');
model = irt.ssl.train(S.D, 'Hidden', round(hidden), 'Epochs', round(num(h.eEpochs)), ...
    'MaskRatio', num(h.eMask), 'LearnRate', num(h.eLR), 'Verbose', false, ...
    'ProgressFcn', @(hist) trainProgress(fig, hist));
S = getappdata(fig, 'S');
S.model = model;
S.liveHist = [];
setappdata(fig, 'S', S);
modelInfo(fig);
set(h.pView, 'Value', 2);
drawSSL(fig);
if isfield(model.Validation, 'R2')
    status(fig, sprintf('Training done. Held-out R2 = %s, sample-ID accuracy = %.1f%%.', ...
        sprintf('%.3f ', model.Validation.R2), 100 * model.Validation.Accuracy));
else
    status(fig, 'Training done.');
end
end

function stop = trainProgress(fig, hist)
stop = false;
if ~ishandle(fig)
    stop = true;
    return
end
S = getappdata(fig, 'S');
S.liveHist = hist;
setappdata(fig, 'S', S);
h = getappdata(fig, 'h');
if get(h.pView, 'Value') == 1
    drawSSL(fig);
end
e = hist.Epoch(end);
status(fig, sprintf('Training epoch %d: val loss %.4f, R2 [%s], ID accuracy %.3f   (Stop keeps the best model)', ...
    e, hist.ValLoss(end), sprintf('%.2f ', hist.ValR2(end, :)), hist.ValAccuracy(end)));
drawnow;
stop = getappdata(fig, 'stop');
end

function modelInfo(fig)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
m = S.model;
if isempty(m)
    set(h.mInfo, 'String', 'No model yet');
    return
end
set(h.mInfo, 'String', sprintf('Model: %d specimens, patch %d px, %d epochs', ...
    m.NumSamples, m.PatchSize, numel(m.History.Epoch)));
L = {'MODEL', sprintf('  specimens: %s', strjoin(m.SampleNames(:).', ', ')), ...
     sprintf('  hidden layers: %s, epochs run: %d', mat2str(m.Settings.Hidden), numel(m.History.Epoch))};
if isfield(m.Validation, 'R2')
    V = m.Validation;
    L{end + 1} = '  HELD-OUT CHECK (time blocks never used for training)';
    for j = 1:3
        L{end + 1} = sprintf('    %-18s R2 = %6.3f   RMSE = %.4g %s', m.LabelNames{j}, V.R2(j), V.RMSE(j), m.LabelUnits{j}); %#ok<AGROW>
    end
    L{end + 1} = sprintf('    %-18s accuracy = %.1f%%', 'SampleID', 100 * V.Accuracy);
end
set(h.sslSummary, 'String', L, 'Value', []);
end

function onSaveModel(fig)
S = getappdata(fig, 'S');
if isempty(S.model), error('Train or load a model first.'); end
[f, p] = uiputfile('*.mat', 'Save model', 'irt_ssl_model.mat');
if isequal(f, 0), return; end
model = S.model; %#ok<NASGU>
save(fullfile(p, f), 'model', '-v7');
status(fig, ['Model saved: ', fullfile(p, f)]);
end

function onLoadModel(fig)
[f, p] = uigetfile('*.mat', 'Load model');
if isequal(f, 0), return; end
doLoadModel(fig, fullfile(p, f));
end

function doLoadModel(fig, file)
z = load(file);
if ~isfield(z, 'model') || ~isfield(z.model, 'Net')
    error('This file does not contain an irt.ssl model.');
end
S = getappdata(fig, 'S');
S.model = z.model;
setappdata(fig, 'S', S);
modelInfo(fig);
h = getappdata(fig, 'h');
set(h.pView, 'Value', 1);
drawSSL(fig);
status(fig, ['Model loaded: ', file]);
end

% =====================================================================
%  TAB 2 - LABELLING A TEST
% =====================================================================
function onLabelFolder(fig)
d = uigetdir(pwd, 'Test to label (folder of FLIR JPEGs)');
if isequal(d, 0), return; end
doLabel(fig, d, [], shortName(d));
end

function onLabelFile(fig)
[f, p] = uigetfile({'*.seq;*.avi;*.csv;*.mat', 'FLIR .seq, AVI, CSV or MAT'}, 'Test to label');
if isequal(f, 0), return; end
doLabel(fig, fullfile(p, f), [], f);
end

function onLabelLoaded(fig)
S = getappdata(fig, 'S');
if isempty(S.Q), error('Load a test in tab 1 first.'); end
doLabel(fig, S.Q, S.mask, shortName(S.src));
end

function doLabel(fig, src, mask, name)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
if isempty(S.model), error('Train or load a model first.'); end
status(fig, sprintf('The model is labelling %s ...', name));
args = {};
if ~isstruct(src), args = [readOverrides(h), aviArgsUI(fig)]; end
L = irt.ssl.labelSequence(S.model, src, 'Mask', mask, 'Verbose', false, args{:});
L.Name = name;
S.L = L;
S.sslFrame = numel(L.Frames);
setappdata(fig, 'S', S);
set(h.lInfo, 'String', {sprintf('%s: %d frames', name, numel(L.Frames)), ...
    sprintf('Nearest specimen: %s (%.2f)', L.SequenceSampleName, mean(L.Confidence))});
set(h.pView, 'Value', 3);
drawSSL(fig);
labelSummary(fig);
status(fig, sprintf('Labelled %s. Most similar specimen: %s.', name, L.SequenceSampleName));
end

function labelSummary(fig)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
L = S.L;
c = @(a, b) corrOf(a, b);
T = {sprintf('LABELLED TEST: %s  (%d frames)', L.Name, numel(L.Frames)), ...
    sprintf('  sample ID: %s, mean confidence %.2f  (low confidence = unfamiliar specimen)', ...
        L.SequenceSampleName, mean(L.Confidence)), ...
    sprintf('  agreement model vs computed over time (correlation): entropy %.2f, LBP error %.2f, std %.2f', ...
        c(L.PredEntropy, L.TrueEntropy), c(L.PredLBPError, L.TrueLBPError), c(L.PredStd, L.TrueStd)), ...
    sprintf('  embedding drift at end: %.1f x baseline scatter (candidate precursor index - verify with stress data)', ...
        L.EmbeddingDriftZ(end))};
set(h.sslSummary, 'String', T, 'Value', []);
end

function r = corrOf(a, b)
ok = isfinite(a) & isfinite(b);
if nnz(ok) < 3
    r = NaN;
    return
end
cc = corrcoef(a(ok), b(ok));
r = cc(1, 2);
end

function onExportLabels(fig)
S = getappdata(fig, 'S');
if isempty(S.L), error('Label a test first.'); end
[f, p] = uiputfile('*.csv', 'Save model labels', 'model_labels.csv');
if isequal(f, 0), return; end
writeLabels(S.L, fullfile(p, f));
status(fig, ['Labels saved: ', fullfile(p, f)]);
end

function writeLabels(L, file)
fid = fopen(file, 'w');
if fid < 0, error('Cannot write %s', file); end
fprintf(fid, ['frame,time_s,pred_entropy,pred_lbp_error,pred_std,true_entropy,true_lbp_error,', ...
    'true_std,sample_id,sample_name,confidence,embedding_drift,embedding_drift_z\n']);
for k = 1:numel(L.Frames)
    fprintf(fid, '%d,%.4f,%.6g,%.6g,%.6g,%.6g,%.6g,%.6g,%d,%s,%.4f,%.6g,%.6g\n', L.Frames(k), L.t(k), ...
        L.PredEntropy(k), L.PredLBPError(k), L.PredStd(k), L.TrueEntropy(k), L.TrueLBPError(k), ...
        L.TrueStd(k), L.SampleID(k), L.SampleName{k}, L.Confidence(k), L.EmbeddingDrift(k), ...
        L.EmbeddingDriftZ(k));
end
fclose(fid);
end

% =====================================================================
%  TAB 2 - PLOTS
% =====================================================================
function onView(fig)
drawSSL(fig);
end

function onSSLSlider(fig)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
S.sslFrame = round(get(h.sslSlider, 'Value'));
setappdata(fig, 'S', S);
drawSSL(fig);
end

function setSSLSlider(fig, vis)
h = getappdata(fig, 'h');
set([h.sslSlider, h.sslFrameInfo], 'Visible', vis);
end

function ax = newAxes(P, pos)
ax = axes('Parent', P, 'Units', 'normalized', 'Position', pos);
end

function drawSSL(fig)
S = getappdata(fig, 'S');
h = getappdata(fig, 'h');
P = h.sslPlot;
delete(get(P, 'Children'));
view = get(h.pView, 'Value');
setSSLSlider(fig, 'off');
msg = '';
switch view
    case 1
        hist = S.liveHist;
        if isempty(hist) && ~isempty(S.model), hist = S.model.History; end
        if isempty(hist)
            msg = 'Train a model (or load one) to see the learning curves.';
        else
            drawLearning(P, hist);
        end
    case 2
        if isempty(S.model) || ~isfield(S.model.Validation, 'Pred')
            msg = 'Train a model to see the held-out check.';
        else
            drawHeldout(P, S.model);
        end
    case 3
        if isempty(S.L)
            msg = 'Let the model label a test (step 4) to see its labels over time.';
        else
            drawLabelSeries(P, S.L);
        end
    otherwise
        if isempty(S.L)
            msg = 'Let the model label a test (step 4) to see its label maps.';
        else
            n = numel(S.L.Frames);
            k = min(max(1, S.sslFrame), n);
            if n > 1
                set(h.sslSlider, 'Min', 1, 'Max', n, 'Value', k, ...
                    'SliderStep', [1 / (n - 1), min(1, 10 / (n - 1))]);
                setSSLSlider(fig, 'on');
            end
            set(h.sslFrameInfo, 'String', sprintf('Frame %d, t = %.2f s', S.L.Frames(k), S.L.t(k)));
            drawLabelMaps(P, S.L, k);
        end
end
if ~isempty(msg)
    ax = newAxes(P, [0 0 1 1]);
    axis(ax, 'off');
    text(0.5, 0.5, msg, 'Parent', ax, 'HorizontalAlignment', 'center', 'FontSize', 12, ...
        'Color', [0.5 0.5 0.5]);
end
drawnow;
end

function drawLearning(P, hist)
names = {'Thermal entropy', 'Squared LBP error', 'Std'};
ax = newAxes(P, [0.06 0.14 0.26 0.76]);
plot(ax, hist.Epoch, hist.TrainLoss, 'k-o', hist.Epoch, hist.ValLoss, 'r-o', 'MarkerSize', 3);
legend(ax, 'Training', 'Held-out');
xlabel(ax, 'Epoch'); ylabel(ax, 'Loss'); title(ax, 'Multi-task loss', 'FontWeight', 'normal'); grid(ax, 'on');
ax = newAxes(P, [0.39 0.14 0.26 0.76]);
plot(ax, hist.Epoch, hist.ValR2, '-o', 'MarkerSize', 3);
legend(ax, names, 'Location', 'southeast');
xlabel(ax, 'Epoch'); ylabel(ax, 'R^2 held-out'); title(ax, 'Label regression', 'FontWeight', 'normal'); grid(ax, 'on');
ax = newAxes(P, [0.72 0.14 0.26 0.76]);
plot(ax, hist.Epoch, hist.ValAccuracy, 'b-o', 'MarkerSize', 3);
ylim(ax, [0 1]);
xlabel(ax, 'Epoch'); ylabel(ax, 'Accuracy'); title(ax, 'Sample ID (held-out)', 'FontWeight', 'normal'); grid(ax, 'on');
end

function drawHeldout(P, model)
V = model.Validation;
pv = V.Pred;
names = {'Thermal entropy', 'Squared LBP error', 'Std'};
for k = 1:3
    ax = newAxes(P, [0.05 + (k - 1) * 0.245, 0.16, 0.19, 0.72]);
    y = pv.True(:, k);
    yh = pv.Y(:, k);
    plot(ax, y, yh, '.', 'MarkerSize', 5);
    hold(ax, 'on');
    lim = [min([y; yh]), max([y; yh])];
    if lim(2) > lim(1), plot(ax, lim, lim, 'r-'); end
    hold(ax, 'off');
    grid(ax, 'on');
    xlabel(ax, sprintf('Computed (%s)', model.LabelUnits{k}));
    ylabel(ax, 'Model');
    title(ax, sprintf('%s  R^2 = %.3f', names{k}, V.R2(k)), 'FontWeight', 'normal');
end
ax = newAxes(P, [0.79 0.16 0.19 0.72]);
if model.NumSamples >= 2
    C = V.Confusion ./ max(sum(V.Confusion, 2), 1);
    imagesc(C, 'Parent', ax);
    set(ax, 'CLim', [0 1], 'XTick', 1:model.NumSamples, 'YTick', 1:model.NumSamples);
    colormap(ax, flipud(gray(256)));
    axis(ax, 'image');
    xlabel(ax, 'Predicted specimen'); ylabel(ax, 'True specimen');
    title(ax, sprintf('Sample ID: %.1f%% correct', 100 * V.Accuracy), 'FontWeight', 'normal');
else
    axis(ax, 'off');
    text(0.1, 0.5, 'One specimen: no ID label', 'Parent', ax);
end
end

function drawLabelSeries(P, L)
x = L.t;
ttl = {'Thermal entropy (patch mean)', 'Squared LBP error vs frame 1', 'Std (patch mean)'};
pr = {L.PredEntropy, L.PredLBPError, L.PredStd};
tr = {L.TrueEntropy, L.TrueLBPError, L.TrueStd};
hasTrue = any(isfinite(L.TrueEntropy));
ys = [0.71 0.40 0.09];
for k = 1:3
    ax = newAxes(P, [0.07, ys(k), 0.42, 0.21]);
    if hasTrue
        plot(ax, x, tr{k}, 'k-', x, pr{k}, 'r--');
        if k == 1, legend(ax, 'Computed', 'Model', 'Location', 'northwest'); end
    else
        plot(ax, x, pr{k}, 'r-');
    end
    ylabel(ax, L.LabelUnits{k});
    title(ax, ttl{k}, 'FontWeight', 'normal');
    grid(ax, 'on');
end
xlabel(ax, 'Time (s)');
ax = newAxes(P, [0.57 0.62 0.40 0.30]);
plot(ax, x, L.Confidence, 'b-');
ylim(ax, [0 1.05]);
grid(ax, 'on');
ylabel(ax, 'Confidence');
title(ax, sprintf('Sample ID: %s', L.SequenceSampleName), 'FontWeight', 'normal', 'Interpreter', 'none');
ax = newAxes(P, [0.57 0.09 0.40 0.39]);
if any(isfinite(L.EmbeddingDriftZ))
    plot(ax, x, L.EmbeddingDriftZ, 'm-');
    ylabel(ax, 'x baseline scatter');
else
    plot(ax, x, L.EmbeddingDrift, 'm-');
    ylabel(ax, 'distance');
end
grid(ax, 'on');
xlabel(ax, 'Time (s)');
title(ax, 'Embedding drift from the initial state', 'FontWeight', 'normal');
end

function drawLabelMaps(P, L, k)
mp = {L.PredMaps.Entropy(:, :, k), L.PredMaps.LBPError(:, :, k), L.PredMaps.Std(:, :, k)};
ttl = {'Model: thermal entropy (bits)', 'Model: squared LBP error', ['Model: std (', uchar('deg'), 'C)']};
for j = 1:3
    ax = newAxes(P, [0.03 + (j - 1) * 0.33, 0.10, 0.25, 0.80]);
    M = double(mp{j});
    imagesc(L.GridCols + (L.PatchSize - 1) / 2, L.GridRows + (L.PatchSize - 1) / 2, M, 'Parent', ax);
    v = M(isfinite(M));
    if ~isempty(v) && max(v) > min(v), set(ax, 'CLim', [min(v), max(v)]); end
    axis(ax, 'image');
    colormap(ax, cmapByName('parula'));
    title(ax, ttl{j}, 'FontWeight', 'normal');
    cbp = get(ax, 'Position');
    cba = newAxes(P, [cbp(1) + cbp(3) + 0.01, cbp(2), 0.012, cbp(4)]);
    lim = get(ax, 'CLim');
    drawColorbar(cba, lim, cmapByName('parula'), '');
end
end

% =====================================================================
%  SCRIPTING / TEST API
% =====================================================================
function api = makeApi(fig)
api = struct();
api.load = @(src) runSafe(fig, @(f) doLoad(f, src));
api.set = @(name, value) setControl(fig, name, value);
api.run = @() runSafe(fig, @onRun);
api.show = @(k) selectAndCall(fig, 'pShow', k, @onShow);
api.series = @(k) selectAndCall(fig, 'pSeries', k, @onSeries);
api.frame = @(k) runSafe(fig, @(f) setFrame(f, k));
api.pick = @(r, c) runSafe(fig, @(f) pickPixel(f, r, c));
api.roi = @(xy) runSafe(fig, @(f) setRoi(f, xy));
api.export = @(d) runSafe(fig, @(f) doExport(f, d));
api.savePNG = @(file) runSafe(fig, @(f) savePNG(f, file));
api.tab = @(k) switchTab(fig, k);
api.pickBar = @(xy) runSafe(fig, @(f) pickBarXY(f, xy));
api.extract = @(d) runSafe(fig, @(f) doExtract(f, d));
api.addSample = @(src, name) runSafe(fig, @(f) addSample(f, src, name, []));
api.addLoaded = @() runSafe(fig, @onAddLoaded);
api.autoLabel = @() runSafe(fig, @onAutoLabel);
api.train = @() runSafe(fig, @onTrain);
api.label = @(src) runSafe(fig, @(f) doLabel(f, src, [], shortName(src)));
api.labelLoaded = @() runSafe(fig, @onLabelLoaded);
api.view = @(k) selectAndCall(fig, 'pView', k, @onView);
api.loadModel = @(file) runSafe(fig, @(f) doLoadModel(f, file));
api.state = @() getappdata(fig, 'S');
api.handles = @() getappdata(fig, 'h');
end

function setControl(fig, name, value)
h = getappdata(fig, 'h');
c = h.(name);
if ischar(value)
    set(c, 'String', value);
else
    set(c, 'Value', value);
end
end

function selectAndCall(fig, name, k, fn)
h = getappdata(fig, 'h');
set(h.(name), 'Value', k);
runSafe(fig, fn);
end

function pickPixel(fig, r, c)
S = getappdata(fig, 'S');
S.pixel = [r c];
setappdata(fig, 'S', S);
refreshImage(fig);
drawPixel(fig);
updateInfo(fig);
end
