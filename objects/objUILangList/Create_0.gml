/// @description 

// Inherit the parent event
event_inherited();

lists = variable_instance_get(id, "lists");

for(var i=0; i<listCount; i++)
	if(lists[i] == i18n_get_lang()) {
		listPointer = i;
		break;
	}
input = i18n_get_title();

listFunction = function (_input) {
	i18n_set_lang(_input);
	input = i18n_get_title();
	room_restart();
}

// Keep the button aligned with the Language label and outside its click area.
if(room == rStartPage && os_type == os_windows) {
    var _button = instance_create_depth(x - 10 - scriElement.get_width(), y + max(52, scriHeight * 2 + 8),
        depth, objUIButton, {content: "dynaria_cfg_title", scale: 1});
    _button.eventFunc = function() {
        dynaria_show_settings();
    };
    if(instance_exists(objManager) && objManager.dynariaMissing) {
        objManager.dynariaMissing = false;
        announcement_warning("dynaria_cfg_missing", 9000);
    }
}
