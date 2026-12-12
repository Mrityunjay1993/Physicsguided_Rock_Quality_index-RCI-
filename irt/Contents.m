% FLIR Thermal Toolbox (namespace "irt")  Version 1.2.0  11-Dec-2026
%
% Pixel-wise temperature, standard deviation and thermal entropy from FLIR
% radiometric images and image sequences. Base MATLAB only (no toolboxes);
% also runs in GNU Octave 8+.
%
% Reading data
%   irt.readFLIR      - one FLIR radiometric JPEG (R-JPEG) or .fff -> temperature
%   irt.readSequence  - folder/list of R-JPEGs, .seq, .csv, .mat or array -> stack
%   irt.readSEQ       - FLIR .seq radiometric video -> temperature stack
%   irt.readCSV       - temperature matrices exported as CSV/TXT
%   irt.readAVI       - thermal AVI video (all frames) -> temperature stack
%   irt.aviExtract    - write every AVI frame to PNG (exact) + temperature CSV
%   irt.aviInfo       - AVI size, bit depth, codec, frame rate, frame count
%   irt.aviFrame      - one AVI frame as stored
%   irt.aviColourBar  - read the colour scale from the colour bar in a frame
%   irt.raw2temp      - raw counts -> temperature (Planck + atmosphere model)
%   irt.parseFFF      - low-level decoder of the FLIR FFF data block
%
% Metrics
%   irt.stdMap        - pixel-wise std: temporal, local spatial, or moving
%   irt.entropyMap    - pixel-wise thermal entropy: temporal or local spatial
%   irt.imageEntropy  - thermal entropy of each whole frame / ROI
%   irt.frameStats    - per-frame mean, max, min, median, std, range, entropy
%
% Pipeline and output
%   irt.analyze       - everything in one call (+ differential images)
%   irt.plotResults   - figures of maps and time series
%   irt.exportResults - CSV and MAT export
%
% Regions of interest
%   irt.makeMask      - rectangle / circle / polygon mask
%   irt.selectROI     - draw a polygon ROI with the mouse
%
% Self-supervised learning (see  help irt.ssl)
%   irt.ssl.autoLabel, irt.ssl.train, irt.ssl.labelSequence, ...
%
% User interface:  irtApp   (point-and-click access to everything above)
%
% Start with:  irtApp,  help irt.analyze,  or open examples/demo_irt.m / demo_ssl.m
