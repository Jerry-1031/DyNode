/// @description Only accept supported fields from config.json, including older files.
function dynaria_config(_data = undefined) {
    var _out = {root: "", python: "", cache: "", device: "auto", idleMinutes: 5};
    if(!is_struct(_data)) return _out;
    var _fields = ["root", "python", "cache"];
    for(var _i = 0; _i < array_length(_fields); _i++) {
        var _key = _fields[_i];
        if(is_string(_data[$ _key])) _out[$ _key] = _data[$ _key];
    }
    if(array_contains(["auto", "cuda", "cpu"], _data[$ "device"])) _out.device = _data.device;
    var _minutes = _data[$ "idleMinutes"];
    if(is_real(_minutes) && _minutes >= 1 && _minutes <= 120) _out.idleMinutes = floor(_minutes);
    return _out;
}

/// @description Settings are owned by the editor, never by a chart or generation request.
function dynaria_show_settings() {
    if(!instance_exists(objManager) || objManager.dynariaJobs.active) return;
    var _labels = {};
    var _keys = ["title", "hint", "root", "python", "cache", "browse", "device", "idle", "reset", "check", "save", "cancel", "automatic", "invalid", "worker", "ready", "checking"];
    for(var _i = 0; _i < array_length(_keys); _i++) {
        var _key = _keys[_i];
        _labels[$ _key] = i18n_get("dynaria_cfg_" + _key);
    }
    var _raw = DyCore_dynaria("settings", json_stringify(_labels));
    if(_raw == "") return;
    if(string_ord_at(_raw, 1) != 123) {
        announcement_error(_raw);
        return;
    }
    global.dynariaConfig = dynaria_config(json_parse(_raw));
    var _issue = DyCore_dynaria("configure", json_stringify(global.dynariaConfig));
    save_config();
    if(_issue == "") announcement_play("dynaria_cfg_saved");
    else announcement_warning("dynaria_cfg_missing", 8000);
}

/// @description Translate a musical position, checking truncated measures at Timing changes.
function editor_note_time(_bar) {
    command_check_has_timing();
    var _time = bar_to_time_dyn(_bar);
    if(abs(time_to_bar_dyn(_time, _time + 0.0000001) - _bar) > 0.0000001)
        throw $"Bar position {_bar} falls beyond a truncated measure. Use the next Timing point's bar to continue.";
    return _time;
}

/// @description Require a finite numeric field from a range or a generated event.
function dynaria_number(_value) {
    if(!is_real(_value) || is_bool(_value) || is_nan(_value) || is_infinity(_value))
        throw "Expected a finite number.";
    return _value;
}

/// @description Resolve one explicit half-open range to absolute audio milliseconds.
function editor_note_range(_args) {
    var _bars = _args[$ "from"] != undefined || _args[$ "to"] != undefined;
    var _ms = _args[$ "fromMs"] != undefined || _args[$ "toMs"] != undefined;
    if(_bars == _ms) throw "Specify either from/to bars or fromMs/toMs.";
    var _start = dynaria_number(_args[$ (_bars ? "from" : "fromMs")]);
    var _end = dynaria_number(_args[$ (_bars ? "to" : "toMs")]);
    if(_bars) {
        if(_start < 1 || _end > 100000 || timing_point_count() == 0)
            throw "Use 1-based bars with an existing Timing grid.";
        _start = editor_note_time(_start);
        _end = editor_note_time(_end);
    }
    if(_start >= _end) throw "Expected a non-empty range.";
    return {startMs: _start, endMs: _end};
}

/// @description Publish a complete edit or its inverse. Never record SUBs separately.
function editor_publish_patch(_remove, _add) {
    var _ids = [];
    var _notes = [];
    for(var _i = 0; _i < array_length(_remove); _i++)
        array_push(_ids, _remove[_i].noteID);
    for(var _i = 0; _i < array_length(_add); _i++) {
        var _n = _add[_i];
        array_push(_notes, {
            noteID: _n.noteID, subNoteID: _n.subNoteID, type: _n.noteType,
            time: _n.time, length: _n.lastTime, beginTime: _n.beginTime,
            side: _n.side, position: _n.position, width: _n.width
        });
    }
    if(DyCore_patch_notes(json_stringify({remove: _ids, add: _notes})) < 0)
        throw "DyCore rejected the range edit. Chart unchanged.";

    for(var _i = 0; _i < array_length(_ids); _i++) {
        var _inst = note_get_instance(_ids[_i]);
        if(instance_exists(_inst)) note_deactivate_instance(_inst);
    }
    note_sort_all(true);
}

