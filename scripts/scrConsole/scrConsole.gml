
#macro CONSOLE_MAX_LINE_LENGTH 200

function CommandVariant(reqArgs, optArgs, description = "") constructor {
    /// @type {Real} The number of required arguments.
    requiredArgs = reqArgs;
    /// @type {Real} Optional arguments count. Use -1 to indicate a variadic tail.
    optionalArgs = optArgs;
    self.description = description;

    if(optionalArgs != -1 && (optionalArgs < 0 || optionalArgs > 1)) {
        throw "Optional arguments must be 0, 1, or -1 (variadic).";
    }

    static get_args_count = function() {
        if(optionalArgs < 0) {
            return -1;
        }
        return requiredArgs + optionalArgs;
    }
}

/// @description The command signature class.
/// @param {String} fullCommand The full name of the command.
/// @param {Array<String>} aliases The aliases of the command.
function CommandSignature(fullCommand, aliases = []) constructor {

    command = fullCommand;
    self.aliases = aliases;
    
    /// @type {Array<Struct.CommandVariant>} The variants of the command.
    variants = [];
    maxRequiredArgsCount = 0;
    hasOptionalArgs = false;

    /// @description Execute the command with the given arguments and matched variant.
    /// @param {Array<String>} args The arguments provided.
    /// @param {Struct.CommandVariant} matchedVariant The matched variant based on the arguments.
    static execute = function(args, matchedVariant) {
        throw "Execute function not implemented for command '" + command + "'.";
    }

    /// @description Adds a new variant to the command signature.
    /// @param {Real} reqArgs The number of required arguments.
    /// @param {Real} optArgs The number of optional arguments. Use -1 to indicate a variadic tail.
    /// @param {String} description The description of the variant.
    static add_variant = function(reqArgs, optArgs, description = "") {
        if(optArgs != 0 && hasOptionalArgs && reqArgs < maxRequiredArgsCount) {
            throw "Cannot add variant with fewer required arguments after variants with optional arguments have been added.";
        }

        // Check duplication.
        for(var i=0, l=array_length(variants); i<l; i++) {
            var variant = variants[i];
            if(variant.requiredArgs == reqArgs && variant.optionalArgs == optArgs) {
                throw $"Variant with {reqArgs} required and {optArgs} optional arguments is already registered for command '{command}'.";
            }
            if(variant.optionalArgs > 0 && optArgs < 0) {
                throw $"Cannot add variadic variant when a variant with optional arguments is already registered for command '{command}'.";
            }
        }

        var variant = new CommandVariant(reqArgs, optArgs, description);
        maxRequiredArgsCount = max(maxRequiredArgsCount, reqArgs);
        hasOptionalArgs = hasOptionalArgs || (optArgs > 0);

        array_push(variants, variant);
    }

    static match_variant = function(argCount) {
        for(var i=0, l=array_length(variants); i<l; i++) {
            var variant = variants[i];

            if(variant.optionalArgs < 0) {
                if(argCount >= variant.requiredArgs) {
                    return variant;
                }
            }
            else if(argCount == variant.requiredArgs ||
                (argCount > variant.requiredArgs && argCount == variant.requiredArgs + variant.optionalArgs)) {
                return variant;
            }
        }
        return undefined;
    }

    static clear_variants = function() {
        variants = [];
        maxRequiredArgsCount = 0;
        hasOptionalArgs = false;
    }

    static add_alias = function(alias) {
        if(!array_contains(self.aliases, alias)) {
            array_push(self.aliases, alias);
        }
        else {
            throw "Alias '" + alias + "' is already registered for command '" + command + "'.";
        }
    }
}

