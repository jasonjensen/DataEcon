classdef DAEC < handle

    methods (Static, Access=private)
        function inst = instance()
            persistent instance_;    % the singleton instance
            if isempty(instance_) || ~isvalid(instance_)
                instance_ = DAEC();
            end
            inst = instance_;
        end
    end
    
    properties
        libname
        debug_
        % How to handle a frequency with no IRIS equivalent when converting
        % dates: 'error' (default) or 'unit' to index by unit instead.
        iris_unsupported_freq_
    end

    properties (Constant)
        enums = daecenums(); % daecenums()
    end

    methods (Access=private)
        % private constructor, so it doesn't get called willy-nilly
        function inst = DAEC()
            inst.libname = '';
            switch computer
                case {'PCWIN', 'PCWIN64'}
                    inst.libname = 'libdaec';
                case {'GLNX86', 'GLNXA64'}
                    inst.libname = 'libdaec';
            end
            inst.debug_ = false;
            inst.iris_unsupported_freq_ = 'error';
        end
    end

    methods (Static)

        function daec = load(daecroot, o)
            arguments
                daecroot {mustBeFolder} = '.';
                % What to do with a frequency that has no IRIS equivalent.
                % 'error' refuses to guess; 'unit' falls back to unit
                % indexing, which keeps reading going but yields dates that
                % are wrong rather than absent, so it is opt-in. 'warn' does
                % the same as 'unit' and warns once per series.
                o.iris_unsupported_freq {mustBeMember(o.iris_unsupported_freq, {'error', 'warn', 'unit'})} = 'error'
            end
            daec = DAEC.instance;
            % set before the early return, so a later load() can change it
            daec.iris_unsupported_freq_ = o.iris_unsupported_freq;
            % nothing else to do if library is already loaded
            if libisloaded(daec.libname)
                return
            end
            % find the library and load it
            hpath = fullfile(daecroot,'include', 'daec.h');

            switch computer()
                case {'PCWIN', 'PCWIN64'}
                    libpath = fullfile(daecroot, 'bin', 'libdaec.dll');
                case {'GLNX86', 'GLNXA64'}
                    libpath = fullfile(daecroot, 'lib', 'libdaec.so');
                otherwise
                    error('DataEcon not supported on your platform.');
            end
            % capture output args to suppress warnings
            warning('off','MATLAB:loadlibrary:TypeNotFoundForStructure');
            [~,~] = loadlibrary(libpath, hpath, 'alias', 'libdaec');
            warning('on','MATLAB:loadlibrary:TypeNotFoundForStructure');
            % [~,~] = loadlibrary(libpath, hpath, mfilename='daecinfo');
            if not(strcmp(daec.enums.version, DAEC.version))
                warning('Incompatible DAEC version.')
            end
        end

        function unload()
            libname = DAEC.instance.libname;
            if libisloaded(libname)
                unloadlibrary(libname)
            end
        end

        function tf = isloaded()
            tf = libisloaded(DAEC.instance.libname);
        end

        function oldval = debug(tf)
            inst = DAEC.instance;
            oldval = inst.debug_;
            if exist('tf', 'var') == false
                inst.debug_ = true;
            else
                inst.debug_ = tf;
            end
        end

        % Get or set what happens when a frequency has no IRIS equivalent.
        % Called with no argument it only reads. Setting returns the previous
        % value, so it can be restored:
        %   old = DAEC.iris_unsupported_freq('unit');
        function oldval = iris_unsupported_freq(mode)
            inst = DAEC.instance;
            oldval = inst.iris_unsupported_freq_;
            if nargin > 0
                mustBeMember(mode, {'error', 'warn', 'unit'});
                inst.iris_unsupported_freq_ = mode;
            end
        end

        function db = readdb(path, NameValueArgs)
            arguments 
                path {mustBeTextScalar} = ''
                NameValueArgs.memory (1,1) {mustBeNumericOrLogical} = false
                NameValueArgs.read_to_iris (1,1) {mustBeNumericOrLogical} = false
                NameValueArgs.read_to_tse (1,1) {mustBeNumericOrLogical} = false
                NameValueArgs.iris_colnames_field {mustBeTextScalar} = ''
            end

            de = DEFile(path, 'memory', NameValueArgs.memory, 'readonly', true, 'read_to_iris', NameValueArgs.read_to_iris, 'read_to_tse', NameValueArgs.read_to_tse, 'iris_colnames_field', NameValueArgs.iris_colnames_field);
            db = de.read();
            de.close();
        end
        
        function writedb(path, db, NameValueArgs)
            arguments 
                path {mustBeTextScalar} = ''
                db {mustBeA(db, ["struct"])} = struct()
                NameValueArgs.iris_colnames_field {mustBeTextScalar} = ''
            end
            de = DEFile(path,  'readonly', false, 'iris_colnames_field', NameValueArgs.iris_colnames_field);
            de.truncate();
            de.write(db);
            de.close();
            
        end
    end

    methods (Static)
        function ver = version()
            ver = calllib(DAEC.instance.libname, 'de_version');
        end

        function de = open(varargin)
            de = DEFile(varargin{:});
        end

        function max_axes = max_axes()
            max_axes = calllib(DAEC.instance.libname, 'de_max_axes');
        end

        function old = old_iris()
            vstring = irisversion;
            year = str2double(vstring(1:4));
            old = year <= 2015
        end
    end

    methods (Static)
        % https://www.mathworks.com/help/matlab/call-c-library-functions.html
        % https://www.mathworks.com/help/matlab/matlab_external/passing-arguments-to-shared-library-functions.html

        function varargout = check_call(func, varargin)
            varargout = cell(1, nargout);
            [status, varargout{:}] = DAEC.call(func, varargin{:});
            DAEC.check(status);
        end

        function varargout = call(func, varargin)
            inst = DAEC.instance;
            varargout = cell(1, nargout);
            [varargout{:}] = calllib(inst.libname, func, varargin{:});           
        end

        function varargout = call_shim(func, varargin)
            inst = DAEC.instance;
            varargout = cell(1, nargout);
            [varargout{:}] = calllib(inst.shimname, func, varargin{:});           
        end

        function check(status)
            if (exist('status', 'var') > 0) && (status == 0)
                return
            end
            msg = repmat(' ', 1, 512);
            if DAEC.instance.debug_
                [status, msg] = calllib(DAEC.instance.libname, 'de_error_source', msg, numel(msg)-1);
            else
                [status, msg] = calllib(DAEC.instance.libname, 'de_error', msg, numel(msg)-1);
            end
            if status ~= 0
                error(msg);
            end
        end
    end

    methods (Static) % write helpers
        function [type, freq, val_ptr, nbytes] = prepare_scalar(value)
            nvals = numel(value);
            freq = DAEC.enums.frequency_t.freq_none;
            nbytes = nvals * 8;
            type = 0;
            if isfield(DAEC.enums.type_t_by_matlab_class, class(value))
                type = DAEC.enums.type_t_by_matlab_class.(class(value));
            end
            switch type
                case 1 % integer
                    val_ptr = libpointer('int64Ptr', int64(value));
                case 2 % unsigned int
                    val_ptr = libpointer('int64Ptr', int64(value));
                case 3 % date
                    if isa(value, 'datetime')
                        freq = DAEC.enums.frequency_t.freq_daily;
                        [year, month, day] = ymd(value);
                        date_ptr = libpointer('int64Ptr', int64(0));
                        val_ptr = DAEC.check_call('de_pack_calendar_date', freq, int32(year), uint32(month), uint32(day), date_ptr);
                    else
                        % DEDate array - extract frequency and values
                        freq = value(1).frequency;
                        if nvals == 1
                            vals = int64(value.value);
                        else
                            % Preallocate and extract values efficiently
                            vals = zeros(size(value), 'int64');
                            for i = 1:numel(value)
                                vals(i) = value(i).value;
                            end
                        end
                        val_ptr = libpointer('int64Ptr', vals);
                    end
                case 4 % double
                    if isreal(value)
                        val_ptr = libpointer('doublePtr', double(value));
                    else
                        type = DAEC.enums.type_t.type_complex;
                        convertedValue = complex(double(real(value)), double(imag(value)));
                        val_ptr = libpointer('doublePtr', [real(convertedValue), imag(convertedValue)]);
                        nbytes = nvals* 16;
                    end
                case 6 % string
                    if ischar(value) || isscalar(value)
                        char_val = char(value);
                        % Ensure null termination
                        if isempty(char_val) || char_val(end) ~= char(0)
                            char_val = [char_val, char(0)];
                        end
                        val_ptr = libpointer('cstring', char_val);
                        nbytes = length(char_val);
                    else
                        % an array of strings (store_matrix passes value(:))
                        bytes = DAEC.pack_strings(value);
                        nbytes = numel(bytes);
                        if nbytes == 0
                            val_ptr = libpointer();
                        else
                            val_ptr = libpointer('uint8Ptr', bytes);
                        end
                    end
                otherwise
                    if isfloat(value) && isscalar(value)
                        type = 4;
                        val_ptr = libpointer('doublePtr', double(value));
                    else
                        error('Unsupported value type %s', value)
                    end
            end
        end

        % Lay out a string array the way libdaec stores one, as DataEcon.jl and
        % TimeSeriesEcon.m do: each element in UTF-8 followed by a zero byte,
        % back to back, in column-major order.
        function bytes = pack_strings(value)
            if iscell(value)
                if ~iscellstr(value)
                    error('DAEC:NotAString', 'a cell array must hold only char rows to be stored as strings');
                end
                value = string(value);
            end
            value = string(value);
            if any(ismissing(value(:)))
                error('DAEC:MissingString', 'cannot store missing strings');
            end
            parts = cell(1, numel(value));
            for k = 1:numel(value)
                b = reshape(unicode2native(char(value(k)), 'UTF-8'), 1, []);
                if any(b == 0)
                    error('DAEC:EmbeddedZero', ...
                        'string %d contains a zero character, which cannot be stored', k);
                end
                parts{k} = [b, uint8(0)];
            end
            bytes = [uint8.empty(1, 0), parts{:}];
        end

        function packed_names = pack_column_names(names)
            if isempty(names)
                packed_names = '';
                return;
            end
            
            % Convert to cell array of chars for consistency
            packed_names = strjoin(names, char(10));  % char(10) = '\n'
        end

        function daec_date = daec_from_iris_date(ts) 
            old_iris = false;
            if isprop(ts, 'Start')
                % modern iris
                iris_freq = double(ts.Frequency);
                if iris_freq == 0
                    % integer dates; from_iris is 1-based so 0 has no entry
                    freq = DAEC.enums.frequency_t.freq_unit;
                else
                    freq = DAEC.enums.frequency_convert.from_iris(iris_freq);
                end
                val = double(ts.Start);
            else
                old_iris = true;
                % extract frequency from digits
                val = floor(ts.start);
                freq_stub = round((ts.start - val) * 100);
                if freq_stub == 0
                    freq_stub = 365;
                end
                freq = DAEC.enums.frequency_convert.from_iris(freq_stub);
            end
            
            switch freq
                case {  DAEC.enums.frequency_t.freq_yearly_dec, 
                        DAEC.enums.frequency_t.freq_halfyearly_jun,
                        DAEC.enums.frequency_t.freq_quarterly_mar,
                        DAEC.enums.frequency_t.freq_monthly
                    }
                    daec_date = DEDate(freq, val);
                case  DAEC.enums.frequency_t.freq_weekly_thu
                    if old_iris
                        daec_date = DEDate(freq, datetime(val*7, 'ConvertFrom', 'datenum'));
                    else
                        daec_date = DEDate(freq, ts.Start.datetime);
                    end
                case DAEC.enums.frequency_t.freq_daily
                    if old_iris
                        daec_date = DEDate(freq, datetime(val, 'ConvertFrom', 'datenum'));
                    else
                        daec_date = DEDate(freq, ts.Start.datetime);
                    end
                otherwise
                    daec_date = DEDate(DAEC.enums.frequency_t.freq_unit, val);
            end
        end

        function daec_date = daec_from_tse_date(m)
            % Convert a TimeSeriesEcon.m tse.MIT into a DEDate.
            %
            % tse.MIT and DEDate share the same integer encoding: the
            % frequency codes emitted by +tse/private/freq2int.m are exactly
            % DataEcon's frequency_t enum, and both store the date as the
            % same rata die / period-since-epoch integer (0001-01-01 => 1,
            % the Julia Dates.Date convention that libdaec's dates.c targets).
            % So the conversion is the identity on (frequency, value) -- no
            % libdaec date round-trip is required, and this works even when
            % the native library is not loaded.
            if ~isa(m, 'tse.MIT')
                error('DataEcon:BadType', 'daec_from_tse_date expects a tse.MIT.');
            end
            daec_date = DEDate(double(m.frequency), int64(m.value));
        end
    end

    methods (Static) % read helpers
        % Read `nelem` 32-bit floats from a library-owned buffer and widen them
        % to double. There is no library call that reads single-precision data,
        % so we retype the void pointer in matlab and let it do the copy.
        % NOTE: lib.pointer is a handle object, so this retypes val_ptr itself.
        % Every caller uses the value pointer exactly once, which is why that is
        % safe here - the library only guarantees it until the next call anyway.
        function vals = read_single_array(val_ptr, nelem)
            if ~isa(val_ptr, 'lib.pointer')
                error('DAEC:NotALibPointer', ...
                    ['expected a lib.pointer to retype as single precision, got %s. ' ...
                     'Reading 32-bit float data needs a pointer setdatatype can retype.'], ...
                    class(val_ptr));
            end
            setdatatype(val_ptr, 'singlePtr', nelem, 1);
            vals = double(val_ptr.Value);
        end

        % Read `nelem` elements of matlab class `cls` (int8, uint16, double, ...)
        % from a library-owned buffer. Retypes val_ptr, like read_single_array.
        function vals = read_typed_array(val_ptr, cls, nelem)
            if ~isa(val_ptr, 'lib.pointer')
                error('DAEC:NotALibPointer', ...
                    'expected a lib.pointer to retype as %s, got %s.', cls, class(val_ptr));
            end
            setdatatype(val_ptr, [cls 'Ptr'], nelem, 1);
            vals = reshape(val_ptr.Value, [], 1);
        end

        % Read `nelem` floats of `elbytes` bytes each (2, 4 or 8) and widen them
        % to double. 2-byte floats are julia's Float16.
        function vals = read_float_array(val_ptr, nelem, elbytes)
            switch elbytes
                case 2
                    vals = DAEC.half_to_double(DAEC.read_typed_array(val_ptr, 'uint16', nelem));
                case 4
                    vals = DAEC.read_single_array(val_ptr, nelem);
                otherwise
                    vals = double(DAEC.read_typed_array(val_ptr, 'double', nelem));
            end
        end

        % Read `nelem` strings stored back to back, each in UTF-8 followed by a
        % zero byte, into a column string array. `nbytes` is the size of the
        % stored blob; pass [] when it isn't known (N-d arrays), and the buffer
        % is then walked a byte at a time up to the nelem-th zero byte, so
        % nothing past its end is read. Retypes val_ptr, like read_single_array.
        function vals = read_strings(val_ptr, nelem, nbytes)
            vals = strings(nelem, 1);
            if nelem == 0
                return
            end
            if ~isa(val_ptr, 'lib.pointer')
                error('DAEC:NotALibPointer', ...
                    'expected a lib.pointer to read strings from, got %s.', class(val_ptr));
            end
            if isempty(nbytes)
                bytes = DAEC.scan_strings(val_ptr, nelem);
            else
                bytes = DAEC.read_typed_array(val_ptr, 'uint8', double(nbytes));
            end
            bytes = reshape(uint8(bytes), 1, []);
            stops = find(bytes == 0);
            if numel(stops) ~= nelem || stops(end) ~= numel(bytes)
                error('DAEC:BadStrings', ...
                    'expected %d zero-terminated strings in %d bytes', nelem, numel(bytes));
            end
            start = 1;
            for k = 1:nelem
                vals(k) = string(native2unicode(bytes(start:stops(k)-1), 'UTF-8'));
                start = stops(k) + 1;
            end
        end

        function bytes = scan_strings(val_ptr, nelem)
            p = val_ptr;
            if strcmp(p.DataType, 'voidPtrPtr')
                % de_load_ndtseries_value hands back the data address
                % through a pointer to a pointer
                p = p.Value;
            end
            setdatatype(p, 'uint8Ptr', 1, 1);
            bytes = zeros(1, 64, 'uint8');
            n = 0;
            found = 0;
            while found < nelem
                q = p + n;   % pointer arithmetic: the n-th byte
                b = uint8(q.Value);
                n = n + 1;
                if n > numel(bytes)
                    bytes(2 * numel(bytes)) = 0;   % grow
                end
                bytes(n) = b;
                if b == 0
                    found = found + 1;
                end
            end
            bytes = bytes(1:n);
        end

        % IEEE 754 half-precision (julia's Float16) bit patterns to double.
        %
        % matlab has no built-in half type (`half` needs a toolbox), so the 2-byte
        % values are read as uint16 bit patterns and decoded here. A half is
        %
        %   bit 15      sign s
        %   bits 14-10  exponent e, biased by 15 (0 to 31)
        %   bits 9-0    fraction m (0 to 1023)
        %
        % and its value depends on e:
        %
        %   e = 1..30   normal:     (-1)^s * (1 + m/1024) * 2^(e-15)
        %   e = 0       subnormal:  (-1)^s * (m/1024) * 2^-14 = (-1)^s * m * 2^-24
        %               (m = 0 is zero, kept signed so -0 stays -0)
        %   e = 31      Inf when m = 0, NaN otherwise
        %
        % Every half is exactly representable as a double, so the result is exact.
        % The bits are pulled apart with plain arithmetic on doubles rather than
        % bitshift/bitand so it works on any numeric input and in Octave.
        function vals = half_to_double(h)
            h = double(h);
            sgn = 1 - 2 * (h >= 32768);     % bit 15: +1 or -1
            e = mod(floor(h / 1024), 32);   % bits 14-10
            m = mod(h, 1024);               % bits 9-0
            % assume normal, then overwrite the subnormal and special cases
            vals = sgn .* (1 + m / 1024) .* 2 .^ (e - 15);
            sub = e == 0;
            vals(sub) = sgn(sub) .* m(sub) * 2^-24;
            special = e == 31;
            vals(special & m == 0) = sgn(special & m == 0) * Inf;
            % a NaN's sign and payload bits are dropped; every NaN reads as NaN
            vals(special & m ~= 0) = NaN;
        end

        % Work out how many bytes each stored element occupies. `fallback` is used
        % when nbytes is unknown, and the result must be one of `allowed`.
        function elbytes = element_bytes(nbytes, nelem, fallback, allowed, what)
            if isempty(nbytes) || nelem <= 0
                elbytes = fallback;
                return
            end
            elbytes = double(nbytes) / double(nelem);
            if ~ismember(elbytes, allowed)
                error('DAEC:BadElementSize', ...
                    'unexpected %s element size: %g bytes (%g bytes over %g elements)', ...
                    what, elbytes, double(nbytes), double(nelem));
            end
        end

        % nbytes is the size of the stored blob. It is the only way to tell a
        % 32-bit float from a 64-bit one, since both are stored as type_float.
        % Pass [] when it isn't available, in which case 64-bit is assumed.
        function data = extract_array_data(val_ptr, eltype, data_shape, nbytes)
            numel = prod(data_shape);
            if nargin < 4
                nbytes = [];
            end
            switch eltype
                case DAEC.enums.type_t.type_float
                    elbytes = DAEC.element_bytes(nbytes, numel, 8, [4 8], 'float');
                    if elbytes == 4
                        % read_single_array returns a flat column, so always reshape
                        data = reshape(DAEC.read_single_array(val_ptr, numel), data_shape);
                    else
                        data = zeros(data_shape, 'double');
                        data_ptr = libpointer('doublePtr', data);
                        [~, data] = DAEC.call('get_double_array_from_voidptr', val_ptr, numel, data_ptr);
                        data = double(data);
                        if length(data_shape) > 2
                            data = reshape(data, data_shape);
                        end
                    end
                case DAEC.enums.type_t.type_signed
                    data = zeros(data_shape, 'int64');
                    data_ptr = libpointer('int64Ptr', data);
                    [~, data] = DAEC.call('get_int64_array_from_voidptr', val_ptr, numel, data_ptr);
                    data = int64(data);
                case DAEC.enums.type_t.type_date
                    data = zeros(data_shape, 'int64');
                    data_ptr = libpointer('int64Ptr', data);
                    [~, data] = DAEC.call('get_int64_array_from_voidptr', val_ptr, numel, data_ptr);
                    data = int64(data);
                case DAEC.enums.type_t.type_unsigned
                    data = zeros(data_shape, 'uint64');
                    data_ptr = libpointer('uint64Ptr', data);
                    [~, data] = DAEC.call('get_uint64_array_from_voidptr', val_ptr, numel, data_ptr);
                    data = uint64(data);
                case DAEC.enums.type_t.type_string
                    data = reshape(DAEC.read_strings(val_ptr, numel, nbytes), data_shape);
                case DAEC.enums.type_t.type_complex
                    % a complex element is two floats, so 8 bytes when single
                    % precision and 16 when double
                    elbytes = DAEC.element_bytes(nbytes, numel, 16, [8 16], 'complex');
                    adjusted_data_shape = data_shape;
                    adjusted_data_shape(end) = data_shape(end)*2;
                    if elbytes == 8
                        parted_data = reshape(DAEC.read_single_array(val_ptr, numel*2), adjusted_data_shape);
                    else
                        parted_data = zeros(adjusted_data_shape, 'double');
                        data_ptr = libpointer('doublePtr', parted_data);
                        [~, parted_data] = DAEC.call('get_double_array_from_voidptr', val_ptr, numel*2, data_ptr);
                        parted_data = double(parted_data);
                        if length(data_shape) > 2
                            parted_data = reshape(parted_data, adjusted_data_shape);
                        end
                    end
                    real_idx = repmat({':'}, 1, length(data_shape));
                    imag_idx = repmat({':'}, 1, length(data_shape));
                    real_idx{end} = 1:data_shape(end); 
                    imag_idx{end} = (data_shape(end)+1):(data_shape(end) * 2); 
                    data = complex(parted_data(real_idx{:}), parted_data(imag_idx{:}));
                otherwise
                    error(sprintf('unsupported array type %s', eltype))
            end
        end

        function colnames = unpack_column_names(names, ncols)
            
            colnames = {};
            
            if isempty(names) || ncols == 0
                return;
            end
            
            % Split on newline characters (Julia convention)
            if contains(names, char(10))
                colnames = strsplit(names, char(10), 'CollapseDelimiters', false);
            else
                colnames = {names};
            end                
        end

        function data = to_date_array(data, elfreq, data_shape)
            % Preallocate DEDate array with same shape as data
            date_array(numel(data)) = DEDate();
            date_array = reshape(date_array, data_shape);

            % Populate with DEDate objects using vectorized approach
            for i = 1:numel(data)
                date_array(i) = DEDate(elfreq, data(i));
            end

            data = date_array;
        end

        function iris_series = make_iris_series(axes, data, attr, name)
            make_tseries = true;
            if isfield(attr, 'iris_type') && attr.iris_type == 'S'
                make_tseries = false;
            end
            if numel(axes) == 1
                iris_freq = DAEC.enums.frequency_convert.to_iris(axes.frequency);
                start_date = DAEC.iris_date(iris_freq, axes, name);
                end_date = start_date + (axes.length - 1);
                if make_tseries
                    if end_date >= start_date
                        iris_series = tseries(start_date:end_date, Inf);
                        iris_series.data = data;
                    else % some series have no data
                        iris_series = tseries(start_date:end_date, data);
                    end
                    if isfield(attr, 'Comment')
                        if isa(attr.Comment, 'char')
                            iris_series.Comment = {attr.Comment};
                        else
                            iris_series.Comment = attr.Comment;
                        end
                    end
                else
                    iris_series = Series(start_date:end_date, data);
                    for f = fieldnames(attr)'
                        if strcmp(f{1}, 'Comment') == 1
                            if isa(attr.Comment, 'char')
                                iris_series.Comment = {attr.Comment};
                            else
                                iris_series.Comment = attr.Comment;
                            end
                        else
                            iris_series.UserData.(f{1}) = attr.(f{1});
                        end
                    end
                end
                
            else
                iris_freq = DAEC.enums.frequency_convert.to_iris(axes(1).frequency);
                start_date = DAEC.iris_date(iris_freq, axes(1), name);
                end_date = start_date + (axes(1).length - 1);
                if make_tseries
                    if end_date >= start_date
                        iris_series = tseries(start_date:end_date, Inf);
                        iris_series.data = data;
                    else % some series have no data
                        iris_series = tseries(start_date:end_date, data);
                    end
                    iris_series.Comment = axes(2).names;
                else
                    iris_series = Series(start_date:end_date, data);
                    for f = fieldnames(attr)'
                        if strcmp(f{1}, 'Comment') == 1
                            if isa(attr.Comment, 'char')
                                iris_series.Comment = {attr.Comment};
                            else
                                iris_series.Comment = attr.Comment;
                            end
                        elseif strcmp(f{1}, 'iris_colnames_field')
                            iris_series.UserData.(attr.(f{1})) = axes(2).names;
                        else
                            iris_series.UserData.(f{1}) = attr.(f{1});
                        end
                    end 
                end
            end
        end

        function tse_series = make_tse_series(axes, data)
            % Build a TimeSeriesEcon.m series from DataEcon axes + data.
            %
            % 1 range axis        -> tse.TSeries
            % range x names axes  -> tse.MVTSeries (column names from axis 2)
            %
            % Inverse of DEFile.store_tseseries / store_tsemvseries; used by
            % DEFile read when 'read_to_tse' is set.  The start MIT is built
            % directly from the axis frequency/first (identity encoding; see
            % DAEC.tse_date).  Requires the +tse package on the MATLAB path.
            if numel(axes) == 1
                start = tse.MIT(int32(axes(1).frequency), int64(axes(1).first));
                tse_series = tse.TSeries(start, data(:));
            elseif numel(axes) == 2
                start = tse.MIT(int32(axes(1).frequency), int64(axes(1).first));
                tse_series = tse.MVTSeries(start, axes(2).names, data);
            else
                error('DataEcon:BadNumAxes', ...
                    'make_tse_series supports only 1-D (TSeries) or 2-D (MVTSeries) series.');
            end
        end

        function iris_date_obj = iris_date(iris_freq, axis, name)
            daec_start = axis.first;
            switch iris_freq
                case 1 % yearly
                    iris_date_obj = yy(daec_start);
                case 2 % halfyearly
                    mod = rem(daec_start, 2);
                    iris_date_obj = hh((daec_start-mod)/2, mod+1);
                case 4 % quarterly
                    mod = rem(daec_start, 4);
                    iris_date_obj = qq((daec_start-mod)/4, mod+1);
                case 12 % monthly
                    mod = rem(daec_start, 12);
                    iris_date_obj = mm((daec_start-mod)/12, mod+1);
                case 52 % weekly
                    year_ptr = libpointer('int32Ptr', 0);
                    month_ptr = libpointer('uint32Ptr', 0);
                    day_ptr = libpointer('uint32Ptr', 0);
                    [year, month, day] = DAEC.check_call('de_unpack_calendar_date', axis.frequency, axis.first, year_ptr, month_ptr, day_ptr);
                    iris_date_obj = ww(double(year), double(month), double(day));
                case 365 % daily
                    year_ptr = libpointer('int32Ptr', 0);
                    month_ptr = libpointer('uint32Ptr', 0);
                    day_ptr = libpointer('uint32Ptr', 0);
                    [year, month, day] = DAEC.check_call('de_unpack_calendar_date', axis.frequency, axis.first, year_ptr, month_ptr, day_ptr);
                    iris_date_obj = dd(double(year), double(month), double(day));
                otherwise
                    if axis.frequency == DAEC.enums.frequency_t.freq_unit
                        % freq_unit carries no calendar meaning, so unit
                        % indexing is its accurate representation rather
                        % than a guess - no opt-in needed.
                        iris_date_obj = daec_start;
                    elseif strcmp(DAEC.iris_unsupported_freq(), 'unit')
                        % Opt-in: index by unit rather than refusing. The
                        % dates this produces are not the series' real dates,
                        % so only enable it where that is acceptable.
                        iris_date_obj = daec_start;
                    elseif strcmp(DAEC.iris_unsupported_freq(), 'warn')
                        % Opt-in: use unit frequency, but warn the user.
                        iris_date_obj = daec_start;
                        bt = warning('off', 'backtrace');
                        warning('DataEcon:NoIrisFreq', ...
                            'No IRIS conversion available for frequency %s. Using unit frequency for series %s.', ...
                            string(axis.frequency), name);
                        warning(bt);   % restore the caller's backtrace setting
                    else
                        error('DataEcon:NoIrisFreq', ...
                            ['No IRIS conversion available for frequency %s for series %s. ' ...
                             'Pass iris_unsupported_freq="unit" (or "warn") to ' ...
                             'DAEC.load to index such frequencies by unit instead.'], ...
                            string(axis.frequency), name);
                    end
            end
        end

        function m = tse_date(d)
            % Convert a DEDate into a TimeSeriesEcon.m tse.MIT.
            %
            % Inverse of daec_from_tse_date; see that method for why the
            % mapping is the identity on (frequency, value).  Requires the
            % +tse package on the MATLAB path (as make_iris_series requires
            % the IRIS toolbox), but does not need libdaec loaded.
            if ~isa(d, 'DEDate')
                error('DataEcon:BadType', 'tse_date expects a DEDate.');
            end
            m = tse.MIT(int32(d.frequency), int64(d.value));
        end

    end



end