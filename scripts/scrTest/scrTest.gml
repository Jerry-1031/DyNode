function __test_misc() {

    var _a = { bruh: "bruh" };
    var _b = new sNoteProp();

    if(variable_struct_exists(_a, "copy"))
        show_debug_message("What?");
    if(!variable_struct_exists(_b, "copy"))
        show_debug_message("Bad judging statements.");
    
    // Test regex

    // Basic test helper (regex_match does full-string match)
    var __assert_match = function(_str, _pattern, _expected, _label) {
        var _ok = regex_match(_str, _pattern);
        if(_ok == _expected)
            show_debug_message($"[REGEX][PASS] {_label} | str='{_str}' pattern='{_pattern}' => {string(_ok)}");
        else
            show_debug_message($"[REGEX][FAIL] {_label} | str='{_str}' pattern='{_pattern}' => {string(_ok)} (expected {string(_expected)})");
    };

    // regex_match_ext returns capture array: [0] is full match, then capture groups in order.
    var __assert_match_ext = function(_str, _pattern, _expected, _label) {
        // Basic array equality for debug-style tests.
        // Uses strict length+element checks to keep failures actionable.
        var __arrays_equal = function(_a, _b) {
            if(!is_array(_a) || !is_array(_b)) return false;

            var _len = array_length(_a);
            if(_len != array_length(_b)) return false;

            for(var i = 0; i < _len; i++) {
                if(_a[i] != _b[i]) return false;
            }

            return true;
        };

        var _got = regex_match_ext(_str, _pattern);
        var _ok = __arrays_equal(_got, _expected);
        if(_ok)
            show_debug_message($"[REGEX_EXT][PASS] {_label} | str='{_str}' pattern='{_pattern}' => {json_stringify(_got)}");
        else
            show_debug_message($"[REGEX_EXT][FAIL] {_label} | str='{_str}' pattern='{_pattern}' => {json_stringify(_got)} (expected {json_stringify(_expected)})");
    };

    show_debug_message("=====TEST REGEX_MATCH======");

    // 1) Digits (must match whole string)
    __assert_match("abc123", "^\\d+$", false, "digits only (reject mixed)");
    __assert_match("123", "^\\d+$", true, "digits only");
    __assert_match("abcdef", "^\\d+$", false, "digits only (reject non-digits)");

    // 2) Exact match
    __assert_match("hello", "hello", true, "exact match");
    __assert_match(" hello ", "hello", false, "exact match (whitespace)");

    // 3) Email-ish
    __assert_match("test.user_01@example.com", "^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$", true, "email-ish");
    __assert_match("not-an-email", "^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$", false, "email-ish invalid");

    // 4) Alternation / groups
    __assert_match("cat", "^(cat|dog)$", true, "alternation hit");
    __assert_match("cow", "^(cat|dog)$", false, "alternation miss");

    // 5) Escapes: literal dot
    __assert_match("v1.2.3", "v\\d+\\.\\d+\\.\\d+", true, "semantic version");

    show_debug_message("=====TEST REGEX_MATCH_EXT======");

    // 1) No capture groups => only full match at index 0
    __assert_match_ext("123", "^\\d+$", ["123"], "digits only => full match only");

    // 2) Multiple capture groups
    __assert_match_ext("abc123", "^(abc)(\\d+)$", ["abc123", "abc", "123"], "captures: prefix + digits");

    // 3) Optional capture group (unmatched groups become empty strings)
    __assert_match_ext("abc", "^(abc)(\\d+)?$", ["abc", "abc", ""], "optional capture group");

    // 4) Alternation capture
    __assert_match_ext("dog", "^(cat|dog)$", ["dog", "dog"], "alternation capture");

    // 5) Escapes + 3 capture groups
    __assert_match_ext("v1.2.3", "^(v\\d+)\\.(\\d+)\\.(\\d+)$", ["v1.2.3", "v1", "2", "3"], "semantic version captures");

    // 6) Full-string match behavior (regex_search would match here, but regex_match_ext should not)
    __assert_match_ext("xx123yy", "\\d+", [], "reject partial matches");
    __assert_match_ext("abc", "^\\d+$", [], "reject non-match");
}