function Console() constructor {

    /// @type {Struct.Console} The global console instance.
    global.console = self;

    /// @type {Array<Struct.CommandSignature>} Registered commands.
    commands = [];

    /// @type {Array<Struct>} Plain text and severity. Only the renderer adds formatting.
    messages = [];
    maxMessages = 1000;

    /// @param {String} command The command or alias to check.
    /// @returns {Boolean} Whether the command is registered.
    static has_command = function(command) {
        for(var i = 0; i < array_length(commands); i++) {
            var cmdSig = commands[i];
            if(cmdSig.command == command || array_contains(cmdSig.aliases, command)) {
                return true;
            }
        }
        return false;
    }

    /// @param {String} command The command or alias to find.
    /// @returns {Struct.CommandSignature|undefined} The found command signature or undefined if not found.
    static find_command = function(command) {
        for(var i = 0; i < array_length(commands); i++) {
            var cmdSig = commands[i];
            if(cmdSig.command == command || array_contains(cmdSig.aliases, command)) {
                return cmdSig;
            }
        }
        return undefined;
    }

    /// @param {Struct.CommandSignature} commandSignature The command to register.
    static register_command = function(commandSignature) {
        if(!is_struct(commandSignature)) {
            throw "Invalid command signature provided.";
        }
        if(has_command(commandSignature.command)) {
            throw "Command '" + commandSignature.command + "' is already registered.";
        }

        // Check aliases duplication.
        for(var i = 0; i < array_length(commandSignature.aliases); i++) {
            var alias = commandSignature.aliases[i];
            if(has_command(alias)) {
                throw "Alias '" + alias + "' is already registered by another command.";
            }
        }

        array_push(commands, commandSignature);
        show_debug_message($"Registered command '{commandSignature.command}'.");
    }

    /// @param {Struct.CommandSignature|String} command The command to unregister.
    static unregister_command = function(command) {
        var commandName = command;
        if(is_struct(command)) {
            commandName = command.command;
        }
        for(var i = 0; i < array_length(commands); i++) {
            var cmdSig = commands[i];
            // Only recognize by full command name for unregistration.
            if(cmdSig.command == commandName) {
                array_delete(commands, i, 1);
                return;
            }
        }
        throw "Command '" + commandName + "' is not registered.";
    }

    /// @description Splits a command line into tokens.
    ///
    /// Tokenization rules:
    /// - Whitespace (ASCII <= 32) separates tokens, except inside double quotes.
    /// - Double quotes are not included in output tokens.
    /// - Backslash starts an escape sequence.
    ///
    /// Supported escape sequences:
    /// - \" => "
    /// - \\ => \
    /// - \n  => newline
    /// - \t  => tab
    /// - \r  => carriage return
    /// - \  (space) => a literal space
    ///
    /// @param {String} commandLine The full command line.
    /// @returns {Array<String>} Tokens, including the command name at index 0.
    static command_line_split = function(commandLine) {
        if(!is_string(commandLine)) {
            throw "command_line_split: commandLine must be a string.";
        }

        commandLine = string_trim(commandLine);
        if(commandLine == "") {
            return [];
        }

        var tokens = [];
        var current = "";
        var tokenActive = false;
        var inQuotes = false;
        var escaped = false;

        var len = string_length(commandLine);
        for(var i = 1; i <= len; i++) {
            var ch = string_char_at(commandLine, i);

            if(escaped) {
                tokenActive = true;
                switch(ch) {
                    case "n": current += "\n"; break;
                    case "t": current += "\t"; break;
                    case "r": current += "\r"; break;
                    case "\\": current += "\\"; break;
                    case "\"": current += "\""; break;
                    case " ": current += " "; break;
                    default:
                        throw $"command_line_split: unknown escape sequence '\\{ch}' at position {string(i)}.";
                }
                escaped = false;
                continue;
            }

            if(ch == "\\") {
                escaped = true;
                tokenActive = true;
                continue;
            }

            if(ch == "\"") {
                inQuotes = !inQuotes;
                tokenActive = true;
                continue;
            }

            if(!inQuotes && ord(ch) <= 32) {
                if(tokenActive) {
                    array_push(tokens, current);
                    current = "";
                    tokenActive = false;
                }
                continue;
            }

            current += ch;
            tokenActive = true;
        }

        if(escaped) {
            throw "command_line_split: command line ends with a trailing escape character '\\'.";
        }
        if(inQuotes) {
            throw "command_line_split: unterminated double quote in command line.";
        }
        if(tokenActive) {
            array_push(tokens, current);
        }

        return tokens;
    }

    /// @description Tokenizes arguments from an already-split token array.
    ///
    /// Note: If more arguments are provided than `argCount`, the exceeding part will be
    /// merged into the last argument, separated by spaces.
    ///
    /// @param {Array<String>} tokens Tokens returned by `command_line_split()`.
    /// @param {Real} argCount The maximum number of arguments expected (excluding the command itself).
    /// @returns {Array<String>} Parsed arguments.
    static command_line_tokenize_from_tokens = function(tokens, argCount) {
        if(!is_array(tokens)) {
            throw "command_line_tokenize_from_tokens: tokens must be an array.";
        }
        if(!is_real(argCount)) {
            throw "command_line_tokenize_from_tokens: argCount must be a real number.";
        }

        argCount = floor(argCount);
        if(argCount < 0) {
            throw "command_line_tokenize_from_tokens: argCount must be >= 0.";
        }

        if(array_length(tokens) == 0) {
            return [];
        }

        var actualArgsCount = max(0, array_length(tokens) - 1);
        if(argCount == 0) {
            return [];
        }

        var args = [];

        if(actualArgsCount <= argCount) {
            for(var a = 1; a <= actualArgsCount; a++) {
                array_push(args, tokens[a]);
            }
            return args;
        }

        for(var a = 1; a <= argCount - 1; a++) {
            array_push(args, tokens[a]);
        }

        var mergedArg = tokens[argCount];
        for(var a = argCount + 1; a <= actualArgsCount; a++) {
            mergedArg += " " + tokens[a];
        }
        array_push(args, mergedArg);

        return args;
    }

    /// @description Tokenizes a command line into arguments.
    /// Supports:
    /// - Double-quoted strings (quotes are not included in output tokens)
    /// - Escape sequences (\" \\ \n \t \r and escaping a space)
    ///
    /// Note: If more arguments are provided than `argCount`, the exceeding part will be
    /// merged into the last argument, separated by spaces.
    ///
    /// @param {String} commandLine The full command line.
    /// @param {Real} argCount The maximum number of arguments expected (excluding the command itself).
    /// @returns {Array<String>} Parsed arguments.
    static command_line_tokenize = function(commandLine, argCount) {
        var tokens = command_line_split(commandLine);
        return command_line_tokenize_from_tokens(tokens, argCount);
    }

    /// @description Runs a command line.
    /// @param {String} commandLine The full command line to run.
    static run_command_line = function(commandLine) {
        commandError = false;
        try {
            var tokens = command_line_split(commandLine);
            if(array_length(tokens) == 0) {
                return -1;
            }

            var cmd = tokens[0];
            if(string_char_at(cmd, 1) == "." || string_char_at(cmd, 1) == "/") {
                cmd = string_copy(cmd, 2, string_length(cmd) - 1);
            }

            cmd = string_lower(cmd);
            var cmdSig = find_command(cmd);
            if(cmdSig == undefined) {
                var found = false;
                // Single argument variation.
                // Example: w2.5 or width2.5 to set width to 2.5 directly.
                if(array_length(tokens) == 1) {
                    var matches = console_short_match(cmd);
                    if(array_length(matches) == 3) {
                        cmdSig = find_command(matches[1]);
                        if(cmdSig != undefined) {
                            found = true;
                            tokens[0] = matches[1];
                            array_push(tokens, matches[2]);
                        }
                    }
                }
                
                if(!found) {
                    echo_warning("Command '" + cmd + "' not found.");
                    return -1;
                }
            }

            var actualArgsCount = max(0, array_length(tokens) - 1);
            // Only free text and expressions can consume unquoted spaces.
            var _freeText = cmdSig.command == "echo" || cmdSig.command == "expr";
            var cmdVariant = cmdSig.match_variant(_freeText ? min(1, actualArgsCount) : actualArgsCount);
            if(cmdVariant == undefined) {
                echo_warning("Invalid arguments. Use .help " + cmdSig.command + ".");
                return -1;
            }

            // For variadic variants, accept all provided args (no forced merging).
            // Only the free-text cases above can have more tokens than their matched signature.
            var argCountExpected = cmdVariant.optionalArgs < 0
                ? actualArgsCount
                : (cmdVariant.requiredArgs + cmdVariant.optionalArgs);

            var args = command_line_tokenize_from_tokens(tokens, argCountExpected);
            cmdSig.execute(args, cmdVariant);

            return commandError ? -1 : 0;
        }
        catch(e) {
            // Includes both parsing/tokenization errors and execution errors.
            echo_error("Error executing command line: " + string(e));
            return -1;
        }
    }

    static echo = function(message, _level = "info") {
        var newMessages = string_split(string(message), "\n");
        for(var i = 0; i < array_length(newMessages); i++) {
            var line = newMessages[i];
            // Split long lines.
            while(string_length(line) > CONSOLE_MAX_LINE_LENGTH) {
                var part = string_copy(line, 1, CONSOLE_MAX_LINE_LENGTH);
                array_push(messages, {text: part, level: _level});
                line = string_copy(line, CONSOLE_MAX_LINE_LENGTH + 1, string_length(line) - CONSOLE_MAX_LINE_LENGTH);
            }
            array_push(messages, {text: line, level: _level});
        }

        show_debug_message("[Console] " + string(message));

        if(array_length(messages) > maxMessages) {
            array_delete(messages, 0, array_length(messages) - maxMessages);
        }
    }

    static echo_error = function(message) {
        commandError = true;
        echo(message, "error");
    }

    static echo_warning = function(message) {
        commandError = true;
        echo(message, "warning");
    }

    static get_messages = function() {
        return array_map(messages, function(_entry, _index) { return _entry.text; });
    }

    static get_last_messages = function(offset, count) {
        var startIndex = max(0, array_length(messages) - count - offset);
        var result = [];
        array_copy(result, 0, messages, startIndex, min(count, array_length(messages) - startIndex));
        return result;
    }
}

