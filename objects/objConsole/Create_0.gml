
persistent = true;

colorScheme = {
    background: c_black,
    text: c_white,
};

inputBarHeight = 30;
inputBarPadding = 5;

messageBarHeight = 25;
messageBarPadding = 10;

focusing = false;

inputBuffer = "";

visibleLines = 20;
historyOffset = 0;

bgAlpha = 0.75;

quickCommand = false;

cursorX = inputBarPadding;
cursorHeight = inputBarHeight - 12;
cursorTimer = 0;

// Session-only history.
commandHistory = [];
commandHistoryPointer = -1;

function focus() {
    focusing = true;
    keyboard_string = "";

    input_check_group_set("console");
    show_debug_message("Console focused.");
}

function unfocus() {
    quickCommand = false;
    focusing = false;
    set_console_input("");
    commandHistoryPointer = -1;
    call_later(1, time_source_units_frames, function() {
        input_check_group_reset();
    });
    show_debug_message("Console unfocused.");
}

function get_current_visible_lines() {
    return quickCommand ? min(visibleLines, 3) : visibleLines;
}
/// @description Single-line editor. Positions are character offsets between glyphs, starting at zero.
caret = 0;
anchor = 0;
anchorWidth = 0;
editUndo = [];
editRedo = [];
heldKey = vk_nokey;
repeatAt = 0;
commandFailed = false;
suggestion = console_suggest("");
suggestionIndex = 0;
inputScroll = 0;
inputWidth = 0;

/// @description Escape Scribble markup and measure only the visible prefix.
function console_width(_pos) {
    if(_pos <= 0) return 0;
    return scribble(string_replace_all(string_copy(inputBuffer, 1, _pos), "[", "[["))
        .starting_format("mSpaceMono", colorScheme.text).get_width();
}

/// @description Recompute candidates from the text up to the caret, never from the untouched suffix.
function move_caret(_pos, _extend = false) {
    caret = clamp(_pos, 0, string_length(inputBuffer));
    if(!_extend) anchor = caret;
    cursorTimer = 0;
    commandFailed = false;
    suggestionIndex = 0;
    suggestion = console_suggest(caret == anchor ? string_copy(inputBuffer, 1, caret) : "");
    inputWidth = console_width(caret);
    anchorWidth = anchor == caret ? inputWidth : console_width(anchor);
    var _available = BASE_RES_W - 2 * inputBarPadding;
    inputScroll = clamp(inputScroll, max(0, inputWidth - _available), inputWidth);
    inputScroll = min(inputScroll, max(0, console_width(string_length(inputBuffer)) - _available));
    cursorX = inputBarPadding + inputWidth - inputScroll;
}

/// @description Opening, recalling and submitting a line each start a new text undo stack.
function set_console_input(_line) {
    inputBuffer = _line;
    keyboard_string = "";
    editUndo = [];
    editRedo = [];
    heldKey = vk_nokey;
    move_caret(string_length(_line));
}

/// @description Save the selection as well as the text for undo.
function console_snapshot() {
    return {line: inputBuffer, pos: caret, mark: anchor};
}

/// @description Replace [from,to) with text as one undoable operation.
function console_replace(_from, _to, _text) {
    var _next = string_copy(inputBuffer, 1, _from) + _text + string_delete(inputBuffer, 1, _to);
    if(_next != inputBuffer) {
        array_push(editUndo, console_snapshot());
        if(array_length(editUndo) > 100) array_delete(editUndo, 0, 1);
        editRedo = [];
        inputBuffer = _next;
        commandHistoryPointer = -1;
    }
    move_caret(_from + string_length(_text));
}

/// @description Filter line breaks from pasted text so it cannot submit a command.
function console_insert(_text) {
    _text = string_replace_all(string_replace_all(_text, "\r", " "), "\n", " ");
    _text = string_replace_all(_text, "\t", " ");
    if(_text != "") console_replace(min(caret, anchor), max(caret, anchor), _text);
}

/// @description Keep console undo independent of chart history.
function console_restore(_redo) {
    var _state;
    if(_redo) {
        if(!array_length(editRedo)) return;
        array_push(editUndo, console_snapshot());
        _state = array_pop(editRedo);
    } else {
        if(!array_length(editUndo)) return;
        array_push(editRedo, console_snapshot());
        _state = array_pop(editUndo);
    }
    inputBuffer = _state.line;
    commandHistoryPointer = -1;
    anchor = _state.mark;
    move_caret(_state.pos, true);
}