/// @description Replace heads in [startMs,endMs), preserving holds that extend outside.
/// @param {Struct} _range Absolute bounds resolved at submission.
/// @param {Array} _notes Flat dynaria-dynode-v1 notes with center pos and full width.
function editor_replace_range(_range, _notes) {
    if(!instance_exists(objEditor) || !instance_exists(objMain) || global.isSaving)
        throw "Wait for an editable chart.";
    if(!is_array(_notes) || !array_length(_notes)) throw "No replacement notes.";
    var _start = _range.startMs;
    var _end = _range.endMs;
    var _before = [];
    var _after = [];
    var _protected = [];
    note_sort_all(true);
    for(var _i = 0, _l = dyc_get_note_count(); _i < _l; _i++) {
        var _old = dyc_get_note_at_index_direct(_i);
        if(_old.noteType == NOTE_TYPE.SUB || _old.time >= _end) continue;
        if(_old.time < _start || _old.time + _old.lastTime > _end) {
            if(_old.noteType == NOTE_TYPE.HOLD && _old.time + _old.lastTime > _start)
                array_push(_protected, _old);
            continue;
        }
        array_push(_before, _old);
    }
    var _skipped = 0;
    for(var _i = 0; _i < array_length(_notes); _i++) {
        var _event = _notes[_i];
        var _side = array_get_index(["front", "left", "right"], _event.face);
        var _type = array_get_index(["NORMAL", "CHAIN", "HOLD"], _event.type);
        var _head = dynaria_number(_event.time_ms);
        var _duration = dynaria_number(_event.duration_ms);
        var _pos = dynaria_number(_event.pos);
        var _width = dynaria_number(_event.width);
        if(_side < 0 || _type < 0 || _head < _start || _head >= _end
            || _pos < -1 || _pos > 6 || _width < 0.05 || _width > 10
            || (_type == NOTE_TYPE.HOLD ? _duration <= 0 : _duration != 0)
            || _head + _duration > _end + 0.000001)
            throw $"Invalid or out-of-range note at index {_i}.";
        var _skip = false;
        for(var _j = 0; _j < array_length(_protected); _j++) {
            var _hold = _protected[_j];
            if(_hold.side == _side && _head < _hold.time + _hold.lastTime
                && _head + _duration >= _hold.time
                && abs(_hold.position - _pos) < (_hold.width + _width) / (_side == 0 ? 2 : 4)) {
                _skip = true;
                break;
            }
        }
        if(_skip) {
            _skipped++;
            continue;
        }
        array_push(_after, new sNoteProp({
            noteID: note_generate_id(), subNoteID: _type == NOTE_TYPE.HOLD ? note_generate_id() : "",
            noteType: _type, side: _side, time: _head, lastTime: min(_duration, _end - _head),
            position: _pos, width: _width
        }));
    }
    if(!array_length(_after)) throw "All generated notes intersect protected holds.";
    // Separate any pending manual edit from this single history entry.
    if(array_length(objEditor.operationStackStep)) {
        operation_step_flush(objEditor.operationStackStep);
        objEditor.operationStackStep = [];
    }
    editor_publish_patch(_before, _after);
    operation_step_flush([new sOperation(OPERATION_TYPE.REPLACE_RANGE, _before, _after)]);
    return {added: array_length(_after), removed: array_length(_before),
        protectedHolds: array_length(_protected), skipped: _skipped};
}

/// @description Build independent measure grids and map each back to absolute time.
function dynaria_segments(_range, _confirmed) {
    var _points = dyc_get_timingpoints();
    var _segments = [];
    for(var _i = 0; _i < array_length(_points); _i++) {
        var _p = _points[_i];
        var _start = max(_range.startMs, _p.time);
        var _end = _range.endMs;
        if(_i + 1 < array_length(_points)) {
            _end = min(_end, _points[_i + 1].time);
        }
        if(_start >= _end) continue;
        if(!timing_point_values_valid(_p.time, _p.beatLength, _p.meter))
            throw "Invalid Timing point.";
        var _barMs = _p.beatLength * _p.meter;
        var _span = (_end - _p.time) / _barMs;
        var _cut = _i + 1 < array_length(_points) && _end == _points[_i + 1].time
            && abs(_span - round(_span)) > 0.000001;
        if((_cut || _p.meter != 4) && !_confirmed)
            throw "Truncated measure or non-4/4 meter. Confirm equivalent BPM with confirmTiming.";
        array_push(_segments, {startMs: _start, endMs: _end, barMs: _barMs, offsetMs: _p.time});
    }
    if(!array_length(_segments) || _segments[0].startMs != _range.startMs)
        throw "Select a range covered by Timing points.";
    return _segments;
}