new Console();

/// @param {Struct.CommandSignature} commandSignature The command to register.
function command_register(commandSignature) {
    global.console.register_command(commandSignature);
}

/// @param {Struct.CommandSignature|String} command The command to unregister.
function command_unregister(command) {
    global.console.unregister_command(command);
}

function command_init() {
    command_register_builtin_commands();
}

function console_init() {
    command_init();

    instance_create_depth(0, 0, 0, objConsole);
}

function console_run(commandLine) {
    return global.console.run_command_line(commandLine);
}

function console_echo(message) {
    global.console.echo(message);
}

function console_echo_error(message) {
    global.console.echo_error(message);
}

function console_echo_warning(message) {
    global.console.echo_warning(message);
}
/// @description Escape plain text once at the console's Scribble boundary.
function console_literal(_text) {
    return string_replace_all(_text, "[", "[[");
}

/// @description Keep aliases and newly registered commands discoverable in both prompts and help.
function console_names(_aliases) {
    var _names = [];
    var _short = [];
    for(var _i = 0; _i < array_length(global.console.commands); _i++) {
        var _sig = global.console.commands[_i];
        array_push(_names, _sig.command);
        if(_aliases) _short = array_concat(_short, _sig.aliases);
    }
    array_sort(_names, true);
    array_sort(_short, true);
    return array_concat(_names, _short);
}