/// @description Move to a parameter boundary, respecting quoted spaces and escapes.
function argument_boundary(_dir) {
    var _quoted = false;
    var _escape = false;
    var _space = true;
    var _prev = 0;
    var _length = string_length(inputBuffer);
    for(var _i = 0; _i < _length; _i++) {
        var _ch = string_char_at(inputBuffer, _i + 1);
        var _sep = !_escape && !_quoted && ord(_ch) <= 32;
        if(_space && !_sep) {
            if(_dir > 0 && _i > caret) return _i;
            if(_i < caret) _prev = _i;
        }
        _space = _sep;
        if(_escape) _escape = false;
        else if(_ch == "\\") _escape = true;
        else if(_ch == "\"") _quoted = !_quoted;
    }
    return _dir > 0 ? _length : _prev;
}

/// @description Finish only the current word. Preserve following arguments and expression operators.
function accept_completion() {
    if(!array_length(suggestion.items)) return;
    var _choice = suggestion.items[suggestionIndex];
    var _start = caret - string_length(suggestion.prefix);
    var _end = caret;
    var _key = string_ends_with(_choice, "=");
    while(_end < string_length(inputBuffer)) {
        var _ch = string_char_at(inputBuffer, _end + 1);
        if(ord(_ch) <= 32) break;
        if(_key && _ch == "=") { _end++; break; }
        if(!suggestion.spaced && string_pos(_ch, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_") == 0) {
            if(_ch == "(" && string_ends_with(_choice, "(")) _end++;
            break;
        }
        _end++;
    }
    if(suggestion.spaced && !_key && _end == string_length(inputBuffer)) _choice += " ";
    console_replace(_start, _end, _choice);
}

/// @description Repeat navigation and deletion independently of the render frame rate.
function console_pressed(_key) {
    if(keycheck_down(_key, false)) {
        heldKey = _key;
        repeatAt = current_time + 380;
        return true;
    }
    if(heldKey != _key || !keycheck(_key, false) || current_time < repeatAt) return false;
    repeatAt = current_time + 38;
    return true;
}

/// @description Consume GameMaker's character stream once. Only the console handles editing keys.
function edit_console_line() {
    var _typed = keyboard_string;
    keyboard_string = "";
    var _ctrl = ctrl_ishold();
    var _shift = shift_ishold();
    var _lo = min(caret, anchor);
    var _hi = max(caret, anchor);
    if(_ctrl && !ralt_ishold()) {
        if(keycheck_down("A", false)) { anchor = 0; move_caret(string_length(inputBuffer), true); return; }
        if(keycheck_down("Z", false)) { console_restore(_shift); return; }
        if(keycheck_down("Y", false)) { console_restore(true); return; }
        if(keycheck_down("V", false)) { if(clipboard_has_text()) console_insert(clipboard_get_text()); return; }
        var _cut = keycheck_down("X", false);
        if(_cut || keycheck_down("C", false)) {
            if(_lo < _hi) {
                clipboard_set_text(string_copy(inputBuffer, _lo + 1, _hi - _lo));
                if(_cut) console_replace(_lo, _hi, "");
            }
            return;
        }
        _typed = "";
    }
    if(keycheck_down(vk_home, false)) { move_caret(0, _shift); return; }
    if(keycheck_down(vk_end, false)) { move_caret(string_length(inputBuffer), _shift); return; }
    var _dir = console_pressed(vk_right) - console_pressed(vk_left);
    if(_dir != 0) {
        var _to = _ctrl ? argument_boundary(_dir) : caret + _dir;
        if(!_shift && !_ctrl && anchor != caret) _to = _dir < 0 ? _lo : _hi;
        move_caret(_to, _shift);
        return;
    }
    _dir = console_pressed(vk_delete) - console_pressed(vk_backspace);
    if(_dir != 0) {
        if(_lo == _hi) {
            var _to = _ctrl ? argument_boundary(_dir) : clamp(caret + _dir, 0, string_length(inputBuffer));
            _lo = min(caret, _to);
            _hi = max(caret, _to);
        }
        if(_lo < _hi) console_replace(_lo, _hi, "");
        return;
    }
    for(var _i = 1; _i <= string_length(_typed); _i++) {
        var _code = string_ord_at(_typed, _i);
        if(_code < 32 || _code == 127) continue;
        console_insert(string_char_at(_typed, _i));
    }
}
