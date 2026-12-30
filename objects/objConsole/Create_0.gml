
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

// Temporary implementation.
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
suggestion = console_suggest("");
suggestionIndex = 0;
inputScroll = 0;
inputWidth = 0;

/// @description Refresh the list and scroll long commands to keep the caret on screen.
function set_console_input(_line) {
    inputBuffer = _line;
    keyboard_string = _line;
    cursorTimer = 0;
    suggestion = console_suggest(_line);
    suggestionIndex = 0;
    inputWidth = scribble(_line).starting_format("mSpaceMono", colorScheme.text).get_width();
    inputScroll = max(0, inputWidth + inputBarPadding * 2 - BASE_RES_W);
}
