# FLIR Thermal Toolbox for MATLAB (`irt`)

This toolbox extracts **pixel-wise temperature**, **standard deviation** and **thermal (Shannon) entropy** from FLIR radiometric images and image sequences. A self-supervised learning module (`irt.ssl`, section 10) can then label thermal entropy, squared LBP error, standard deviation and sample ID by itself. It works in base MATLAB (R2016b or newer recommended) with no extra toolboxes, and also runs in GNU Octave 8 or later.

```matlab
R = irt.analyze('D:\granite_UCS_03', 'Emissivity', 0.93, 'Differential', 'first', ...
                'ExportDir', 'D:\granite_UCS_03\irt_results');
```

---

## 0. User interface (`irtApp`)

Type `irtApp` in MATLAB. Every function in the toolbox is reachable without writing code.

**Tab 1: Thermal analysis**
1. **Load data:** a FLIR image, a folder of images, or a `.seq` / `.avi` / `.csv` / `.mat` file.
2. **Radiometric settings:** emissivity, distance, reflected and air temperature, humidity, and frame rate. Leave a field blank to keep the camera's value. *Apply & reload* re-converts the raw data.
3. **Analysis settings:** neighbourhood window, entropy bin width, and differential image (none / first frame / previous frame). A rectangle or polygon **ROI** can be drawn on the image. Then press **RUN ANALYSIS**.
4. **Show:** temperature, ΔT vs first frame, local std, local entropy, temporal std map, temporal entropy map, or mean temperature. Colour map and fixed scale are selectable.
5. **Interact:** scrub frames with the slider, click a pixel to read its values and plot its temperature history, and click the time-series plot to jump to that frame.
6. **Export:** all results (CSV + MAT), the map shown (CSV), the view (PNG), or the time series (CSV).
7. **AVI video (section 5):** choose how pixel values become °C. Options are a preset (FLIR TLinear 0.01 K / 0.1 K, Optris), your own gain/offset, or Tmin/Tmax of the on-screen scale. For colour videos, click the cold and hot ends of the colour bar. Opening an AVI with nothing set walks you through these choices. **Extract all frames** writes one exact PNG and one temperature CSV per frame.

**Tab 2: Self-supervised learning**
1. **Specimens:** add one test per specimen (folders, files, or the data loaded in tab 1, including its ROI) and rename them.
2. **AUTO-LABEL:** patch size, frames per test, patches per frame, bin width, LBP error metric and LBP threshold.
3. **TRAIN:** hidden layers, epochs, mask ratio and learning rate, with live learning curves. **Stop** keeps the best model so far. Models can be saved and loaded.
4. **Let the model label a test:** views of the learning curves, held-out check (scatter plots + confusion matrix), labelled time series (model vs computed, ID confidence, embedding drift) and label maps with a frame slider. The labels can be exported to CSV.

Long steps show progress in the status bar. Errors appear in a dialog instead of stopping the app. Scripted control is available through `getappdata(irtApp, 'api')`.

## 1. Install

1. Unzip anywhere, e.g. `C:\toolboxes\FLIRThermalToolbox`.
2. In MATLAB:
   ```matlab
   cd C:\toolboxes\FLIRThermalToolbox
   setup_irt(true)      % adds the folder to the path and runs the self-tests (16 + 9 + 10 checks)
   savepath             % optional: keep it on the path for future sessions
   ```
3. Type **`irtApp`** to open the point-and-click user interface (section 0), or run `help irt` / `help irt.ssl` to list the functions, or open `examples/demo_irt.m` / `examples/demo_ssl.m`.

All functions are in the `irt` namespace (`irt.readFLIR`, `irt.analyze`, ...), so they can't clash with your own functions or other toolboxes.

## 2. What it reads

| Input | Function | Notes |
|---|---|---|
| FLIR radiometric JPEG (R-JPEG) | `irt.readFLIR` | E/T/Exx/Cx/AX8/A/SC series, FLIR ONE, Zenmuse XT/XTR, ... Raw data stored either uncompressed or as PNG; both handled |
| Folder, wildcard or list of R-JPEGs | `irt.readSequence` | Natural sort order (`IR_2` before `IR_10`), or `'SortBy','time'` |
| FLIR `.seq` radiometric video | `irt.readSEQ` / `irt.readSequence` | Streams frame by frame; `'Frames', 1:5:N` to subsample |
| **AVI video** (16-bit radiometric, 8-bit grey/palette, 24/32-bit colour, compressed) | `irt.readAVI` / `irt.readSequence`; frames to files with `irt.aviExtract` | All frames extracted; pixel values converted to °C as described in section 4.5 |
| CSV/TXT temperature exports | `irt.readCSV` / `irt.readSequence` | `;` `,` tab or space; decimal commas; header lines and row/column index numbers are skipped; several frames per file |
| `.mat` file or numeric `H×W×N` array | `irt.readSequence` | For data already converted elsewhere |
| FLIR `.csq` (compressed video) | not supported | Its frames are JPEG-LS compressed. Export as `.seq`, R-JPEG frames or CSV from FLIR Thermal Studio / ResearchIR |

