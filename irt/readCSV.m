function [T, info] = readCSV(file, varargin)
%IRT.READCSV  Read temperature matrices exported as text (CSV/TXT).
%   [T, INFO] = irt.readCSV(FILE) reads a temperature export from FLIR
%   Tools, FLIR Thermal Studio, ResearchIR or similar software and returns
%   an HxW matrix, or an HxWxN stack if the file holds several frames.
%
%   The reader is tolerant of common export variations:
%     - header/text lines before or between frames are skipped
%     - delimiter is detected (';' tab ',' or spaces)
%     - decimal commas (e.g. "23,45;23,47") are handled
%     - a column of row numbers and/or a row of column numbers is dropped
%   Each block of consecutive numeric rows with the same length is a frame.
%
%   Options:
%     'Delimiter'     'auto' (default) | ',' | ';' | '\t' | ' '
%     'DecimalComma'  'auto' (default) | true | false
%     'DropIndex'     'auto' (default) | true | false
%     'Class'         'single' (default) | 'double'
%
%   INFO reports what was detected (delimiter, frames, dropped indices).
%   Check that size(T) matches your camera resolution after reading.

p = inputParser;
p.FunctionName = 'irt.readCSV';
p.addParameter('Delimiter', 'auto');
p.addParameter('DecimalComma', 'auto');
p.addParameter('DropIndex', 'auto');
p.addParameter('Class', 'single');
p.parse(varargin{:});
opt = p.Results;
file = char(file);

txt = fileread(file);
lines = regexp(txt, '\r\n|\n|\r', 'split');
lines = lines(~cellfun(@isempty, strtrim(lines)));
if isempty(lines)
    error('irt:readCSV:empty', 'File is empty: %s', file);
end

% ---- delimiter and decimal separator
numLike = lines(~cellfun(@isempty, regexp(lines, '^\s*[-+]?\d', 'once')));
if isempty(numLike)
    error('irt:readCSV:noNumbers', 'No numeric rows found in %s', file);
end
sample = numLike(max(1, end - 49):end);
delim = opt.Delimiter;
if strcmpi(delim, 'auto')
    delim = detectDelimiter(sample);
elseif strcmp(delim, '\t')
    delim = sprintf('\t');
end
dc = opt.DecimalComma;
if ischar(dc) && strcmpi(dc, 'auto')
    dc = ~strcmp(delim, ',') && ~isempty(regexp(strjoin(sample, ' '), '\d,\d', 'once'));
end

% ---- parse numeric rows
nL = numel(lines);
rows = cell(nL, 1);
rowLen = zeros(nL, 1);
for i = 1:nL
    s = strtrim(lines{i});
    if dc
        s = strrep(s, ',', '.');
    end
    if strcmp(delim, ' ')
        nTok = numel(regexp(s, '\S+', 'match'));
    else
        if numel(s) >= 1 && s(end) == delim
            s = s(1:end - 1);                % trailing delimiter
        end
        nTok = numel(strfind(s, delim)) + 1;
        s = strrep(s, delim, ' ');
    end
    v = sscanf(s, '%f').';
    if numel(v) >= 2 && numel(v) == nTok
        rows{i} = v;
        rowLen(i) = numel(v);
    end
end

% ---- group consecutive numeric rows of equal length into blocks
blocks = {};
i = 1;
while i <= nL
    if rowLen(i) == 0
        i = i + 1;
        continue
    end
    j = i;
    while j < nL && rowLen(j + 1) == rowLen(i)
        j = j + 1;
    end
    if j > i
        blocks{end + 1} = vertcat(rows{i:j}); %#ok<AGROW>
    end
    i = j + 1;
end
if isempty(blocks)
    error('irt:readCSV:noMatrix', 'No temperature matrix found in %s', file);
end

% ---- drop index row/column and keep the frames
droppedRow = false;
droppedCol = false;
for k = 1:numel(blocks)
    [blocks{k}, dr, dcol] = dropIndices(blocks{k}, opt.DropIndex);
    droppedRow = droppedRow || dr;
    droppedCol = droppedCol || dcol;
end
sz = cellfun(@(m) numel(m), blocks);
[~, big] = max(sz);
ref = size(blocks{big});
same = cellfun(@(m) isequal(size(m), ref), blocks);
frames = blocks(same);
T = zeros(ref(1), ref(2), numel(frames), opt.Class);
for k = 1:numel(frames)
    T(:, :, k) = frames{k};
end

info = struct('File', file, 'Delimiter', delim, 'DecimalComma', logical(dc), ...
    'NumFrames', numel(frames), 'DroppedIndexRow', droppedRow, ...
    'DroppedIndexColumn', droppedCol, 'IgnoredBlocks', sum(~same));
end

% =====================================================================
function d = detectDelimiter(sample)
cands = {';', sprintf('\t'), ','};
for k = 1:numel(cands)
    cnt = cellfun(@(s) numel(strfind(s, cands{k})), sample);
    if median(cnt) >= 1
        d = cands{k};
        return
    end
end
d = ' ';
end

% =====================================================================
function [M, dr, dcol] = dropIndices(M, mode)
dr = false;
dcol = false;
if islogical(mode) || isnumeric(mode)
    if mode
        M = M(2:end, 2:end);
        dr = true;
        dcol = true;
    end
    return
end
isIdx = @(v) numel(v) > 2 && all(v == round(v)) && all(diff(v) == 1) && any(v(1) == [0 1]);
inner = M(min(2, end):end, min(2, end):end);
if all(inner(:) == round(inner(:)))
    return          % integer-valued data: cannot tell indices from temperatures
end
if size(M, 2) > 2 && isIdx(M(:, 1).')
    M = M(:, 2:end);
    dcol = true;
end
if size(M, 1) > 2 && isIdx(M(1, :))
    M = M(2:end, :);
    dr = true;
end
end