function __test_expr() {
    show_debug_message("=====TEST EXPR======");

    var __assert_expr_real = function(_expr, _expected, _label, _eps = 0.000001) {
        try {
            expr_init();
            var _res = expr_eval(_expr);
            var _got = is_struct(_res) ? _res.get_value() : _res;
            var _ok = abs(_got - _expected) <= _eps;
            if(_ok)
                show_debug_message($"[EXPR][PASS] {_label} | expr='{_expr}' => {string(_got)}");
            else
                show_debug_message($"[EXPR][FAIL] {_label} | expr='{_expr}' => {string(_got)} (expected {string(_expected)})");
        } catch(e) {
            show_debug_message($"[EXPR][FAIL] {_label} | expr='{_expr}' threw: {string(e)}");
        }
    };

    var __assert_expr_with_var = function(_expr, _var_name, _var_value, _expected, _label, _eps = 0.000001) {
        try {
            expr_init();
            expr_set_var(_var_name, _var_value);
            var _res = expr_eval(_expr);
            var _got = is_struct(_res) ? _res.get_value() : _res;
            var _ok = abs(_got - _expected) <= _eps;
            if(_ok)
                show_debug_message($"[EXPR][PASS] {_label} | expr='{_expr}' => {string(_got)}");
            else
                show_debug_message($"[EXPR][FAIL] {_label} | expr='{_expr}' => {string(_got)} (expected {string(_expected)})");
        } catch(e) {
            show_debug_message($"[EXPR][FAIL] {_label} | expr='{_expr}' threw: {string(e)}");
        }
    };

    var __assert_expr_in_range = function(_expr, _min, _max, _label, _samples = 8) {
        var _ok = true;
        var _last = 0;
        try {
            expr_init();
            for(var _i = 0; _i < _samples; _i++) {
                var _res = expr_eval(_expr);
                _last = is_struct(_res) ? _res.get_value() : _res;
                if(_last < _min || _last > _max) {
                    _ok = false;
                    break;
                }
            }
            if(_ok)
                show_debug_message($"[EXPR][PASS] {_label} | expr='{_expr}' in [{string(_min)}, {string(_max)}]");
            else
                show_debug_message($"[EXPR][FAIL] {_label} | expr='{_expr}' => {string(_last)} out of [{string(_min)}, {string(_max)}]");
        } catch(e) {
            show_debug_message($"[EXPR][FAIL] {_label} | expr='{_expr}' threw: {string(e)}");
        }
    };

    var __assert_expr_in_range_with_var = function(_expr, _var_name, _var_value, _min, _max, _label, _samples = 8) {
        var _ok = true;
        var _last = 0;
        try {
            expr_init();
            expr_set_var(_var_name, _var_value);
            for(var _i = 0; _i < _samples; _i++) {
                var _res = expr_eval(_expr);
                _last = is_struct(_res) ? _res.get_value() : _res;
                if(_last < _min || _last > _max) {
                    _ok = false;
                    break;
                }
            }
            if(_ok)
                show_debug_message($"[EXPR][PASS] {_label} | expr='{_expr}' in [{string(_min)}, {string(_max)}]");
            else
                show_debug_message($"[EXPR][FAIL] {_label} | expr='{_expr}' => {string(_last)} out of [{string(_min)}, {string(_max)}]");
        } catch(e) {
            show_debug_message($"[EXPR][FAIL] {_label} | expr='{_expr}' threw: {string(e)}");
        }
    };

    // Basic function calls
    __assert_expr_real("pow(2, 3)", 8, "pow basic");
    __assert_expr_real("sin(0)", 0, "sin basic");
    __assert_expr_real("cos(0)", 1, "cos basic");
    __assert_expr_real("exp(0)", 1, "exp basic");
    __assert_expr_real("step(0.5, 0.4)", 0, "step below edge");
    __assert_expr_real("step(0.5, 0.6)", 1, "step above edge");
    __assert_expr_real("clamp(5, 0, 3)", 3, "clamp upper bound");
    __assert_expr_in_range("rand(10)", 0, 10, "rand range [0, x]");
    __assert_expr_in_range("randr(-2, 3)", -2, 3, "rand_range range [l, r]");

    // Function calls combined with operators
    __assert_expr_real("pow(2,3)+cos(0)", 9, "function + operator");
    __assert_expr_real("pow(2, sin(0)+3)", 8, "nested function in args");
    __assert_expr_real("clamp(pow(2,5)-10, 0, 10)", 10, "nested + clamp");
    __assert_expr_real("step(0.5, sin(0)+0.6)", 1, "step with expression input");
    __assert_expr_real("exp(1) * exp(1)", exp(2), "exp multiplication identity", 0.00001);

    // Function calls with variables
    __assert_expr_with_var("pow(time, 2)", "time", 4, 16, "pow with variable");
    __assert_expr_with_var("sin(time)+cos(0)", "time", 0, 1, "sin with variable");
    __assert_expr_with_var("clamp(pow(time, 2)-10, 0, 5)", "time", 4, 5, "clamp+pow with variable");
    __assert_expr_with_var("step(0.5, cos(time))", "time", 0, 1, "step+cos with variable");
    __assert_expr_with_var("exp(time) + pow(time, 2)", "time", 1, exp(1) + 1, "exp+pow with variable", 0.00001);
    __assert_expr_in_range_with_var("randr(-time, time)", "time", 2, -2, 2, "rand_range with variable");

}