## 3. What it computes

| Quantity | Function | Output |
|---|---|---|
| Pixel temperature | `irt.readFLIR`, `irt.readSequence` | `H×W` or `H×W×N` (°C or K) |
| **Temporal std** of each pixel over the sequence | `irt.stdMap(T)` | `H×W` |
| **Local spatial std** in a w×w window around each pixel | `irt.stdMap(T,'Mode','spatial','Window',7)` | `H×W` (×N) |
| **Moving temporal std** (sliding window of frames) | `irt.stdMap(T,'Mode','moving','Window',25)` | `H×W×N` |
| **Temporal entropy** of each pixel's temperature history | `irt.entropyMap(T)` | `H×W` |
| **Local entropy** in a w×w window around each pixel | `irt.entropyMap(T,'Mode','spatial')` | `H×W` (×N) |
| **Entropy of each whole frame / ROI** | `irt.imageEntropy(T)` | `N×1` |
| Per-frame mean, max, min, median, std, range, entropy (AIRT, MIRT, SDIRT, ...) | `irt.frameStats(T)` | `N×1` series |
| All of the above + differential images + figures + export | `irt.analyze(...)` | struct `R` |

Defaults: a single image gives *local* maps; a sequence gives *temporal* maps. Pass `'Mode'` to override.

## 4. Methods

### 4.1 Raw counts → temperature
FLIR files store raw detector counts `S` plus the camera's calibration constants (Planck `R1, R2, B, F, O`) and the measurement settings (emissivity ε, distance, reflected temperature, air temperature, humidity, optional IR window). The conversion follows the same model as ExifTool and the R package *Thermimage*, which is based on Minkina & Dudzik, *Infrared Thermography: Errors and Uncertainties*:

1. **Atmospheric transmission.** τ is computed from distance `d`, relative humidity and air temperature `Ta`:
   `h2o = RH · exp(1.5587 + 0.06939·Ta − 0.00027816·Ta² + 0.00000068455·Ta³)`
   `τ = X·exp(−√(d/2)·(α1 + β1·√h2o)) + (1−X)·exp(−√(d/2)·(α2 + β2·√h2o))`
2. **Planck curve in raw units.** `S(T) = R1 / (R2·(exp(B/T) − F)) − O`
3. **Remove disturbing radiation.** Subtract the reflected surroundings, the atmosphere and the IR window, then divide by ε·τ to get the object's own signal `S_obj`.
4. **Invert the Planck curve.** `T = B / ln(R1/(R2·(S_obj + O)) + F)` (K), then convert to °C.

Every setting can be overridden per call (`'Emissivity'`, `'ObjectDistance'`, `'ReflectedTemp'`, `'AtmosphericTemp'`, `'RelativeHumidity'`, `'IRWindowTemp'`, `'IRWindowTransmission'`). The values actually used are returned in `S.Params`.

### 4.2 Standard deviation
- **Temporal:** `σ(x,y) = sqrt( Σ_t (T(x,y,t) − T̄(x,y))² / (n−1) )`. This shows where the surface fluctuated or drifted during the test.
- **Local spatial:** the same formula over the valid pixels in a w×w neighbourhood. It highlights thermal heterogeneity such as crack edges, shear bands and hot spots. Borders and masked pixels are handled correctly, because only valid neighbours are counted.
- **Frame std (SDIRT):** the spatial std of all ROI pixels in a frame, one value per frame.

All computations ignore `NaN` values and use `n−1` normalisation (set `'Weight', 1` for `n`).

### 4.3 Thermal entropy
`H = − Σ_k p_k · log2(p_k)`, where `p_k` is the fraction of samples in temperature bin `k`. The samples are the pixels of a frame (frame entropy), the pixels of a w×w window (local map), or the frames of one pixel (temporal map). Low `H` means a uniform, ordered temperature field. High `H` means temperatures are spread over many states, i.e. a disordered or heterogeneous field.