/// @description One active generation per editor. The last outcome stays queryable.
function DynariaJobs() constructor {
    job = undefined;
    active = false;
    warm = false;
    started = 0;
    nextPoll = 0;
    idleSince = 0;
    target = noone;
    request = undefined;
    notice = noone;
    queryId = "";
    previous = undefined;
    lastCache = undefined;
    cacheAudio = "";
    consoleGeneration = false;
    consoleRange = "";

    static stop = function() {
        DyCore_dynaria("stop", "");
        warm = false;
    };

    static finish = function(_state, _reason = "") {
        active = false;
        idleSince = current_time;
        job.status = _state;
        job.elapsedSeconds = (current_time - started) / 1000;
        if(queryId != "") {
            // Short reads reply directly and leave the last asynchronous job queryable.
            if(_state == "cancelled") stop();
            var _reply = queryId;
            queryId = "";
            var _result = _state == "completed" ? {ok: true, data: job.analysis}
                : {ok: false, error: _reason == "" ? "Dynaria query cancelled." : _reason};
            job = previous;
            previous = undefined;
            if(instance_exists(objManager) && objManager.mcpBridge.enabled)
                objManager.mcpBridge.reply(_reply, _result);
            return;
        }
        if(instance_exists(notice)) announcement_clear(notice);
        notice = noone;
        if(_state == "completed") {
            job.progress = 1;
            job.message = job.kind == "generate"
                ? i18n_get("dynaria_done", [job.edit.added, string_format(job.elapsedSeconds, 0, 2)])
                : i18n_get("dynaria_analyzed");
            announcement_play(job.message, 5000);
        } else {
            stop();
            job.message = _reason;
            if(_state == "failed") {
                job.error = _reason;
                announcement_error(_reason);
            } else announcement_play(_reason);
        }
    };

    static check = function(_id) {
        if(job == undefined || job.jobId != _id) throw "Unknown Dynaria job ID.";
        return job;
    };

    static cancel = function(_id) {
        check(_id);
        if(active) finish("cancelled", i18n_get("dynaria_cancelled"));
        return job;
    };

    /// @description Dispatch generation, analysis jobs and short cache reads to the same worker.
    static submit = function(_args, _kind = "generate", _reply = "") {
        if(active) throw "Wait for the current Dynaria job or cancel it.";
        if(!instance_exists(objMain) || !instance_exists(objEditor))
            throw "Open an editor first.";
        if(_kind != "environment" && is_undefined(objMain.music)) throw "Attach audio first.";
        var _range = undefined;
        var _segments = [];
        if(array_contains(["generate", "midi", "stem"], _kind)) {
            _range = editor_note_range(_args);
            if(_range.startMs >= objMain.musicLength || _range.endMs <= 0)
                throw "The range does not intersect the audio.";
            if(_kind == "generate") {
                if(_range.endMs > objMain.musicLength + 0.001)
                    throw "The selection extends beyond the audio. Choose an earlier end.";
                _segments = dynaria_segments(_range, _args[$ "confirmTiming"] == true);
            }
        }
        var _options = _args[$ "options"] ?? {};
        if(!is_struct(_options)) throw "Expected Dynaria options.";
        consoleGeneration = false;
        target = objMain.id;
        request = {jobId: random_id(16), audioPath: objMain.chartMusicFile, kind: _kind,
            range: _range, durationMs: objMain.musicLength,
            sides: dyc_chart_get_sidetype(), segments: _segments, options: _options};
        if(_kind == "timing") {
            var _points = dyc_get_timingpoints();
            request.timingCount = array_length(_points);
            if(request.timingCount > 0) {
                var _point = _points[0];
                request.firstTiming = {offsetMs: _point.time, bpm: _point.get_bpm(), meter: _point.meter};
            }
        }
        var _error = DyCore_dynaria("submit", json_stringify(request));
        if(_error != "") throw _error;
        active = true;
        warm = true;
        started = current_time;
        nextPoll = started;
        queryId = _reply;
        previous = queryId == "" ? undefined : job;
        var _msg = i18n_get(_kind == "generate" ? "dynaria_wait" : "dynaria_analysis");
        job = {jobId: request.jobId, kind: _kind, status: "running", progress: 0,
            range: _range, message: _msg};
        if(queryId == "") notice = announcement_task(_msg, 600000, "dynaria");
        return job;
    };

    static poll = function() {
        if(!active) {
            if(warm && current_time - idleSince > global.dynariaConfig.idleMinutes * 60000) stop();
            return;
        }
        if(current_time < nextPoll) return;
        nextPoll = current_time + 150;
        try {
            if(!instance_exists(target) || !instance_exists(objEditor) || !instance_exists(objMain)
                || objMain.id != target || (job.kind != "environment" && objMain.chartMusicFile != request.audioPath))
                throw "Dynaria target chart or audio changed.";
            if(current_time - started > (queryId == "" ? 1800000 : 48000)) throw "Dynaria timed out.";
            var _raw = DyCore_dynaria("poll", "");
            if(_raw == "") return;
            if(string_ord_at(_raw, 1) != 123) throw _raw;
            var _data = json_parse(_raw);
            if(_data.jobId != job.jobId) throw "Unexpected Dynaria response.";
            if(_data.status == "running") {
                if(_data.progress != job.progress) {
                    job.progress = _data.progress;
                    job.message = _data.message;
                    var _percent = string(round(job.progress * 100)) + "%";
                    if(queryId == "") notice = announcement_task(
                        i18n_get(job.kind == "generate" ? "dynaria_wait" : "dynaria_analysis") + " " + _percent, 600000, "dynaria");
                }
                return;
            }
            if(_data.status == "failed") {
                finish("failed", _data.error);
                return;
            }
            if(_data.status != "ready") throw "Unexpected Dynaria status.";
            if(job.kind != "generate") {
                job.analysis = _data.analysis;
                if(job.kind == "cache" || job.kind == "prepare") {
                    lastCache = job.analysis;
                    cacheAudio = request.audioPath;
                } else if(job.kind == "timing") lastCache = undefined;
                finish("completed");
                return;
            }
            if(json_stringify(dyc_chart_get_sidetype()) != json_stringify(request.sides)
                || json_stringify(dynaria_segments(job.range, true)) != json_stringify(request.segments))
                throw "Timing or side settings changed during generation.";
            lastCache = undefined;
            job.model = _data.model;
            job.modelHit = _data.modelHit;
            job.cacheHit = _data.cacheHit;
            job.edit = editor_replace_range(job.range, _data.notes);
            finish("completed");
            if(consoleGeneration) dynaria_record(job, request.options, consoleRange);
        } catch(_e) {
            if(queryId != "") stop();
            finish("failed", is_struct(_e) ? _e.message : string(_e));
        }
    };
}