function __test_lua_gm_deep_io(
    _number,
    _text,
    _boolean,
    _undefined,
    _array,
    _struct
) {
    var _inputValid = _number == 2.25
        && _text == "input"
        && is_bool(_boolean)
        && _boolean
        && is_undefined(_undefined)
        && is_array(_array)
        && array_length(_array) == 4
        && _array[0] == 1
        && is_bool(_array[1])
        && !_array[1]
        && is_undefined(_array[2])
        && _array[3] == "tail"
        && is_struct(_struct)
        && is_struct(_struct.nested)
        && is_bool(_struct.nested.flag)
        && !_struct.nested.flag
        && is_array(_struct.nested.values)
        && _struct.nested.values[0] == 3
        && _struct.nested.values[1] == 4;

    return {
        inputValid: _inputValid,
        output: [
            _number + 0.75,
            string_upper(_text),
            !_boolean,
            undefined,
            {
                array: _array,
                struct: _struct
            }
        ]
    };
}

function __test_lua_gm_recursive_step(_depth, _value) {
    return {
        depth: _depth,
        fromGml: true,
        value: _value
    };
}

function __test_lua_gm_no_args() {
    return [];
}

function __test_lua() {
    var __assert_lua = function(_condition, _label, _value = undefined) {
        if(_condition) {
            show_debug_message($"[LUA][PASS] {_label}");
        } else {
            show_debug_message(
                $"[LUA][FAIL] {_label} | got {json_stringify(_value)}"
            );
        }
    };
    var __lua_succeeded = function(_response) {
        return is_struct(_response)
            && _response[$ "state"] == "dead"
            && !variable_struct_exists(_response, "error");
    };
    /// @returns {Any}
    var __lua_result = function(_response) {
        if(variable_struct_exists(_response, "result")) {
            return _response[$ "result"];
        }
        return undefined;
    };

    show_debug_message("=====TEST LUA======");

    try {
        var _deepResponse = lua_run_script(
            "return {"
            + "number = 1.5, "
            + "text = 'ok', "
            + "boolean = true, "
            + "array = {1, false, 3}, "
            + "nested = {value = 'deep'}"
            + "}"
        );
        var _result = __lua_result(_deepResponse);
        __assert_lua(
            __lua_succeeded(_deepResponse)
            && is_struct(_result)
            && _result.number == 1.5
            && _result.text == "ok"
            && is_bool(_result.boolean)
            && _result.boolean
            && is_array(_result.array)
            && array_length(_result.array) == 3
            && _result.array[0] == 1
            && is_bool(_result.array[1])
            && !_result.array[1]
            && _result.array[2] == 3
            && is_struct(_result.nested)
            && _result.nested.value == "deep",
            "deep JSON value conversion",
            _result
        );
    } catch(e) {
        __assert_lua(false, "deep JSON value conversion", string(e));
    }

    try {
        var _nilResponse = lua_run_script("return nil");
        var _undefinedResult = __lua_result(_nilResponse);
        __assert_lua(
            __lua_succeeded(_nilResponse)
            && is_undefined(_undefinedResult),
            "nil maps to undefined",
            _nilResponse
        );
    } catch(e) {
        __assert_lua(false, "nil maps to undefined", string(e));
    }

    try {
        var _sparseResponse = lua_run_script(
            "return {[1] = true, [3] = 'tail'}"
        );
        var _sparseArray = __lua_result(_sparseResponse);
        __assert_lua(
            __lua_succeeded(_sparseResponse)
            && is_array(_sparseArray)
            && array_length(_sparseArray) == 3
            && _sparseArray[0]
            && is_undefined(_sparseArray[1])
            && _sparseArray[2] == "tail",
            "sparse Lua table maps to JSON array",
            _sparseArray
        );
    } catch(e) {
        __assert_lua(
            false,
            "sparse Lua table maps to JSON array",
            string(e)
        );
    }

    var _mixedResponse = lua_run_script(
        "return {[1] = 'array', named = 'struct'}"
    );
    var _mixedTableFailed = is_struct(_mixedResponse)
        && _mixedResponse[$ "state"] == "error"
        && variable_struct_exists(_mixedResponse, "error")
        && string_pos(
            "arrays or structs",
            string(_mixedResponse[$ "error"])
        ) > 0;
    __assert_lua(
        _mixedTableFailed,
        "mixed Lua table is rejected",
        _mixedResponse
    );

    try {
        var _deepIoResponse = lua_run_script(
            "return dynode.gm.exec("
            + "'__test_lua_gm_deep_io', "
            + "2.25, "
            + "'input', "
            + "true, "
            + "nil, "
            + "{1, false, nil, 'tail'}, "
            + "{nested = {flag = false, values = {3, 4}}}"
            + ")"
        );
        var _deepIo = __lua_result(_deepIoResponse);
        __assert_lua(
            __lua_succeeded(_deepIoResponse)
            && is_struct(_deepIo)
            && _deepIo.inputValid
            && is_array(_deepIo.output)
            && array_length(_deepIo.output) == 5
            && _deepIo.output[0] == 3
            && _deepIo.output[1] == "INPUT"
            && is_bool(_deepIo.output[2])
            && !_deepIo.output[2]
            && is_undefined(_deepIo.output[3])
            && is_struct(_deepIo.output[4])
            && is_array(_deepIo.output[4].array)
            && is_undefined(_deepIo.output[4].array[2])
            && is_struct(_deepIo.output[4].struct)
            && _deepIo.output[4].struct.nested.values[1] == 4,
            "dynode.gm.exec deep input and output",
            _deepIo
        );
    } catch(e) {
        __assert_lua(
            false,
            "dynode.gm.exec deep input and output",
            string(e)
        );
    }

    try {
        var _recursiveResponse = lua_run_script(
            "local function recurse(depth, value) "
            + "    if depth == 0 then return value end "
            + "    local nextValue = dynode.gm.exec("
            + "        '__test_lua_gm_recursive_step', depth, value"
            + "    ) "
            + "    return recurse(depth - 1, nextValue) "
            + "end "
            + "return recurse("
            + "    4, "
            + "    {origin = 'lua', chain = {true, nil, 'tail'}}"
            + ")"
        );
        var _recursiveResult = __lua_result(_recursiveResponse);
        __assert_lua(
            __lua_succeeded(_recursiveResponse)
            && is_struct(_recursiveResult)
            && _recursiveResult.depth == 1
            && _recursiveResult.fromGml
            && _recursiveResult.value.depth == 2
            && _recursiveResult.value.fromGml
            && _recursiveResult.value.value.depth == 3
            && _recursiveResult.value.value.fromGml
            && _recursiveResult.value.value.value.depth == 4
            && _recursiveResult.value.value.value.fromGml
            && _recursiveResult.value.value.value.value.origin == "lua"
            && is_array(
                _recursiveResult.value.value.value.value.chain
            )
            && is_undefined(
                _recursiveResult.value.value.value.value.chain[1]
            ),
            "recursive Lua and GML round trips",
            _recursiveResult
        );
    } catch(e) {
        __assert_lua(
            false,
            "recursive Lua and GML round trips",
            string(e)
        );
    }

    try {
        var _noArgsResponse = lua_run_script(
            "return dynode.gm.exec('__test_lua_gm_no_args')"
        );
        var _noArgsResult = __lua_result(_noArgsResponse);
        __assert_lua(
            __lua_succeeded(_noArgsResponse)
            && is_array(_noArgsResult)
            && array_length(_noArgsResult) == 0,
            "dynode.gm.exec supports zero arguments",
            _noArgsResult
        );
    } catch(e) {
        __assert_lua(
            false,
            "dynode.gm.exec supports zero arguments",
            string(e)
        );
    }

    var _editMode = editor_get_editmode();
    if(_editMode >= 0) {
        var _luaEditMode = max(1, _editMode);
        try {
            var _editModeResponse = lua_run_script(
                "return dynode.editor.set_editmode("
                + string(_luaEditMode)
                + ")"
            );
            var _executeResult = __lua_result(_editModeResponse);
            __assert_lua(
                __lua_succeeded(_editModeResponse)
                && is_undefined(_executeResult),
                "GM_EXECUTE coroutine returns undefined",
                _editModeResponse
            );
        } catch(e) {
            __assert_lua(
                false,
                "GM_EXECUTE coroutine returns undefined",
                string(e)
            );
        }
        if(_editMode != _luaEditMode) {
            editor_set_editmode(_editMode);
        }
    }
}