**Binning matters, so fix it once and report it:**
- `'BinWidth', 0.1` (default): fixed-width bins of 0.1 °C anchored at 0 °C. The value is physically interpretable and directly comparable across frames, specimens and tests. Choose roughly 1–2× your camera's NETD (thermal sensitivity), because narrower bins mostly measure sensor noise.
- `'NumBins', 256`: adaptive bins spanning each frame's own min–max. This gives a scale-free measure of the *shape* of the distribution and matches the grey-level "image entropy" of a palette image. Add `'Range', [lo hi]` to fix the span for all frames.
- `'Base'`: 2 for bits (default), `exp(1)` for nats.

### 4.4 Differential images
`irt.analyze(..., 'Differential', X)` also computes all frame statistics on:
- `'first'`: ΔT(k) = T(k) − T(1)
- `'previous'`: ΔT(k) = T(k) − T(k−1)
- `n`: ΔT(k) = T(k) − mean of the first n frames, which gives a less noisy reference

Subtracting the initial field cancels fixed patterns such as emissivity differences across the surface, uneven background heating and lens vignetting. What remains is the stress- or damage-induced thermal response, which in loading tests is usually far easier to see in ΔT std and entropy than in raw T.

### 4.5 AVI videos: from pixel values to temperature
An AVI stores pixel *values*, not temperatures, and how they convert depends on how the video was made:

| Video type | How to convert | Accuracy in tests |
|---|---|---|
| **16-bit radiometric** (FLIR ResearchIR / Thermal Studio "TLinear" export, Optris, scientific cameras) | linear: `T = Gain × value + Offset`. Presets: `'flir-tlinear-0.01k'` (0.01·v − 273.15), `'flir-tlinear-0.1k'` (0.1·v − 273.15), `'optris'` ((v − 1000)/10). Confirm against your export settings | exact to the export resolution (±0.005 °C for 0.01 K) |
| **8-bit grey** or **8-bit palette (indexed)** | `'Span', [Tmin Tmax]`: the colour-scale limits shown in the video | ±½ grey level (±0.03 °C for a 14 °C span) |
| **24/32-bit false colour** (iron, rainbow, ...) | `'Span'` plus the **colour bar**: `irt.aviColourBar` samples it from a frame between the cold and hot ends. Each pixel is matched to the nearest bar colour; text, crosshairs and logos match nothing and become NaN | ±0.07 °C with a 200-px bar over a 14 °C span |
| **Compressed** (MJPEG, H.264, ...) | same as above, decoded with MATLAB's VideoReader | compression adds errors: about 0.05 °C mean, 0.2 °C worst 1 % in tests |

Things to know before you rely on AVI data:
- **Locked scale.** With automatic range (AGC) on during recording, every frame has its own colour scale, so values are not comparable between frames. No software fix exists after the fact; re-export from the radiometric original.
- **Prefer the radiometric original.** If you still have the `.seq`/`.csq` or R-JPEGs, use them, or export 16-bit TLinear AVI. A screen-recorded colour video is the least accurate source.
- **Emissivity and other radiometric settings** in tab 1 apply only to FLIR radiometric files. An AVI carries the camera's already-converted values.
- **Frame extraction** (`irt.aviExtract`) streams frame by frame, so recordings larger than memory are fine. Uncompressed files over 4 GB (OpenDML) and recordings cut off mid-frame are handled.

## 5. Practical guidance for loading tests (rock / coal / concrete)

- **Emissivity.** Use a measured value for your material, e.g. the reference-tape or contact-thermocouple method. Many rocks fall around 0.90–0.96 in the 8–14 µm band, but this is a typical range, not a constant: moisture, polish and mineralogy change it. A wrong ε mainly shifts absolute temperature. Differential and std/entropy metrics are much less sensitive to it.
- **Reflected temperature.** Measure it (crumpled-foil method) and shield the specimen from the loading frame, lights and people. Reflections can mimic "precursor" signals.
- **ROI.** Restrict all statistics to the specimen face (`irt.selectROI` or `irt.makeMask`). Background and platens otherwise dominate std and entropy.
- **Fixed settings.** Keep `BinWidth`, `Window` and ROI the same across all specimens you compare, and report them in your methods section.
- **Time alignment.** `R.t` comes from the camera timestamps (millisecond resolution). Note the offset to your loading-machine clock, or align on a clear event such as failure.
- **Noise floor.** Record 10–30 s of the unloaded specimen first. Its std/entropy is your baseline for judging whether a later rise is real.

