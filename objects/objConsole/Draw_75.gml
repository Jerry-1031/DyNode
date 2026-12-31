
if(!focusing) return;

// Draw input bar.
draw_set_color_alpha(colorScheme.background, 0.75);
draw_rectangle(0, BASE_RES_H - inputBarHeight, BASE_RES_W, BASE_RES_H, false);

if(anchor != caret) {
    draw_set_color_alpha($D88949, 0.55);
    draw_rectangle(inputBarPadding + min(inputWidth, anchorWidth) - inputScroll, BASE_RES_H - inputBarHeight + 2,
        inputBarPadding + max(inputWidth, anchorWidth) - inputScroll, BASE_RES_H - 2, false);
    draw_set_color_alpha(colorScheme.text, 1);
}

scribble(console_literal(inputBuffer))
    .starting_format("mSpaceMono", colorScheme.text)
    .align(fa_left, fa_middle)
    .draw(inputBarPadding - inputScroll, BASE_RES_H - inputBarHeight / 2);

// Draw cursor.

cursorTimer += global.timeManager.get_delta_default();
CleanLine(cursorX,
    BASE_RES_H - inputBarHeight / 2 - cursorHeight / 2, cursorX,
    BASE_RES_H - inputBarHeight / 2 + cursorHeight / 2)
    .Blend(colorScheme.text, cos(2 * cursorTimer / 1000000 * pi) * 0.5 + 0.5)
    .Cap(true, true)
    .Draw();

// Draw message bar.

var currentVisibleLines = get_current_visible_lines();

// Keep command results (especially session IDs) above the open suggestions.
var _layout = console_layout();
var _count = _layout.count;
var _rows = _layout.rows;
var _hint = _layout.hint;
var messageAnchorY = _layout.messageBottom - messageBarHeight / 2;
var messages = global.console.get_last_messages(historyOffset, currentVisibleLines);


for(var i = 0; i < array_length(messages); i++) {
    var msgY = messageAnchorY - i * messageBarHeight;
    draw_set_color_alpha(colorScheme.background, 0.75);
    draw_rectangle(0, msgY - messageBarHeight / 2, BASE_RES_W, msgY + messageBarHeight / 2, false);
    
    var _entry = messages[array_length(messages) - 1 - i];
    var _color = _entry.level == "error" ? c_red : (_entry.level == "warning" ? c_yellow : colorScheme.text);
    scribble(console_literal(_entry.text))
        .starting_format("mSpaceMono", _color)
        .align(fa_left, fa_middle)
        .draw(messageBarPadding, msgY);
}
// Draw a short, scrolling list at the beginning of the token being completed.
if(!_count && _hint == "") {
    draw_set_color_alpha(c_white, 1);
    return;
}
var _first = clamp(suggestionIndex - 3, 0, _count - _rows);
var _pad = inputBarPadding;
var _bottom = BASE_RES_H - inputBarHeight;
var _caret = _pad + inputWidth - inputScroll;
var _prefixWidth = scribble(console_literal(suggestion.prefix)).starting_format("mSpaceMono", colorScheme.text).get_width();
var _width = 0;
var _labels = [];
for(var _i = 0; _i < _rows; _i++) {
    var _idx = _first + _i;
    var _label = scribble(console_literal(suggestion.items[_idx])).starting_format("mSpaceMono",
        _idx == suggestionIndex ? colorScheme.text : c_ltgray).align(fa_left, fa_middle);
    _width = max(_width, _label.get_width() + 2 * _pad);
    array_push(_labels, _label);
}
if(_count) {
    var _choice = suggestion.items[suggestionIndex];
    var _ghost = string_delete(_choice, 1, string_length(suggestion.prefix));
    if(caret == string_length(inputBuffer)) scribble(console_literal(_ghost), "console-ghost").starting_format("mSpaceMono", c_gray).align(fa_left, fa_middle)
        .draw(_caret, BASE_RES_H - inputBarHeight / 2);
    var _left = clamp(_caret - _prefixWidth - _pad, 0, BASE_RES_W - _width);
    _bottom -= messageBarHeight * _rows;
    draw_set_color_alpha(colorScheme.background, 0.94);
    draw_rectangle(_left, _bottom, _left + _width, BASE_RES_H - inputBarHeight, false);
    var _selectedY = _bottom + (suggestionIndex - _first) * messageBarHeight;
    draw_set_color_alpha(colorScheme.text, 0.14);
    draw_rectangle(_left, _selectedY, _left + _width, _selectedY + messageBarHeight, false);
    draw_set_color_alpha(colorScheme.text, 1);
    for(var _i = 0; _i < _rows; _i++)
        _labels[_i].draw(_left + _pad, _bottom + (_i + 0.5) * messageBarHeight);
    if(_count > _rows) {
        var _unit = messageBarHeight * _rows / _count;
        draw_set_color_alpha(colorScheme.text, 0.65);
        draw_rectangle(_left + _width - 2, _bottom + _first * _unit,
            _left + _width, _bottom + (_first + _rows) * _unit, false);
    }
}
if(_hint != "") {
    var _label = scribble(console_literal(_hint)).starting_format("mSpaceMono", c_ltgray).align(fa_left, fa_middle);
    _width = _label.get_width() + 2 * _pad;
    var _left = clamp(_caret - _prefixWidth - _pad, 0, max(0, BASE_RES_W - _width));
    draw_set_color_alpha(colorScheme.background, 0.94);
    draw_rectangle(_left, _bottom - messageBarHeight, _left + _width, _bottom, false);
    _label.draw(_left + _pad, _bottom - messageBarHeight * 0.5);
}
draw_set_color_alpha(c_white, 1);