/// @description Parse exactly the same single-argument shorthand in the prompt and executor.
function console_short_match(_word) {
    return regex_match_ext(_word, "^([a-zA-Z]+)([-+]?[0-9]*\\.?[0-9]+)$");
}

/// @description Suggest remaining curve argument groups in either order.
function console_curve_choices(_tokens, _out) {
    var _types = ["tap","slide","hold"];
    if(_out.prefix != "") array_push(_types, "chain","normal","note");
    var _divisions = ["4","8","12","16"];
    var _intervals = ["-2","-3","-4"];
    for(var _i = 1; _i < array_length(_tokens) - 1; _i++) {
        var _arg = _tokens[_i];
        if(command_arg_check_note_type(_arg, false)) _types = [];
        else if(regex_is_integer(_arg)) {
            if(real(_arg) > 0) _divisions = [];
            else if(real(_arg) < 0) _intervals = [];
        }
    }
    if(array_length(_types)) _out.hint = "(tap|slide|hold)  ";
    if(array_length(_divisions)) _out.hint += "<division>  ";
    if(array_length(_intervals)) _out.hint += "-<interval>";
    if(_out.hint != "") _out.hint = "Optional, any order: " + _out.hint;
    return array_concat(_types, _divisions, _intervals);
}

/// @description Complete just the trailing identifier. Do not evaluate the expression as it is typed.
function console_expr_choices(_tokens, _out) {
    var _word = _out.prefix;
    var _start = string_length(_word);
    while(_start > 0 && string_pos(string_char_at(_word, _start), "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_") > 0)
        _start--;
    _out.prefix = string_delete(_word, 1, _start);
    _out.spaced = false;
    _out.hint = "<expression>   e.g. wid=wid*2";
    static _signatures = ["pow(x, y)", "sin(x)", "cos(x)", "step(edge, x)", "clamp(x, min, max)",
        "exp(x)", "floor(x)", "ceil(x)", "round(x)", "rand(max)", "randr(min, max)", "irand(max)",
        "irandr(min, max)", "btt(bar)", "ttb(time)", "tabd(time, deltaBars)"];
    _out.details = {};
    for(var _i = 0; _i < array_length(_signatures); _i++) {
        var _sig = _signatures[_i];
        var _func = string_copy(_sig, 1, string_pos("(", _sig));
        _out.details[$ _func] = _sig;
    }
    // Skip balanced calls and grouping parentheses. Keep the nearest enclosing function.
    var _expr = string_join_ext(" ", _tokens, 1, array_length(_tokens) - 1);
    var _depth = 0;
    for(var _i = string_length(_expr); _i > 0; _i--) {
        var _ch = string_char_at(_expr, _i);
        if(_ch == ")") _depth++;
        if(_ch != "(") continue;
        if(_depth > 0) { _depth--; continue; }
        var _end = _i - 1;
        while(_end > 0 && string_ord_at(_expr, _end) <= 32) _end--;
        var _begin = _end;
        while(_begin > 0 && string_pos(string_char_at(_expr, _begin), "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_") > 0)
            _begin--;
        if(_begin == _end) continue;
        var _name = string_copy(_expr, _begin + 1, _end - _begin);
        var _signature = _out.details[$ _name + "("];
        if(!is_undefined(_signature)) {
            _out.hint = _signature;
            break;
        }
    }
    return ["wid","pos","time","side","bar","abar","len","htime","etime","index","bpm","meter","tptime","pi",
        "pow(","sin(","cos(","step(","clamp(","exp(","floor(","ceil(","round(","rand(","randr(","irand(","irandr(",
        "btt(","ttb(","tabd("];
}