## 6. Output files (`irt.exportResults` / `'ExportDir'`)

| File | Content |
|---|---|
| `timeseries.csv` | frame, time_s, datetime, mean, max, min, median, std, range, entropy (+ `d_*` columns for ΔT) |
| `temperature.csv` | pixel temperatures (single image) |
| `mean_temperature.csv` | per-pixel mean over time (sequence) |
| `std_map.csv`, `entropy_map.csv` | pixel-wise std and entropy maps |
| `results.mat` | the full result struct, including the temperature stack |
| `frames/frame_00001.csv` ... | every frame's temperature matrix (`irt.exportResults(R, dir, 'Frames', true)`) |

## 7. Function reference

```
irt.readFLIR(file, ...)            one R-JPEG -> S.Temp, S.Raw, S.Params, S.Meta, S.Time
irt.readSequence(src, ...)         many frames -> Q.Temp (HxWxN), Q.t, Q.Time, Q.Files
irt.readSEQ(file, ...)             .seq file  -> same as readSequence
irt.readCSV(file, ...)             exported CSV/TXT -> HxW or HxWxN
irt.readAVI(file, ...)             AVI video, all frames -> Q.Temp (HxWxN); 'Preset'/'Gain'/'Offset'/'Span'/'Palette'
irt.aviExtract(file, dir, ...)     every frame -> frame_00001.png (exact) + .csv (deg C) + frames.csv
irt.aviInfo(file)                  size, bit depth, codec, fps, number of frames
irt.aviFrame(file, k)              frame k as stored
irt.aviColourBar(frame, xy)        colour scale read from the on-screen colour bar
irt.raw2temp(raw, P, ...)          raw counts -> temperature
irt.stdMap(T, 'Mode', ...)         temporal | spatial | moving std
irt.entropyMap(T, 'Mode', ...)     temporal | spatial entropy
irt.imageEntropy(T, ...)           entropy per frame
irt.frameStats(T, ...)             mean/max/min/median/std/range/entropy per frame
irt.analyze(src, ...)              everything; plots; export
irt.plotResults(R)                 figures
irt.exportResults(R, dir, ...)     CSV + MAT
irt.makeMask(sz, shape, params)    rect / circle / poly ROI
irt.selectROI(T)                   mouse-drawn polygon ROI
irt.parseFFF(bytes, ...)           low-level FLIR FFF decoder

irt.ssl.autoLabel(samples, ...)    self-labelled patch dataset (entropy, LBP error, std, sample ID)
irt.ssl.train(D, ...)              self-supervised multi-task network
irt.ssl.labelSequence(model, src)  model labels every frame of a new test (+ maps, ID, drift)
irt.ssl.predict / evaluate         patch predictions / R2, RMSE, accuracy, confusion
irt.ssl.plotTraining / plotLabels  figures
irt.ssl.lbp / lbpHist / lbpError   Local Binary Pattern tools
```
Each function has full help: `help irt.stdMap`, etc.

## 8. Validation

- **Temperature conversion** was cross-checked against independent implementations on five real FLIR files: FLIR SC660 (uncompressed raw), FLIR AX8 and a second FLIR camera (PNG raw, byte-swapped), DJI Zenmuse XTR (ε = 0.70 at 20 m), and a FLIR `.seq` recording. The tools used were the Python reader *flyr*, and ExifTool-extracted raw data run through the published Thermimage equations. The maximum difference was ≤ 3×10⁻⁵ °C. Camera metadata (Planck constants, emissivity, distance, timestamps) matches ExifTool.
- **Metrics:** `tests/run_tests.m` checks every std and entropy mode, the frame statistics, the CSV reader and a raw↔temperature round trip against slow brute-force loops on synthetic data (16 checks, including NaN and ROI handling).
- **SEQ robustness:** padded files and false `FFF` byte patterns inside image data are handled by header validation.
- **AVI:** test videos were written by ffmpeg and by an independent writer from a known temperature stack. Formats covered: 16-bit grey (bottom-up DIB and top-down FourCC), 8-bit grey, 8-bit palette, 24-bit colour with colour bar and text overlay, OpenDML, truncated files and MJPEG. Errors stayed at the theoretical quantisation limit for every uncompressed format, extracted PNGs are bit-exact, and random frame access equals sequential reading. `tests/run_avi_tests.m` (9 checks) writes its own AVIs, so it runs anywhere.
- `irtApp` was driven end to end by an automated script in Octave on Linux (load image / sequence, ROI, analysis, every display mode, export, auto-label, training, labelling), with screenshots checked by eye. Mouse-only steps (ROI drawing, file dialogs) were not automated.
- Development testing was done in GNU Octave 8.4. The code uses only syntax common to MATLAB and Octave. Run `setup_irt(true)` once in your MATLAB to confirm.