/// @description Shared by parsing, inline suggestions and help. Limits match generation_options().
function dynaria_fields() {
    static _fields = {
        difficulty: [1,20], model: ["auto","base","giga"], enable_midi: ["true","false"],
        density: [0,60], side_density: [0,4], max_chord: [1,3,"int"], max_fingers: [1,10,"int"],
        temperature: [0.01,5], chord_bias: [-1,1], triple_bias: [-1,1],
        hold_boost: [0,5], chain_scale: [0,5], cfg_scale: [0,10], threshold: [0,1],
        enable_critic: ["true","false"], enable_chain_relief: ["true","false"],
        crash_only: ["true","false"], style: ["AUTO","DEFAULT","ARCH_BASS_MIXER"], pattern: ["DEFAULT"]
    };
    return _fields;
}

/// @description Show accepted values without turning free-form style names into a fixed enum.
function dynaria_field_hint(_key) {
    var _spec = dynaria_fields()[$ _key];
    if(_key == "style" || _key == "pattern") return "<model label>";
    if(is_string(_spec[0])) return string_join_ext("|", _spec);
    return (array_length(_spec) > 2 ? "integer " : "") + string(_spec[0]) + ".." + string(_spec[1]);
}

/// @description Suggest a close parameter name without silently applying it.
function dynaria_unknown_key(_key) {
    var _names = variable_struct_get_names(dynaria_fields());
    var _best = "";
    var _score = 2;
    for(var _i = 0; _i < array_length(_names); _i++) {
        var _name = _names[_i];
        var _length = min(string_length(_key), string_length(_name));
        var _same = 0;
        while(_same < _length && string_char_at(_key, _same + 1) == string_char_at(_name, _same + 1)) _same++;
        if(_same > _score) { _score = _same; _best = _name; }
    }
    global.console.errorWord = _key;
    return "Unknown Dynaria option: " + _key + (_best == "" ? "" : ". Did you mean " + _best + "?");
}