/// @description Suggest examples for open numeric fields. These lists do not restrict accepted values.
function console_arguments(_cmd, _tokens, _out) {
    var _at = array_length(_tokens) - 1;
    switch(_cmd.command) {
        case "dynaria": return dynaria_suggest(_tokens, _out);
        case "mcp":
            _out.details = {status: "Show sharing status and session ID", start: "Allow one client to read and edit this chart", stop: "Revoke access to this chart"};
            return _at == 1 ? ["status","start","stop"] : [];
        case "expr": return console_expr_choices(_tokens, _out);
        case "linear": case "cosine": case "cubic": case "catrom":
            return console_curve_choices(_tokens, _out);
        case "side":
            if(_at == 2) {
                _out.hint = "Keep visual width?";
                return ["true","false","1","0"];
            }
            if(_at != 1) return [];
            _out.hint = "(0|1|2)   front, left, right";
            return _at == 1 ? ["0","1","2"] : [];
        case "echo": _out.hint = "<text>"; return [];
    }
    if(_at != 1) return [];
    switch(_cmd.command) {
        case "snap":
            _out.hint = "[pre|post|nearest]";
            if(_out.prefix == "") return ["pre","post","nearest"];
            return ["pre","post","nearest","prev","previous","next","after","near","around"];
        case "help": return console_names(_out.prefix != "");
        case "width": _out.hint = "<width> > 0"; return ["1","1.5","2","0.5"];
        case "position": _out.hint = "<position>   2.5 = center"; return ["2.5","1.25","3.75"];
        case "time":
            _out.hint = "<absolute time in ms>";
            if(instance_exists(objMain)) return [string_format(objMain.nowTime, 0, 3)];
            return [];
        case "duplicate": _out.hint = "<repeat count>"; return ["1","2","3","4","8"];
        default:
            if(array_length(_cmd.variants)) _out.hint = _cmd.variants[0].description;
            return [];
    }
}