function __test_project_save_event_identity() {
    var accepted = project_save_event_matches({requestId: 17, status: 0}, 17)
        && project_save_event_matches({requestId: 17, status: -1}, 17);
    var staleRejected = !project_save_event_matches({requestId: 16, status: 0}, 17)
        && !project_save_event_matches({requestId: 16, status: -1}, 17)
        && !project_save_event_matches({requestId: 17, status: 0}, 0)
        && !project_save_event_matches({status: 0}, 17);
    if(!accepted || !staleRejected)
        throw "Project save completion identity regression";
}

function __test_timing_values() {
    if(!timing_point_values_valid(-100, 250.5, 3)
        || timing_point_values_valid(0, -500, 4)
        || timing_point_values_valid(0, 0, 4)
        || timing_point_values_valid(0, 500, 0)
        || timing_point_values_valid(0, 500, -1)
        || timing_point_values_valid(0, 500, 1.5)
        || timing_point_values_valid(0, 500, 4294967300))
        throw "Timing value validation regression";
}

/// @description Non-mutating console regression checks. Run after registering built-ins.
function __test_console_suggestions() {
    var _cases = [
        [".","dynaria"], ["/mcp st","status"], [".h wi","width"], [".w 1.","1.5"], [".p 2","2.5"],
        [".s 1 f","false"], [".snap ne","nearest"], [".dup ","2"], [".lin 8 sl","slide"],
        [".cub tap 8 -","-2"], [".crom hold ","8"], [".cos -2 ch","chain"], [".e wid=cl","clamp("],
        [".expr wid=wid*2;po","pos"], [".dynaria 17 25 14.5 giga midi s","side_density="],
        [".dynaria 17 25 14.5 enable_critic=f","enable_critic=false"],
        [".DYN 17 25 14.5 MI","midi"], [".dyn 17 25 14.5 STYLE=auto","style=AUTO"],
        [".DYnaria PRESET sh","show"], [".dynaria sp","span"], [".snap prev","previous"]
    ];
    for(var _i = 0; _i < array_length(_cases); _i++) {
        var _case = _cases[_i];
        if(!array_contains(console_suggest(_case[0]).items, _case[1])) throw "Missing completion for " + _case[0];
    }
    if(console_suggest(".w1.5").hint != ".width 1.5" || console_suggest(".lin8").hint != ".linear 8"
        || console_suggest(".e pos=wi").prefix != "wi" || array_length(console_suggest(".echo \"abc").items)
        || array_contains(console_suggest(".dynaria 17 25 14.5 midi ").items,"enable_midi="))
        throw "Unexpected completion";
    if(array_length(console_suggest(".snap ").items) != 3 || array_contains(console_suggest(".lin ").items, "chain")
        || console_suggest(".dyn").items[0] != "dynaria" || console_suggest(".side 1 true ").hint != ""
        || array_contains(console_suggest(".dyn 17 25 ").items, "difficulty=")
        || console_suggest(".expr st").details[$ "step("] != "step(edge, x)"
        || !is_undefined(global.console.find_command("purge").match_variant(1)))
        throw "Command grammar regression";
    if(console_suggest(".e wid=clamp(wid, ").hint != "clamp(x, min, max)"
        || console_suggest(".expr wid=clamp(wid, pow(2, ").hint != "pow(x, y)"
        || console_suggest(".e wid=clamp(wid, pow(2, 3), (").hint != "clamp(x, min, max)"
        || console_suggest(".e wid=clamp(wid, 0, 2); ").hint == "clamp(x, min, max)"
        || console_suggest(".e wid=irand(").hint != "irand(max)")
        throw "Expression function context regression";
    // A selection replaces only the range tokens, even with earlier generations.
    if(instance_exists(objMain)) {
        var _records = dynaria_history();
        try {
            objMain.dynariaRecords = [];
            var _empty = console_suggest(".dyn repeat giga ");
            if(array_length(_empty.items) || _empty.hint != "No successful generations in this chart.")
                throw "Repeat offered options with no generations";
            objMain.dynariaRecords = [{tag: "#1", label: "test", options: {difficulty: 15},
                model: "giga", added: 1, elapsed: 1}];
            var _bars = console_suggest(".dyn 17 25 ");
            var _span = console_suggest(".dyn span ");
            if(_span.hint != _bars.hint || !array_equals(_span.items, _bars.items)
                || console_suggest(".dyn sel ").hint != _bars.hint
                || array_contains(console_suggest(".dyn span g").items, "giga")
                || !array_contains(console_suggest(".dyn repeat g").items, "giga")
                || !array_contains(console_suggest(".dyn repeat #1 d").items, "difficulty=")
                || array_length(console_suggest(".dyn repeat @").items)
                || string_pos("difficulty=15.5", console_suggest(".dyn repeat #1 15.5").hint) == 0)
                throw "Only repeat can inherit generation settings";
        } finally {
            objMain.dynariaRecords = _records;
        }
    }
    var _args = dynaria_parse(["ms","100","500","14.5","giga","midi","side_density=0.825","confirm"], undefined);
    if(_args.fromMs != 100 || _args.toMs != 500 || !_args.confirmTiming || !_args.options.enable_midi
        || _args.options.side_density != 0.825) throw "Dynaria option parsing";
    var _bad = [["repeat","2"], ["repeat","15.5"], ["repeat","giga","14.5"], ["repeat","@intro"],
        ["17","25","giga","difficulty=14.5"]];
    for(var _i = 0; _i < array_length(_bad); _i++) {
        var _rejected = false;
        try { dynaria_parse(_bad[_i], _args); } catch(_e) { _rejected = true; }
        if(!_rejected) throw "Accepted ambiguous settings";
    }
    if(dynaria_parse(["repeat","difficulty=2"], _args).options.difficulty != 2
        || dynaria_parse(["17","25","difficulty=14.5"], undefined).options.difficulty != 14.5)
        throw "Explicit difficulty regression";
    var _again = dynaria_parse(["repeat","max_chord=2","difficulty=15.5"], _args, true);
    if(_again.options.difficulty != 15.5 || _args.options.difficulty != 14.5 || !_again.options.enable_midi
        || _again.options.side_density != 0.825 || _again.fromMs != 100 || _again.toMs != 500)
        throw "Numbered repeat must preserve range and unspecified options";
    if(!is_undefined(_again[$ "confirmTiming"]) || !is_undefined(_args.options[$ "max_chord"])
        || _again.options.max_chord != 2) throw "Dynaria repeat must copy settings without consent";
}