## 9. Limitations

- `.csq` files (JPEG-LS compressed) are not decoded. Export them to `.seq`, R-JPEG or CSV first.
- AVI temperatures are only as good as the video. Accuracy depends on the conversion you specify (section 4.5) and on a locked colour scale. Compressed AVIs additionally depend on MATLAB's VideoReader and the codecs installed on your computer.
- DJI's own R-JPEG format (e.g. M2EA, H20T, M30T) is not the FLIR format and is not supported. FLIR-core Zenmuse XT/XTR files are supported.
- The model assumes a grey-body surface and a uniform reflected temperature, just like the camera's own software. Absolute accuracy is limited by the camera itself (typically ±2 °C or ±2 %). Relative changes, std and entropy are far more precise than that.
- Big-endian FLIR files are handled by the code but were not available for testing.
- `irt.ssl` uses a fully connected network written in base MATLAB. That is adequate for 32×32 patches and a few specimens. For large datasets, a convolutional network (MATLAB Deep Learning Toolbox or PyTorch) using the same labels would be the upgrade.

## 10. Self-supervised learning module (`irt.ssl`)

### 10.1 Idea
The thermal sequences label themselves. Each frame is cut into patches (default 32×32 px), and every patch automatically gets four labels with no manual annotation:

| Label | Definition |
|---|---|
| **Thermal entropy** | `H = −Σ p_k log2 p_k` of the patch temperatures (bins of `BinWidth` °C) |
| **Squared LBP error** | Local Binary Pattern texture histogram of the patch now (`h`) vs the same patch in frame 1, the initial state (`h0`): `Σ_k (h_k − h0_k)²`. `'LBPMetric','chi2'` gives the χ² distance instead |
| **Standard deviation** | std of the patch temperatures (°C) |
| **Sample ID** | which specimen/test the patch came from |

A neural network then learns to produce these labels **by itself** from the raw thermal patch. Two things make this a genuine self-supervised task rather than plain curve fitting:
- **Masked inputs.** Random blocks of each patch are hidden during training, but the label is still that of the full patch. The network must infer thermal texture from partial views, the same principle as masked feature prediction (MaskFeat, which predicts hand-crafted HOG features from masked images).
- **Random 90° rotations and mirrors.** The labels do not change under them, because the LBP is the rotation-invariant `riu2` type.

The network's last hidden layer becomes a learned **thermal-texture embedding** of each patch.

```
patch now (texture) ┐                      ┌─ entropy ┐
patch − frame 1 (ΔT) ┴─► 256 ReLU ─► 64 ReLU ┼─ LBP err ├ regression
                                (embedding) ├─ std     ┘
                                            └─ sample ID (softmax)
```
Written in base MATLAB with hand-coded back-propagation and Adam. No Deep Learning Toolbox is needed.

### 10.2 Workflow
```matlab
D = irt.ssl.autoLabel({'D:\G01','D:\G02','D:\S01\t.seq','D:\S02\t.seq'}, ...
                      'SampleNames', {'G01','G02','S01','S02'}, 'Emissivity', 0.93);
model = irt.ssl.train(D);                    % self-supervised multi-task training
irt.ssl.plotTraining(model)                  % learning curves, held-out R², confusion matrix
L = irt.ssl.labelSequence(model, 'D:\G03');  % the model labels a new test, frame by frame
irt.ssl.plotLabels(L)
```
`L` holds, for every frame: the model's entropy, LBP error and std (patch means, plus patch maps); the predicted sample ID with its confidence; the embedding; and the **embedding drift** from the initial state. With `'ComputeTrue', true` (the default) it also holds the directly computed labels for comparison.

