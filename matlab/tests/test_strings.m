% Writing and reading arrays of strings.
%
% libdaec stores an array of strings as one blob: each element in UTF-8
% followed by a zero byte, back to back, in column-major order. This is what
% DataEcon.jl and TimeSeriesEcon.m (tse.daec) write. Before this was handled,
% DEFile.write sent a string array to store_scalar, which stored only its
% first element, and reading any array of strings raised "Reading a
% vector/matrix of strings is not supported".
%
% Covered here:
%   1. round trips through DEFile.write / DEFile.read: string vectors, rows,
%      matrices and 3-d arrays, cellstr, char matrices, empty strings and
%      non-ASCII text; lone strings still store as scalars and read as char
%   2. blobs written through the low-level calls, the layout julia produces
%   3. refusals: missing strings
%   4. if TimeSeriesEcon.m (+tse) is on the path: files written here read in
%      tse.daec, and files written by tse.daec read here
%
% Arrays of strings read back as string arrays, whatever was written (string,
% cellstr or char matrix).

DAEC.load()
test_dir = '';
testFile = fullfile(test_dir, ['test_daec_strings_' num2str(randi(1000)) '.daec']);

num_passed = 0;
num_tests = 0;

% non-ASCII written with char codes: e acute, euro sign and a character
% outside the BMP (a UTF-16 surrogate pair)
eacute = char(233);
euro = char(8364);
emoji = char([55357 56898]);

% --- 1. round trips ---------------------------------------------------------
data = struct();
data.str_col = ["a"; ""; "ccc"];
data.str_row = ["x", "yy", "zzz"];
data.str_mat = ["a", "caf" + eacute, ""; euro, "b c", string(emoji)];
data.str_3d = reshape("s" + string(1:12), 2, 2, 3);
data.str_empty = strings(0, 1);
data.cellstr_col = {'one'; 'two'};
data.cellstr_mat = {'a', 'bb'; 'ccc', ''};
data.char_mat = ['ab'; 'cd'; 'ef'];
data.lone_string = "just one";
data.lone_char = 'just one';
data.lone_cellstr = {'only'};

expected = struct();
expected.str_col = data.str_col;
expected.str_row = data.str_row;
expected.str_mat = data.str_mat;
expected.str_3d = data.str_3d;
expected.str_empty = data.str_empty;
expected.cellstr_col = string(data.cellstr_col);
expected.cellstr_mat = string(data.cellstr_mat);
expected.char_mat = ["ab"; "cd"; "ef"];
expected.lone_string = 'just one';   % scalars read back as char
expected.lone_char = 'just one';
expected.lone_cellstr = 'only';

de = DEFile(testFile);
de.truncate();
de.write('roundtrip', data);
de.close();

de = DEFile(testFile);
got = de.read(0, 'roundtrip');
de.close();
[num_passed, num_tests] = compare_all(expected, got, 'roundtrip', num_passed, num_tests);

% --- 2. the layout julia writes -----------------------------------------------
% A 3-element vector, a 2x2 matrix and a 2x1x2 N-d array of strings.
enums = DAEC.enums;
S = enums.type_t.type_string;
none = enums.frequency_t.freq_none;

vec = ["alpha"; ""; "caf" + eacute];
mat = ["a", "c"; "b", "d"];
nd = reshape(["p", "q", "r", "s"], 2, 1, 2);

de = DEFile(testFile);
de.truncate();
pid = de.new_catalog(0, 'raw');

blob = utf8_blob(vec);
axis_id = de.create_axis(none, numel(vec), 1);
id_ptr = libpointer('int64Ptr', 0);
DAEC.check_call('de_store_tseries', de.ptr, pid, 'vec', enums.type_t.type_vector, ...
    S, none, axis_id, numel(blob), libpointer('uint8Ptr', blob), id_ptr);

