
if(!focusing) {
    if(keycheck_down(190)) {    // .
        focus();
        set_console_input(".");
        quickCommand = true;
    }
    if(keycheck_down(191)) {    // /
        focus();
        set_console_input("/");
        quickCommand = false;
    }
}

if(focusing) {
    input_group_set("console");
    edit_console_line();
    var _tab = keycheck_down(vk_tab, false);

    // At an empty prompt arrows still recall history. A typed word opens navigation.
    var _delta = keycheck_down(vk_down) - keycheck_down(vk_up);
    var _count = array_length(suggestion.items);
    var _recall = commandHistoryPointer != -1
        || (_delta < 0 && array_length(commandHistory) && (inputBuffer == "." || inputBuffer == "/"));
    if(_count && (_tab || (_delta && !_recall))) {
        suggestionIndex = (suggestionIndex + _count + (_tab && shift_ishold() ? -1 : _delta)) mod _count;
        if(_tab && !shift_ishold()) {
            accept_completion();
        }
    } else if(_delta != 0) {
        commandHistoryPointer = clamp(commandHistoryPointer - _delta, -1, array_length(commandHistory) - 1);
        set_console_input(commandHistoryPointer == -1 ? "" : commandHistory[array_length(commandHistory) - 1 - commandHistoryPointer]);
    }
    if(keycheck_down(vk_enter) || keycheck_down_ctrl(vk_enter)) {
        // Check if is quick command.
        if(string_char_at(inputBuffer, 1) == ".") {
            quickCommand = true;
        }
        else if(string_char_at(inputBuffer, 1) == "/") {
            quickCommand = false;
        }

        // Execute command.
        array_push(commandHistory, inputBuffer);
        commandHistoryPointer = -1;
        historyOffset = 0;
        var result = console_run(inputBuffer);
        if(result != 0 && !ctrl_ishold()) {
            var _word = global.console.errorWord;
            var _pos = _word == "" ? 0 : string_last_pos(_word, inputBuffer);
            if(_pos > 0) {
                anchor = _pos - 1;
                move_caret(anchor + string_length(_word), true);
            }
            commandFailed = true;
        } else if(ctrl_ishold() || quickCommand) {
            unfocus();
        }
        else {
            set_console_input("");
        }
    }

    if(keycheck_down(vk_escape)) {
        unfocus();
    }

    var offsetDelta = (keycheck_down(vk_pageup) - keycheck_down(vk_pagedown)) * visibleLines * 0.5;

    historyOffset = clamp(historyOffset + offsetDelta, 0, max(0, array_length(global.console.messages) - visibleLines));

    // Handle mouse wheel scrolling.
    var consoleRange = inputBarHeight + messageBarHeight * min(get_current_visible_lines(), array_length(global.console.messages));
    if(mouse_y > BASE_RES_H - consoleRange) {
        var wheelDelta = wheelcheck_up() - wheelcheck_down();
        historyOffset = clamp(historyOffset + wheelDelta, 0, max(0, array_length(global.console.messages) - visibleLines));
        wheel_clear();
    }

    input_group_reset();
}