### 10.3 Design choices you should know
- **Honest validation.** Held-out data are contiguous *time blocks* of each test, not random patches. Neighbouring frames are almost identical, so a random split would inflate R². The leave-one-specimen-out check in `examples/demo_ssl.m` is the real test of generalisation to new rock.
- **LBP error is trained on a log scale** (`'LogTargets'`), because it is heavy-tailed: most patches are near 0 and a few are large. The evidence was mixed. At a small training budget, log scale doubled held-out R² (0.25 → 0.50) and cut late-stage over-prediction from 3.0× to 1.6×. At full budget, raw scale scored higher R² (0.78 vs 0.55) with similar late-stage bias. Try both on your data: `'LogTargets', [false false false]` turns it off.
- **Sample ID is learned from texture, not absolute temperature.** The patch mean is removed by default. Otherwise the model could identify specimens just from ambient temperature on the test day (`'UseAbsoluteTemp', true` re-enables it).
- **Sample ID for a specimen the model has never seen** returns the *most similar* known specimen. Read the confidence: in testing it was about 0.85 for a known specimen and about 0.4 for an unseen one.

### 10.4 What the outputs are good for, and what they are not
- The model's entropy/LBP/std mostly reproduce quantities you can compute directly. Their value is (a) a check that the network has learned meaningful thermal texture, and (b) the residual (model − computed): large residuals flag thermal patterns unlike anything seen in training.
- **Embedding drift** condenses "how far has the surface thermal texture moved from its initial state" into one curve. It is a *candidate* precursor index, not a validated one. It responds to any change, including uniform warming or camera drift, so correlate it with stress/AE data before drawing conclusions.
- Subtle frame-to-frame trends (a few hundredths of a bit of entropy, or of a °C of std) can be smaller than the model's error. Use the computed values from `irt.analyze` for those, and the model for patterns and representation.

### 10.5 Validation of the module
- `tests/run_ssl_tests.m` (10 checks, about 10 s): LBP codes in all three mappings vs brute force; riu2 rotation/mirror invariance; LBP error metrics; back-propagation vs finite differences (relative error about 10⁻⁸); and end-to-end learning on synthetic specimens.
- **Semi-synthetic loading test.** Four specimens were built from four real FLIR thermograms (SC660, Zenmuse XTR, a handheld FLIR, a `.seq` recording), each given 120 frames of uniform warming, scattered micro-crack hot spots and a growing crack band, plus 0.05 °C noise. 19,200 patches; results are in section 10.6. A noise threshold for LBP (`'LBPThreshold', 0.1`) gave no improvement in this test, so the default stays 0 (classic LBP).
- No real loading-test data were available, so performance on your rock tests must be checked with your own held-out specimens.

### 10.6 Semi-synthetic results (default settings)
Held-out time blocks (3,840 patches; 60 epochs, about 5 min in Octave, faster in MATLAB):

| Label | R² | RMSE |
|---|---|---|
| Thermal entropy | 0.976 | 0.27 bits |
| Squared LBP error | 0.55 (0.78 with raw-scale target) | 0.0015 |
| Std | 0.993 | 0.17 °C |
| Sample ID | accuracy 99.9 % | |

A **new test of a known specimen** (different crack geometry, never trained on):
- The sample ID was correct, with confidence 0.87.
- The LBP-error curve tracked the computed one (r = 0.93), but over-predicted the final stage by about 2×.
- Frame-mean entropy and std had 1–4 % offsets, larger than their tiny trends in this test, so their time curves are *not* reliable from the model.
- Embedding drift rose steadily (×1.8 → ×19 of baseline scatter) as damage grew.

A **specimen never seen** was assigned to its nearest known specimen with low confidence (0.40), correctly signalling "unfamiliar".

Figures from this run: `docs/ssl_example_learning_curves.png`, `docs/ssl_example_heldout.png`, `docs/ssl_example_labels.png`.

## 11. References
- P. Harvey, ExifTool, FLIR tag documentation (FFF/CameraInfo record layout).
- G. Tattersall, *Thermimage: Thermal Image Analysis*, R package (raw2temp model).
- W. Minkina, S. Dudzik, *Infrared Thermography: Errors and Uncertainties*, Wiley, 2009.
- C. E. Shannon, "A Mathematical Theory of Communication", *Bell Syst. Tech. J.*, 1948.
- T. Ojala, M. Pietikäinen, T. Mäenpää, "Multiresolution gray-scale and rotation invariant texture classification with local binary patterns", *IEEE TPAMI* 24(7), 2002.
- C. Wei et al., "Masked Feature Prediction for Self-Supervised Visual Pre-Training" (MaskFeat), CVPR 2022.
