# FLIR Thermal Toolbox for MATLAB (`irt`)

This toolbox extracts **pixel-wise temperature**, **standard deviation** and **thermal (Shannon) entropy** from FLIR radiometric images and image sequences. A self-supervised learning module (`irt.ssl`, section 10) can then label thermal entropy, squared LBP error, standard deviation and sample ID by itself. It works in base MATLAB (R2016b or newer recommended) with no extra toolboxes, and also runs in GNU Octave 8 or later.

in a frame, one value per frame.

All computations ignore `NaN` values and use `n−1` normalisation (set `'Weight', 1` for `n`).