/// @description Compute candidates on edits. An unfinished quote or escape is normal while typing.
function console_suggest(_line) {
    var _out = {items: [], prefix: "", hint: "", banner: "", details: undefined, spaced: true, commandName: false};
    if(_line == "") return _out;
    var _tokens;
    try {
        _tokens = global.console.command_line_split(_line);
    } catch(_err) {
        return _out;
    }
    if(!array_length(_tokens)) return _out;
    var _leader = string_char_at(_line, 1);
    if(_leader == "." || _leader == "/") _tokens[0] = string_delete(_tokens[0], 1, 1);
    if(string_ord_at(_line, string_length(_line)) <= 32) array_push(_tokens, "");
    var _at = array_length(_tokens) - 1;
    var _word = _tokens[_at];
    if(_word != "" && !string_ends_with(_line, _word)) return _out;
    _out.prefix = _word;
    _tokens[0] = string_lower(_tokens[0]);
    var _cmd = global.console.find_command(_tokens[0]);
    var _choices;
    if(is_undefined(_cmd)) {
        var _match = console_short_match(_tokens[0]);
        if(array_length(_match) == 3) {
            var _short = global.console.find_command(_match[1]);
            if(!is_undefined(_short) && array_contains(["linear","cosine","catrom","cubic","duplicate","width","position","time","side"], _short.command)) {
                _out.hint = "." + _short.command + " " + _match[2];
                if(_at > 0) _out.hint += "   Separate the first number to add arguments.";
                return _out;
            }
        }
    }
    if(_at == 0) {
        _out.commandName = true;
        _choices = console_names(_word != "");
        if(_word == "") {
            _out.items = _choices;
            return _out;
        }
        _out.details = {};
        for(var _i = 0; _i < array_length(global.console.commands); _i++) {
            var _sig = global.console.commands[_i];
            if(!array_length(_sig.variants)) continue;
            _out.details[$ _sig.command] = _sig.variants[0].description;
            for(var _j = 0; _j < array_length(_sig.aliases); _j++)
                _out.details[$ _sig.aliases[_j]] = "." + _sig.command + "   " + _sig.variants[0].description;
        }
    } else {
        if(is_undefined(_cmd)) return _out;
        _choices = console_arguments(_cmd, _tokens, _out);
    }
    var _prefix = string_lower(_out.prefix);
    for(var _i = 0; _i < array_length(_choices); _i++) {
        var _item = _choices[_i];
        if(_prefix == "" || string_starts_with(string_lower(_item), _prefix)) array_push(_out.items, _item);
    }
    return _out;
}