/// @description Check the worker's option types before launching an expensive job.
function dynaria_option(_key, _raw) {
    var _spec = dynaria_fields()[$ _key];
    if(is_undefined(_spec)) throw dynaria_unknown_key(_key);
    if(_key == "style" || _key == "pattern") {
        if(string_length(_raw) > 0 && string_length(_raw) <= 128) return _raw;
    } else if(is_string(_spec[0])) {
        var _value = string_lower(_raw);
        if(array_contains(_spec, _value)) {
            if(_key == "model") return _value;
            return _value == "true";
        }
    } else if(command_arg_check_real(_raw, false)) {
        var _num = dynaria_number(real(_raw));
        if(_num >= _spec[0] && _num <= _spec[1] && (array_length(_spec) == 2 || _num == floor(_num)))
            return _num;
    }
    global.console.errorWord = _key + "=" + _raw;
    throw "Expected " + _key + "=" + dynaria_field_hint(_key);
}

/// @description Presets contain model options only. Never store a range or timing consent.
function dynaria_preset_name(_name) {
    if(!regex_match(_name, "^[A-Za-z0-9_-]{1,48}$")) throw "Preset name: 1-48 letters, digits, _ or -.";
    return _name;
}

/// @description Manage named copies of the last successful console generation.
function dynaria_preset_command(_args, _last) {
    var _count = array_length(_args);
    var _action = _count > 1 ? string_lower(_args[1]) : "list";
    var _presets = global.dynariaPresets;
    with(objConsole) quickCommand = false;
    if(_action == "list" && _count <= 2) {
        var _names = variable_struct_get_names(_presets);
        console_echo(array_length(_names) ? string_join_ext(", ", _names) : "No Dynaria presets.");
        return;
    }
    if(_count != 3) throw "Use preset list or preset save|show|delete <name>.";
    var _name = dynaria_preset_name(_args[2]);
    if(_action == "save") {
        if(is_undefined(_last)) throw "Generate successfully in this chart first.";
        _presets[$ _name] = variable_clone(_last.options);
        save_config();
        console_echo("Saved @" + _name);
        return;
    }
    if(!variable_struct_exists(_presets, _name)) throw "Unknown preset: @" + _name;
    switch(_action) {
        case "show": console_echo(json_stringify(_presets[$ _name])); break;
        case "delete":
            variable_struct_remove(_presets, _name);
            save_config();
            console_echo("Deleted @" + _name);
            break;
        default: throw "Use preset list|save|show|delete.";
    }
}

/// @description Selected notes define one continuous three-face interval, including whole holds.
function dynaria_selection() {
    command_check_has_timing();
    var _notes = editor_get_selected_notes();
    if(!array_length(_notes)) throw "No notes selected. Use explicit bars or ms for empty passages.";
    var _start = infinity;
    var _lastHead = -infinity;
    var _tail = -infinity;
    for(var _i = 0; _i < array_length(_notes); _i++) {
        var _n = _notes[_i];
        if(_n.noteType == NOTE_TYPE.SUB) {
            _start = min(_start, _n.beginTime);
            _tail = max(_tail, _n.time);
        } else {
            _start = min(_start, _n.time);
            if(_n.noteType == NOTE_TYPE.HOLD) _tail = max(_tail, _n.time + _n.lastTime);
            else _lastHead = max(_lastHead, _n.time);
        }
    }
    // A tap/chain must be strictly inside the half-open range. Stop at the next grid line.
    if(_lastHead >= _tail) {
        var _point = timing_point_get_at(_lastHead);
        var _step = _point.beatLength / editor_get_div();
        _tail = _point.time + (floor((_lastHead - _point.time) / _step + 0.0000001) + 1) * _step;
        var _points = dyc_get_timingpoints();
        for(var _i = 0; _i < array_length(_points); _i++)
            if(_points[_i].time > _lastHead) _tail = min(_tail, _points[_i].time);
        if(instance_exists(objMain)) _tail = min(_tail, objMain.musicLength);
    }
    return {fromMs: _start, toMs: _tail};
}