blob = utf8_blob(mat);
a1 = de.create_axis(none, size(mat, 1), 1);
a2 = de.create_axis(none, size(mat, 2), 1);
id_ptr = libpointer('int64Ptr', 0);
DAEC.check_call('de_store_mvtseries', de.ptr, pid, 'mat', enums.type_t.type_matrix, ...
    S, none, a1, a2, numel(blob), libpointer('uint8Ptr', blob), id_ptr);

blob = utf8_blob(nd);
axis_ids = zeros(1, 3);
for i = 1:3
    axis_ids(i) = de.create_axis(none, size(nd, i), 1);
end
id_ptr = libpointer('int64Ptr', 0);
DAEC.check_call('de_store_ndtseries', de.ptr, pid, 'nd', enums.type_t.type_ndtseries, ...
    S, none, 3, libpointer('int64Ptr', int64(axis_ids(:))), numel(blob), ...
    libpointer('uint8Ptr', blob), id_ptr);
de.close();

de = DEFile(testFile);
got = de.read(0, 'raw');
de.close();
[num_passed, num_tests] = compare_all(struct('vec', vec, 'mat', mat, 'nd', nd), ...
    got, 'raw', num_passed, num_tests);

% --- 3. refusals --------------------------------------------------------------
% A missing string has no stored form.
de = DEFile(testFile);
de.truncate();
num_tests = num_tests + 1;
try
    de.write('missing', ["a"; missing], 0);
    fprintf('❌ missing: expected error DAEC:MissingString\n');
catch err
    if strcmp(err.identifier, 'DAEC:MissingString')
        num_passed = num_passed + 1;
    else
        fprintf('❌ missing: expected DAEC:MissingString, got %s: %s\n', err.identifier, err.message);
    end
end
de.close();

% --- 4. TimeSeriesEcon.m interop ------------------------------------------------
if exist('tse.MIT', 'class') == 8
    arrays = struct('str_col', data.str_col, 'str_row', data.str_row, ...
        'str_mat', data.str_mat, 'str_3d', data.str_3d);

    % written here, read in tse.daec
    de = DEFile(testFile);
    de.truncate();
    de.write(arrays);
    de.close();
    got = tse.daec.readdb(testFile);
    [num_passed, num_tests] = compare_all(arrays, got, 'tse reads DataEcon', num_passed, num_tests);

    % written by tse.daec, read here
    delete(testFile);
    tse.daec.writedb(testFile, arrays);
    de = DEFile(testFile);
    got = de.read();
    de.close();
    [num_passed, num_tests] = compare_all(arrays, got, 'DataEcon reads tse', num_passed, num_tests);
else
    fprintf('(TimeSeriesEcon.m is not on the path; interop checks skipped)\n');
end

if num_passed == num_tests
    fprintf('✅ string arrays are working (%d/%d).\n', num_passed, num_tests);
else
    fprintf('❌ %d of %d STRING TESTS FAILED!\n', num_tests - num_passed, num_tests);
end

% Clean up
if exist(testFile, 'file')
    delete(testFile);
end


function blob = utf8_blob(s)
    parts = cell(1, numel(s));
    for k = 1:numel(s)
        parts{k} = [reshape(unicode2native(char(s(k)), 'UTF-8'), 1, []), uint8(0)];
    end
    blob = [uint8.empty(1, 0), parts{:}];
end

function [num_passed, num_tests] = compare_all(expected, got, label, num_passed, num_tests)
    for f = fieldnames(expected)'
        name = f{1};
        num_tests = num_tests + 1;
        want = expected.(name);
        if ~isfield(got, name)
            fprintf('❌ %s/%s: missing from what was read\n', label, name);
            continue
        end
        have = got.(name);
        if ~strcmp(class(want), class(have))
            fprintf('❌ %s/%s: expected class %s, got %s\n', label, name, class(want), class(have));
        elseif ~isequal(size(want), size(have))
            fprintf('❌ %s/%s: expected size %s, got %s\n', label, name, mat2str(size(want)), mat2str(size(have)));
        elseif ~isequal(want, have)
            fprintf('❌ %s/%s: values differ\n', label, name);
            disp(want); disp(have);
        else
            num_passed = num_passed + 1;
        end
    end
end