/// @description Only suggest valid next tokens, including presets created during this session.
function dynaria_suggest(_tokens, _out) {
    var _at = array_length(_tokens) - 1;
    var _mode = string_lower(_tokens[1]);
    var _span = _mode == "span" || _mode == "sel";
    var _warning = "ALL faces replaced, including unselected notes.";
    _out.details = {};
    if(_at == 1) {
        _out.hint = "<from> <to> (<difficulty>|@<name>|difficulty=<value>) [<options>]";
        _out.details = {span: _warning, sel: _warning, history: "List successful generations or inspect #<id>",
            preset: "Manage saved settings", status: "Show the current or last job",
            cancel: "Discard this job and keep the worker", stop: "Cancel and unload the worker",
            help: "Show usage [advanced|preset]"};
        _out.details[$ "repeat"] = "Reuse range and settings from the last run or #<id>. Override with difficulty=<value>.";
        if(_mode != "") _out.details.ms = "ms <fromMs> <toMs>   End excluded";
        var _modes = ["ms","span","repeat","history","preset","status","cancel","stop","help"];
        if(string_starts_with(_mode, "se")) array_push(_modes, "sel");
        return _modes;
    }
    var _ids = [];
    if(_mode == "history" || _mode == "repeat") {
        var _records = instance_exists(objMain) ? dynaria_history() : [];
        if(!array_length(_records)) {
            _out.hint = "No successful generations in this chart.";
            return [];
        }
        if(_at == 2) {
            for(var _i = array_length(_records) - 1; _i >= 0; _i--) {
                var _entry = _records[_i];
                array_push(_ids, _entry.tag);
                _out.details[$ _entry.tag] = dynaria_history_line(_entry);
            }
        }
        if(_mode == "history") {
            if(_at == 2) _out.hint = "[#<id>]";
            return _ids;
        }
        var _numbered = string_starts_with(_tokens[2], "#");
        for(var _i = _numbered ? 3 : 2; _i <= _at; _i++) {
            var _hint = dynaria_repeat_hint(_tokens[_i], _i == 2);
            if(_hint != "") {
                _out.hint = _hint;
                return [];
            }
        }
    }
    var _names = _mode == "repeat" ? [] : variable_struct_get_names(global.dynariaPresets);
    array_sort(_names, true);
    switch(_mode) {
        case "status": case "cancel": case "stop": return [];
        case "help": return _at == 2 ? ["advanced", "preset"] : [];
        case "preset":
            if(_at == 2) {
                _out.details = {save: "Save or overwrite with last settings", list: "List saved presets",
                    show: "Inspect saved settings", delete: "Remove a saved preset"};
                return ["save","list","show","delete"];
            }
            var _action = string_lower(_tokens[2]);
            if(_at != 3 || _action == "list") return [];
            if(_action == "save") {
                _out.hint = "(<name>|@<name>)   Save last settings (overwrites an existing name)";
                return [];
            }
            if(!array_contains(["show","delete"], _action)) {
                _out.hint = "Expected (list|save|show|delete)";
                return [];
            }
            if(!array_length(_names)) _out.hint = "No Dynaria presets.";
            if(string_starts_with(_tokens[3], "@"))
                for(var _i = 0; _i < array_length(_names); _i++) _names[_i] = "@" + _names[_i];
            return _names;
    }
    var _implicitRange = _span || _mode == "repeat";
    if(_span) _out.banner = _warning;
    var _slot = _implicitRange ? 2 : (_mode == "ms" ? 4 : 3);
    if(!_implicitRange) {
        if(_at > _slot - 2 && !regex_is_real(_tokens[_slot - 2])) {
            _out.hint = _mode == "ms" ? "Expected <fromMs>" : "Expected <from> in bars or a Dynaria subcommand";
            return [];
        }
        if(_at >= _slot && !regex_is_real(_tokens[_slot - 1])) {
            _out.hint = _mode == "ms" ? "Expected <toMs>" : "Expected <to> in bars";
            return [];
        }
    }
    if(_mode == "repeat" && _at > 2 && string_starts_with(_tokens[2], "#")) _slot++;
    if(_at < _slot) {
        _out.hint = _at == _slot - 2 ? "<fromMs>" : (_mode == "ms" ? "<toMs>   End excluded" : "<to>   End bar excluded");
        return [];
    }
    var _choices = _ids;
    var _word = string_lower(_tokens[_at]);
    var _required = _mode != "repeat";
    if(_at == _slot) {
        _out.hint = _required ? "(<difficulty>|@<name>|difficulty=<value>)   1..20" : "[<options>]   Override recorded settings";
        for(var _i = 0; _i < array_length(_names); _i++) array_push(_choices, "@" + _names[_i]);
        if(_required && !string_starts_with(_word, "difficulty=")) {
            if(_word != "" && string_starts_with("difficulty=", _word)) array_push(_choices, "difficulty=");
            return _choices;
        }
    } else if(_required && !regex_is_real(_tokens[_slot]) && !string_starts_with(_tokens[_slot], "@")
        && !string_starts_with(string_lower(_tokens[_slot]), "difficulty=")) {
        _out.hint = "Expected (<difficulty>|@<name>|difficulty=<value>) before other options";
        return [];
    }
    var _eq = string_pos("=", _word);
    var _fields = dynaria_fields();
    if(_eq > 0) {
        var _key = string_copy(_word, 1, _eq - 1);
        var _spec = _fields[$ _key];
        if(is_undefined(_spec)) {
            _out.hint = "Unknown option. Try .dynaria help advanced";
            return [];
        }
        _out.hint = dynaria_field_detail(_key);
        if(is_string(_spec[0])) {
            for(var _i = 0; _i < array_length(_spec); _i++) array_push(_choices, _key + "=" + _spec[_i]);
        }
        return _choices;
    }
    _out.details.auto = "Choose GIGA at difficulty 13.5 or higher, otherwise base";
    _out.details.base = "Use the general model";
    _out.details.giga = "Use the GIGA model";
    _out.details.midi = "Extract or reuse MIDI features from this audio";
    _out.details.confirm = "Accept irregular Timing for this generation only";
    var _used = {};
    for(var _i = _slot; _i < _at; _i++) {
        var _part = string_lower(_tokens[_i]);
        if(array_contains(["auto","base","giga"], _part)) _used.model = true;
        else if(_part == "midi") _used.enable_midi = true;
        else if(_part == "confirm") _used.confirm = true;
        else if(string_pos("=", _part) > 1) _used[$ string_split(_part, "=")[0]] = true;
        else if(_i == _slot && regex_is_real(_part)) _used.difficulty = true;
    }
    if(is_undefined(_used[$ "model"])) array_push(_choices, "auto","base","giga");
    if(is_undefined(_used[$ "enable_midi"])) array_push(_choices, "midi");
    if(is_undefined(_used[$ "confirm"])) array_push(_choices, "confirm");
    var _keys = variable_struct_get_names(_fields);
    array_sort(_keys, true);
    for(var _i = 0; _i < array_length(_keys); _i++) {
        var _key = _keys[_i];
        if(is_undefined(_used[$ _key])) {
            array_push(_choices, _key + "=");
            _out.details[$ _key + "="] = dynaria_field_detail(_key);
        }
    }
    return _choices;
}