/// @description Parse one range, then a difficulty or preset, then overrides in input order.
function dynaria_parse(_args, _last) {
    var _mode = string_lower(_args[0]);
    var _count = array_length(_args);
    var _at = 1;
    var _params;
    var _reuse = _mode == "repeat" || _mode == "sel";
    if(_mode == "repeat") {
        if(is_undefined(_last)) throw "No previous successful generation in this chart.";
        _params = {fromMs: _last.fromMs, toMs: _last.toMs};
    } else if(_mode == "sel") {
        _params = dynaria_selection();
    } else {
        if(_mode != "ms") _at = 0;
        if(_count < _at + 3) throw "Expected [ms] <start> <end> <difficulty|@preset>.";
        command_arg_check_real(_args[_at]);
        command_arg_check_real(_args[_at + 1]);
        var _start = real(_args[_at]);
        var _end = real(_args[_at + 1]);
        _at += 2;
        _params = _mode == "ms" ? {fromMs: _start, toMs: _end} : {from: _start, to: _end};
    }
    var _opts = {};
    var _first = _at < _count ? _args[_at] : "";
    if(string_char_at(_first, 1) == "@") {
        var _name = dynaria_preset_name(string_delete(_first, 1, 1));
        var _preset = global.dynariaPresets[$ _name];
        if(!is_struct(_preset)) throw "Unknown preset: @" + _name;
        _opts = variable_clone(_preset);
        _at++;
    } else if(command_arg_check_real(_first, false)) {
        _opts.difficulty = dynaria_option("difficulty", _first);
        _at++;
    } else if(_reuse && !is_undefined(_last)) {
        _opts = variable_clone(_last.options);
    }
    for(var _i = _at; _i < _count; _i++) {
        var _raw = _args[_i];
        var _arg = string_lower(_raw);
        switch(_arg) {
            case "auto": case "base": case "giga": _opts.model = _arg; break;
            case "midi": _opts.enable_midi = true; break;
            case "confirm": _params.confirmTiming = true; break;
            default:
                var _eq = string_pos("=", _raw);
                if(_eq < 2) throw "Unknown Dynaria option: " + _raw;
                var _key = string_copy(_arg, 1, _eq - 1);
                _opts[$ _key] = dynaria_option(_key, string_delete(_raw, 1, _eq));
        }
    }
    if(!is_real(_opts[$ "difficulty"])) throw "Specify a difficulty (1..20) or @preset.";
    _params.options = _opts;
    return _params;
}

/// @description Session-only history owned by this chart. IDs stay stable after eviction.
function dynaria_history() {
    if(!instance_exists(objMain)) throw "Open a chart first.";
    if(!variable_instance_exists(objMain.id, "dynariaRecords")) objMain.dynariaRecords = [];
    return objMain.dynariaRecords;
}

/// @description Record only a successful console replacement, never a queued or cancelled task.
function dynaria_record(_job, _options, _label) {
    var _records = dynaria_history();
    var _count = array_length(_records);
    var _entry = {
        tag: "#" + string(_count ? _records[_count - 1].serial + 1 : 1),
        serial: _count ? _records[_count - 1].serial + 1 : 1,
        fromMs: _job.range.startMs, toMs: _job.range.endMs, label: _label,
        model: _job.model, added: _job.edit.added, elapsed: _job.elapsedSeconds,
        options: variable_clone(_options)
    };
    array_push(_records, _entry);
    if(_count >= 50) array_delete(_records, 0, 1);
    objMain.dynariaRecords = _records;
}

/// @description Resolve an exact #id. Never silently regenerate a different range.
function dynaria_lookup(_tag) {
    var _records = dynaria_history();
    for(var _i = array_length(_records) - 1; _i >= 0; _i--)
        if(_records[_i].tag == _tag) return _records[_i];
    throw "Unknown generation " + _tag + ". Use .dynaria history.";
}

/// @description Summarize resolved options, including the actual model selected by auto.
function dynaria_history_line(_entry) {
    return _entry.tag + "  " + _entry.label + "  " + string(_entry.options.difficulty)
        + " " + _entry.model + "  " + string(_entry.added) + " notes  "
        + string_format(_entry.elapsed, 0, 2) + "s";
}

