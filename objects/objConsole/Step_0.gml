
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
    if(!ctrl_ishold() && !alt_ishold()) {
        var _delta = console_pressed(vk_down) - console_pressed(vk_up);
        if(_delta != 0) navigate_console(_delta);
        if(keycheck_down(vk_tab, false) && !commandFailed) accept_completion();
    } else if(heldKey == vk_up || heldKey == vk_down) heldKey = vk_nokey;

    if(keycheck_down(vk_enter) || keycheck_down_ctrl(vk_enter)) submit_console(ctrl_ishold());

    if(keycheck_down(vk_escape)) {
        unfocus();
    }

    var _page = ceil(get_current_visible_lines() / 2);
    scroll_console((keycheck_down(vk_pageup) - keycheck_down(vk_pagedown)) * _page);

    input_group_reset();
}