/// @description Exercise text changes without dispatching chart commands.
function __test_console_keyboard() {
    with(objConsole) {
        var _saved = commandHistory;
        commandHistory = [".width 2"];
        set_console_input(".");
        navigate_console(1);
        navigate_console(-1);
        if(inputBuffer != "." || suggestionIndex != 0) throw "Candidate navigation recalled history";
        set_console_input("/");
        navigate_console(-1);
        navigate_console(1);
        if(inputBuffer != "/" || !array_length(suggestion.items)) throw "Lost console leader";
        set_console_input(".width 1");
        commandFailed = true;
        navigate_console(-1);
        if(inputBuffer != ".width 2" || commandHistoryPointer != 0) throw "Hidden candidates intercepted history";
        set_console_input(".width 2");
        move_caret(1);
        suggestionIndex = array_get_index(suggestion.items, "position");
        accept_completion();
        if(inputBuffer != ".position 2") throw "Completion inserted a second command name";
        var _quick = quickCommand;
        set_console_input("/   ");
        submit_console(false);
        if(inputBuffer != "/" || array_length(commandHistory) != 1 || commandFailed) throw "Empty submission regression";
        quickCommand = _quick;
        commandHistory = _saved;
        console_replace(1, 1, "a", true);
        console_replace(2, 2, "b", true);
        console_restore(false);
        if(inputBuffer != "/") throw "Typing undo regression";
        set_console_input(".dynaria 17 25 14.5 midi");
        move_caret(argument_boundary(-1));
        suggestionIndex = array_get_index(suggestion.items, "giga");
        accept_completion();
        if(inputBuffer != ".dynaria 17 25 14.5 giga midi") throw "Completion ate next token";
        set_console_input(".dynaria 17 25 14.5 gi midi");
        move_caret(string_pos(" midi", inputBuffer) - 1);
        accept_completion();
        if(inputBuffer != ".dynaria 17 25 14.5 giga midi") throw "Middle completion regression";
        move_caret(argument_boundary(-1));
        move_caret(caret + 4, true);
        console_insert("base");
        if(inputBuffer != ".dynaria 17 25 14.5 base midi") throw "Replace selection regression";
        console_restore(false);
        if(inputBuffer != ".dynaria 17 25 14.5 giga midi" || caret == anchor) throw "Text undo regression";
        console_restore(true);
        if(inputBuffer != ".dynaria 17 25 14.5 base midi") throw "Text redo regression";
        set_console_input(".dynaria sel style=\"a b\"");
        move_caret(argument_boundary(-1));
        if(caret != 13) throw "Quoted argument boundary regression";
        set_console_input("");
    }
}

function test_at_start() {
    show_debug_message("=====DEBUG======")
    
    __test_misc();
    __test_expr();
    __test_lua();
    __test_project_save_event_identity();
    __test_timing_values();
    __test_console_suggestions();
    __test_console_keyboard();
}