/// @description Stable labels for bars, selections and replayed absolute ranges.
function dynaria_range_label(_args, _params) {
    if(!is_undefined(_params[$ "from"])) return "bars " + _args[0] + ".." + _args[1];
    return (string_lower(_args[0]) == "sel" ? "sel " : "") + "ms "
        + string_format(_params.fromMs, 0, 3) + ".." + string_format(_params.toMs, 0, 3);
}

/// @description Print help in the full console so it stays readable after a quick command.
function dynaria_help(_topic) {
    with(objConsole) quickCommand = false;
    switch(_topic) {
        case "advanced":
            var _names = variable_struct_get_names(dynaria_fields());
            for(var _i = 0; _i < array_length(_names); _i++) {
                var _key = _names[_i];
                console_echo(_key + "=" + dynaria_field_hint(_key));
            }
            break;
        case "preset":
            console_echo(".dynaria preset save <name>   Save or overwrite with last successful settings.");
            console_echo(".dynaria preset list   /   .dynaria preset (show|delete) <name>");
            console_echo(".dynaria 17 25 @intro side_density=0.8");
            break;
        case "":
            console_echo(".dynaria <from> <to> (<difficulty>|@<preset>) [[<options>]");
            console_echo(".dynaria ms <fromMs> <toMs> (<difficulty>|@<preset>) [[<options>]");
            console_echo("Options: auto|base|giga, midi, confirm, key=value. Separate with spaces.");
            console_echo("1-based bars or absolute ms. End excluded. Append confirm for irregular Timing.");
            console_echo(".dynaria sel [[<settings>]   Replace ALL faces in the selected notes' span.");
            console_echo(".dynaria repeat [[<settings>]   Reuse last successful span and settings.");
            console_echo(".dynaria history [[#id]   /   .dynaria repeat #id [[<settings>]");
            console_echo(".dynaria (status|cancel|stop)");
            console_echo(".dynaria help [[advanced|preset]");
            break;
        default: throw "Use .dynaria help, help advanced or help preset.";
    }
}

/// @description Console entry point for the same job used by the editor bridge.
function CommandDynaria() : CommandSignature("dynaria") constructor {
    add_variant(0, -1, "Use .dynaria help for ranges, settings, presets and job control.");

    static execute = function(_args, _variant) {
        var _count = array_length(_args);
        var _mode = _count ? string_lower(_args[0]) : "help";
        if(_mode == "help" && _count <= 2) {
            dynaria_help(_count == 2 ? string_lower(_args[1]) : "");
            return;
        }
        command_check_in_editor();
        if(!instance_exists(objManager) || !instance_exists(objMain)) throw "Editor unavailable.";
        var _jobs = objManager.dynariaJobs;
        var _records = dynaria_history();
        var _last = array_length(_records) ? _records[array_length(_records) - 1] : undefined;
        if(_mode == "history") {
            with(objConsole) quickCommand = false;
            if(_count == 2) {
                var _entry = dynaria_lookup(_args[1]);
                console_echo(dynaria_history_line(_entry));
                console_echo(json_stringify(_entry.options));
            } else if(_count == 1) {
                if(!array_length(_records)) console_echo("No successful Dynaria commands in this chart.");
                for(var _i = 0; _i < array_length(_records); _i++)
                    console_echo(dynaria_history_line(_records[_i]));
            } else throw "Use .dynaria history or .dynaria history #id.";
            return;
        }
        if(_mode == "repeat" && _count > 1 && string_starts_with(_args[1], "#")) {
            _last = dynaria_lookup(_args[1]);
            array_delete(_args, 1, 1);
            _count--;
        }
        if(_mode == "preset") {
            dynaria_preset_command(_args, _last);
            return;
        }
        if(_count == 1) {
            switch(_mode) {
                case "status":
                    with(objConsole) quickCommand = false;
                    if(_jobs.job == undefined) console_echo("Dynaria: idle");
                    else console_echo(_jobs.job.status + " " + _jobs.job.message);
                    return;
                case "cancel":
                    if(!_jobs.active) throw "No active Dynaria job.";
                    _jobs.cancel(_jobs.job.jobId);
                    return;
                case "stop":
                    if(_jobs.active) _jobs.cancel(_jobs.job.jobId);
                    else _jobs.stop();
                    console_echo("Dynaria stopped.");
                    return;
            }
        }
        var _params = dynaria_parse(_args, _last);
        var _job = _jobs.submit(_params);
        _jobs.consoleRange = dynaria_range_label(_args, _params);
        _jobs.consoleGeneration = true;
        console_echo(_job.message + " " + _job.jobId);
    };
}
