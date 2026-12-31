/// @description Serve one local MCP client's requests on the editor thread.
/// @param {String} _directory Private session directory created by the MCP server.
function DyNodeMcpBridge(_directory) constructor {
    enabled = _directory != "" && directory_exists(_directory);
    base = enabled ? _directory + "/" : "";
    pendingSave = undefined;
    hasChart = false;
    managed = enabled;
    sessionId = "";
    client = "";
    nextHeartbeat = 0;
    expires = 0;
    submitted = "";

    /// @description Open a one-client invitation bound to this chart.
    static invite = function() {
        if(enabled) throw console_english("mcp_already");
        var _local = environment_get_variable("LOCALAPPDATA");
        if(_local == "" || os_type != os_windows) throw "MCP attachment requires Windows LOCALAPPDATA.";
        var _root = _local + "/DyNode-MCP/";
        if(!directory_exists(_root)) directory_create(_root);
        var _id = random_id(20);
        var _dir = _root + _id + "/";
        if(directory_exists(_dir)) throw "MCP session ID collision. Try again.";
        directory_create(_dir);
        if(!directory_exists(_dir)) throw "Cannot create MCP session.";
        var _info = {protocol: 1, sessionId: _id, title: dyc_chart_get_metadata().title};
        SnapStringToFile("1", _dir + "alive");
        SnapStringToFile(json_stringify(_info), _dir + "session.json");
        if(!file_exists(_dir + "session.json")) throw "Cannot publish MCP session.";
        enabled = true;
        sessionId = _id;
        base = _dir;
        nextHeartbeat = current_time + 2000;
        expires = current_time + 300000;
        announcement_play(i18n_get("mcp_listening", [_id]), 9000);
    };

    /// @description Revoke an invitation. Never close the window or stop a manual job.
    static revoke = function(_quiet = false) {
        if(!enabled || managed) return;
        enabled = false;
        var _files = ["session.json", "alive", "pulse", "owner", "ended", "request.json", "running.json"];
        for(var _i = 0; _i < array_length(_files); _i++) {
            var _path = base + _files[_i];
            if(file_exists(_path)) file_delete(_path);
        }
        if(submitted != "" && instance_exists(objManager)) {
            var _jobs = objManager.dynariaJobs;
            if(_jobs.active && _jobs.job.jobId == submitted) _jobs.cancel(submitted);
        }
        pendingSave = undefined;
        submitted = "";
        sessionId = "";
        client = "";
        base = "";
        if(!_quiet) announcement_play("mcp_stopped");
    };

    /// @description Keep discovery fresh and revoke clients that disappear.
    static heartbeat = function() {
        if(file_exists(base + "ended")) {
            revoke();
            return;
        }
        if(current_time < nextHeartbeat) return;
        nextHeartbeat = current_time + 2000;
        if(client != "" && file_exists(base + "pulse")) {
            file_delete(base + "pulse");
            expires = current_time + 45000;
        }
        if(current_time >= expires || !file_exists(base + "session.json")
            || (client != "" && !file_exists(base + "owner"))) {
            revoke();
            return;
        }
        SnapStringToFile("1", base + "alive");
    };

    static reply = function(_id, _result) {
        var _path = base + "response-" + _id;
        SnapStringToFile(json_stringify(_result), _path + ".tmp");
        file_rename(_path + ".tmp", _path + ".json");
    };

    static poll = function() {
        if(!managed) {
            heartbeat();
            if(!enabled) return;
        }
        if(pendingSave != undefined) {
            if(objManager.pendingSaveRequestId != pendingSave.saveId) {
                reply(pendingSave.id, {ok: false, error: "The editor cancelled the pending save."});
                pendingSave = undefined;
            }
            return;
        }
        var _request = base + "request.json";
        if(!file_exists(_request)) return;
        var _claimed = base + "running.json";
        file_rename(_request, _claimed);
        if(!file_exists(_claimed)) return;
        var _id = "";
        try {
            var _message = json_parse(SnapStringFromFile(_claimed));
            file_delete(_claimed);
            _id = _message.id;
            if(!is_string(_id) || _id == "" || string_digits(_id) != _id) return;
            if(_message.protocol != 1) throw "Incompatible DyNode MCP bridge protocol.";
            if(!managed) {
                var _client = _message[$ "client"];
                if(_message[$ "sessionId"] != sessionId || !is_string(_client) || _client == ""
                    || !file_exists(base + "owner") || SnapStringFromFile(base + "owner") != _client)
                    throw "MCP session no longer authorized.";
                if(_message.action == "attach" && client == "") {
                    client = _client;
                    expires = current_time + 45000;
                    announcement_play(i18n_get("mcp_connected", [sessionId]), 6000);
                    reply(_id, {ok: true, data: {sessionId: sessionId, chart: mcp_chart_summary()}});
                    return;
                }
                if(client != _client) throw "Attach to the shared chart first.";
                if(_message.action == "open" || _message.action == "create")
                    throw "An attached session cannot replace the open project. Detach first.";
            }
            var _args = _message.args;
            var _consoleJob = _message.action == "command" && _args.name == "dynaria";
            if(!managed && _consoleJob) throw "Use the typed Dynaria job actions in shared sessions.";
            if(objManager.dynariaJobs.active && !_consoleJob && !array_contains(
                ["get", "list", "locate", "context", "dynaria_status", "dynaria_cancel", "export"], _message.action))
                throw "Wait for the current Dynaria job or cancel it.";
            switch(_message.action) {
                case "dynaria_query":
                    if(!array_contains(["cache", "environment", "midi", "stem"], _args.kind))
                        throw "Unknown Dynaria query.";
                    var _query = objManager.dynariaJobs.submit(_args, _args.kind, _id);
                    if(!managed) submitted = _query.jobId;
                    return;
                case "create":
                case "open":
                    if(global.isSaving) throw "Wait for the current save to finish.";
                    if(!_args.replaceCurrent && (hasChart || objManager.projectPath != ""
                        || objManager.musicPath != "" || dyc_get_note_count() > 0 || dyc_get_timingpoints_count() > 0))
                        throw "A chart is already open. Save it first or set replaceCurrent to true.";
                    if(_message.action == "create") mcp_create_chart(base, _args);
                    else if(!project_load(_args.path, false)) throw "DyNode could not open the chart. Check the file format and contents.";
                    hasChart = true;
                    if(_args[$ "audioPath"] != undefined) mcp_load_audio(_args.audioPath);
                    editor_set_editmode(4);
                    break;
                case "save":
                    if(file_exists(_args.path) && !_args.overwrite) throw "Choose a new .dyn path or set overwrite to true.";
                    if(!project_save_as(_args.path, false)) throw "The editor could not start the save. Check the path or wait for the pending save.";
                    pendingSave = {id: _id, saveId: objManager.pendingSaveRequestId, path: _args.path};
                    return;
                default:
                    var _data = mcp_chart_action(_message.action, _args);
                    if(!managed && array_contains(["dynaria_submit", "dynaria_analyze"], _message.action))
                        submitted = _data.jobId;
                    reply(_id, {ok: true, data: _data});
                    return;
            }
            reply(_id, {ok: true, data: mcp_chart_summary()});
        } catch(_error) {
            if(file_exists(_claimed)) file_delete(_claimed);
            if(_id != "" && is_string(_id) && string_digits(_id) == _id)
                reply(_id, {ok: false, error: is_struct(_error) ? _error.message : string(_error)});
        }
    };

    static on_save = function(_event) {
        if(pendingSave == undefined || _event.requestId != pendingSave.saveId) return;
        var _save = pendingSave;
        pendingSave = undefined;
        if(_event.status < 0) reply(_save.id, {ok: false, error: string(_event.content)});
        else reply(_save.id, {ok: true, data: {path: _save.path}});
    };
}

/// @description Grant or revoke one local MCP connection for the active project.
function CommandMcp() : CommandSignature("mcp") constructor {
    add_variant(0, 1, "Show sharing status, invite one client or revoke access.");

    static execute = function(_args, _variant) {
        command_check_in_editor();
        if(!instance_exists(objManager)) throw "Editor unavailable.";
        var _bridge = objManager.mcpBridge;
        var _mode = array_length(_args) ? string_lower(_args[0]) : "status";
        if(_mode == "status" || _mode == "start") { with(objConsole) quickCommand = false; }
        if(_bridge.managed) {
            if(_mode != "status") throw console_english("mcp_managed");
            console_echo(console_english("mcp_managed"));
            return;
        }
        switch(_mode) {
            case "start": _bridge.invite(); break;
            case "stop": _bridge.revoke(); break;
            case "status": break;
            default: throw "Use .mcp [start|status|stop].";
        }
        var _key = !_bridge.enabled ? "mcp_stopped" : (_bridge.client == "" ? "mcp_listening" : "mcp_connected");
        console_echo(console_english(_key, [_bridge.sessionId]));
    };
}

/// @description Initialize a fresh project through the native DYN loader.
function mcp_create_chart(_base, _args) {
    var _seed = _base + "new.dyn";
    var _project = {
        version: VERSION,
        formatVersion: 1,
        metadata: {},
        charts: [{
            metadata: _args.metadata,
            path: {music: "", video: "", image: ""},
            notes: [],
            timingPoints: [_args.timing]
        }]
    };
    SnapStringToFile(json_stringify(_project), _seed);
    var _loaded = dyc_project_load(_seed) == 0;
    file_delete(_seed);
    if(!_loaded) throw "DyNode could not initialize a blank project.";
    map_reset(true);
    objManager.projectTime = 0;
    note_sort_all(true);
}

/// @description Attach a local audio file using the editor's normal playback loader.
function mcp_load_audio(_path) {
    music_load(_path);
    if(is_undefined(objMain.music) || objMain.chartMusicFile != _path)
        throw "The chart is open, but DyNode could not load its audio. Use set_chart with a supported audio file.";
}

/// @description Return chart metadata, notation time anchors, media, and editor defaults.
function mcp_chart_summary() {
    var _timing = [];
    var _timingPoints = dyc_get_timingpoints();
    for(var _i = 0; _i < array_length(_timingPoints); _i++) {
        var _point = _timingPoints[_i];
        array_push(_timing, {
            offsetMs: _point.time, bpm: _point.get_bpm(), meter: _point.meter,
            bar: time_to_bar_dyn(_point.time, _point.time)
        });
    }
    return {
        projectPath: objManager.projectPath,
        audioPath: is_undefined(objMain.music) ? "" : objMain.chartMusicFile,
        audioDurationMs: objMain.musicLength,
        metadata: dyc_chart_get_metadata(),
        division: editor_get_div(),
        timing: _timing
    };
}

/// @description Describe a visible note without its internal Hold tail.
function mcp_note_data(_note) {
    var _tail = _note.time + _note.lastTime;
    return {
        id: _note.noteID, type: ["tap", "chain", "hold"][_note.noteType],
        face: ["front", "left", "right"][_note.side],
        at: mcp_bar_position(_note.time), timeMs: _note.time,
        position: _note.position, width: _note.width,
        until: _note.noteType == NOTE_TYPE.HOLD ? mcp_bar_position(_tail) : undefined,
        endMs: _note.noteType == NOTE_TYPE.HOLD ? _tail : undefined
    };
}

/// @description Convert milliseconds back to a bar and fractional measure.
function mcp_bar_position(_time) {
    if(timing_point_count() == 0) return undefined;
    var _value = time_to_bar_dyn(_time, _time + 0.0000001);
    var _bar = floor(_value);
    return {bar: _bar, fraction: _value - _bar};
}

/// @description Read a page of notes by head time, excluding internal Hold tails.
function mcp_list_notes(_args) {
    note_sort_all(true);
    var _items = [];
    var _matched = 0;
    var _start = _args[$ "from"] == undefined ? 0 : dyc_get_note_index_lowerbound(editor_note_time(_args.from));
    var _end = _args[$ "to"] == undefined ? dyc_get_note_count() : dyc_get_note_index_lowerbound(editor_note_time(_args.to));
    for(var _i = _start; _i < _end; _i++) {
        var _note = dyc_get_note_at_index_direct(_i);
        if(_note.noteType == NOTE_TYPE.SUB || (_args[$ "side"] != undefined && _note.side != _args.side)) continue;
        if(_matched >= _args.offset && array_length(_items) < _args.limit) array_push(_items, mcp_note_data(_note));
        _matched++;
    }
    var _next = _args.offset + array_length(_items);
    return {notes: _items, total: _matched, nextOffset: _next < _matched ? _next : undefined};
}

/// @description Get an editable note head from this session.
function mcp_note_by_id(_id) {
    var _note = dyc_get_note(_id);
    if(_note == undefined || _note.noteType == NOTE_TYPE.SUB) throw $"Unknown note ID {_id}. List the current chart's notes again.";
    return _note;
}

/// @description Count playable notes; Hold tails share the head's note.
function mcp_count_notes() {
    var _count = 0;
    for(var _i = 0, _total = dyc_get_note_count(); _i < _total; _i++) {
        if(dyc_get_note_at_index_direct(_i).noteType != NOTE_TYPE.SUB) _count++;
    }
    return _count;
}

/// @description Validate the entire batch before applying ordinary note edits.
function mcp_edit_notes(_args) {
    var _prepared = [];
    for(var _i = 0; _i < array_length(_args.notes); _i++) {
        var _edit = _args.notes[_i];
        var _note = _args.op == "add" ? new sNoteProp({noteType: _edit.type}) : mcp_note_by_id(_edit.id);
        if(_edit[$ "at"] != undefined) _note.time = editor_note_time(_edit.at);
        if(_edit[$ "side"] != undefined) _note.side = _edit.side;
        if(_edit[$ "position"] != undefined) _note.position = _edit.position;
        if(_edit[$ "width"] != undefined) _note.width = _edit.width;
        if(_edit[$ "until"] != undefined) {
            if(_note.noteType != NOTE_TYPE.HOLD) throw "The until field applies to Hold notes only.";
            _note.lastTime = editor_note_time(_edit.until) - _note.time;
            if(_note.lastTime < 0) throw "A Hold must end at or after its head.";
        }
        array_push(_prepared, _note);
    }
    var _ids = [];
    for(var _i = 0; _i < array_length(_prepared); _i++) {
        var _note = _prepared[_i];
        switch(_args.op) {
            case "add": _note = build_note(_note, true); break;
            case "update": dyc_update_note(_note, true); break;
            case "delete": note_delete(_note.noteID, true); break;
        }
        array_push(_ids, _note.noteID);
    }
    note_sort_all(true);
    return {affected: array_length(_ids), ids: _ids};
}

/// @description Upsert or remove Timing points without moving existing audio timestamps.
function mcp_edit_timing(_args) {
    var _time = _args.offsetMs;
    var _before = undefined;
    var _timing = dyc_get_timingpoints();
    for(var _i = 0; _i < array_length(_timing); _i++) {
        if(abs(_timing[_i].time - _time) < 1) {
            _before = _timing[_i];
            break;
        }
    }
    if(_args.op == "delete") {
        if(_before == undefined) throw "No Timing point at that offset. Read the current chart for exact offsets.";
        if(dyc_timingpoints_delete_at(_before.time) < 0) throw "DyNode could not delete the Timing point.";
        operation_step_add(OPERATION_TYPE.TPREMOVE, _before, -1);
    } else if(_before != undefined) {
        var _after = new sTimingPoint(_before.time, bpm_to_mspb(_args.bpm), _args.meter);
        if(dyc_timingpoints_change(_before.time, _after) < 0) throw "DyNode rejected the Timing point.";
        operation_step_add(OPERATION_TYPE.TPCHANGE, _before, _after);
    } else if(!timing_point_add(_time, bpm_to_mspb(_args.bpm), _args.meter, true)) {
        throw "DyNode rejected the Timing point.";
    }
    return mcp_chart_summary();
}

/// @description Run an allowlisted built-in command with an explicit note scope.
function mcp_run_command(_args) {
    var _name = _args.name;
    var _command = global.console.find_command(_name);
    switch(_name) {
        case "width": case "position": case "side": case "time": case "center":
        case "snap": case "duplicate": case "deduplicate": case "expr":
        case "linear": case "cosine": case "cubic": case "catrom":
        case "fix": case "randomize": case "purge": case "dynaria": break;
        default: throw "Unknown MCP chart command.";
    }
    var _curve = array_contains(["linear", "cosine", "cubic", "catrom"], _name);
    var _selected = [];
    if(_args[$ "ids"] != undefined) {
        for(var _i = 0; _i < array_length(_args.ids); _i++) array_push(_selected, mcp_note_by_id(_args.ids[_i]));
    }
    if(_curve) {
        if(array_length(_selected) < 2) throw "Select two or more anchors for curve sampling.";
        var _times = {};
        for(var _i = 0; _i < array_length(_selected); _i++) {
            var _anchor = _selected[_i];
            if(_anchor.side != _selected[0].side) throw "Curve anchors must be on one face.";
            var _time_key = json_stringify(_anchor.time);
            if(variable_struct_exists(_times, _time_key)) throw "Curve anchors must have distinct times.";
            _times[$ _time_key] = true;
        }
    }
    if(_curve || _name == "duplicate" || _name == "snap") command_check_has_timing();
    var _values = _args.values;
    if(_name == "time") _values = [string_format(editor_note_time(_args.at), 0, 10)];
    if(_name == "expr" && _values[0] == "") throw "Provide a non-empty expression.";
    var _variant = _command.match_variant(array_length(_values));
    if(_variant == undefined) throw "Invalid arguments for the requested command.";

    if(editor_get_editmode() != 4) editor_set_editmode(4);
    note_select_reset();
    for(var _i = 0; _i < array_length(_selected); _i++) {
        var _id = _selected[_i].noteID;
        note_activate(_id);
        var _instance = note_get_instance(_id);
        if(instance_exists(_instance)) _instance.select();
    }
    objEditor.editorSelectCount = array_length(_selected);
    var _before = mcp_count_notes();
    var _messages = global.console.messages;
    global.console.messages = [];
    var _output = [];
    try {
        _command.execute(_values, _variant);
        for(var _i = 0; _i < array_length(global.console.messages); _i++) {
            var _entry = global.console.messages[_i];
            if(_entry.level == "error") throw _entry.text;
            array_push(_output, _entry.text);
        }
    } finally {
        global.console.messages = array_concat(_messages, global.console.messages);
        var _extra = array_length(global.console.messages) - global.console.maxMessages;
        if(_extra > 0) array_delete(global.console.messages, 0, _extra);
        note_sort_all(true);
    }
    return {command: _name, targetedNotes: array_length(_selected), noteCountDelta: mcp_count_notes() - _before, messages: _output};
}

/// @description Snapshot one chart on the editor thread for MCP statistics, without Python.
function mcp_context(_args) {
    var _chart = mcp_chart_summary();
    var _hasRange = _args[$ "from"] != undefined || _args[$ "fromMs"] != undefined;
    var _span = _hasRange ? editor_note_range(_args) : undefined;
    var _padding = _args[$ "surroundingBars"] ?? 0;
    var _first = array_length(_chart.timing) > 0 ? _chart.timing[0].offsetMs : 0;
    var _left = min(0, _first);
    var _right = max(0, _chart.audioDurationMs);
    if(_hasRange) {
        _left = min(_span.startMs, max(_left, time_add_bar_delta_dyn(_span.startMs, -_padding)));
        _right = time_add_bar_delta_dyn(_span.endMs, _padding);
        if(_chart.audioDurationMs > 0) _right = min(_right, _chart.audioDurationMs);
        _right = max(_right, _span.endMs);
    }
    var _rows = [];
    note_sort_all(true);
    for(var _i = 0, _count = dyc_get_note_count(); _i < _count; _i++) {
        var _n = dyc_get_note_at_index_direct(_i);
        if(_n.noteType == NOTE_TYPE.SUB) continue;
        var _tail = _n.time + _n.lastTime;
        if(_hasRange) {
            if(_n.time >= _right || (_n.time < _left && _tail <= _left)) continue;
        } else {
            _left = min(_left, _n.time);
            _right = max(_right, _tail, _n.time + 1);
        }
        array_push(_rows, [_n.time, _tail, _n.side, _n.noteType]);
    }
    if(!_hasRange) _span = {startMs: _left, endMs: _right};
    var _jobs = objManager.dynariaJobs;
    return {chart: _chart, range: _span, outerStartMs: _left, outerEndMs: _right, rows: _rows,
        dynaria: {active: _jobs.active, workerWarm: _jobs.warm,
            lastCacheCheck: _jobs.cacheAudio == _chart.audioPath ? _jobs.lastCache : undefined}};
}

/// @description Dispatch a typed MCP chart operation.
function mcp_chart_action(_action, _args) {
    switch(_action) {
        case "get": return mcp_chart_summary();
        case "context": return mcp_context(_args);
        case "dynaria_analyze":
            if(!array_contains(["prepare", "timing"], _args.kind)) throw "Unknown Dynaria analysis.";
            return objManager.dynariaJobs.submit(_args, _args.kind);
        case "dynaria_release":
            objManager.dynariaJobs.stop();
            return {released: true};
        case "replace_range": return editor_replace_range(editor_note_range(_args), _args.notes);
        case "dynaria_submit": return objManager.dynariaJobs.submit(_args);
        case "dynaria_status": return objManager.dynariaJobs.check(_args.jobId);
        case "dynaria_cancel": return objManager.dynariaJobs.cancel(_args.jobId);
        case "locate":
            command_check_has_timing();
            var _points = [];
            for(var _i = 0; _i < array_length(_args.points); _i++) {
                var _point = _args.points[_i];
                var _time = _point[$ "at"] == undefined ? _point.timeMs : editor_note_time(_point.at);
                array_push(_points, {at: mcp_bar_position(_time), timeMs: _time});
            }
            return {points: _points};
        case "list": return mcp_list_notes(_args);
        case "notes": return mcp_edit_notes(_args);
        case "timing": return mcp_edit_timing(_args);
        case "import_osu":
            var _before = _args.importHitObjects ? mcp_count_notes() : 0;
            // Require a source tempo map; leave the chart and its existing notes in place.
            var _flags = (_args.replaceTiming << 1) | 8;
            if(DyCore_import_chart_file(_args.path, _args.importHitObjects, true, _flags) != 0)
                throw "Could not import this .osu file. Check the beatmap header and its uninherited Timing points.";
            note_sort_all(true);
            var _chart = mcp_chart_summary();
            _chart.importedNotes = _args.importHitObjects ? mcp_count_notes() - _before : 0;
            return _chart;
        case "command": return mcp_run_command(_args);
        case "undo":
        case "redo":
            var _pointer = objEditor.operationPointer;
            if(_action == "undo") operation_undo();
            else operation_redo();
            note_sort_all(true);
            return {changed: objEditor.operationPointer != _pointer};
        case "set":
            if(_args[$ "audioPath"] != undefined) mcp_load_audio(_args.audioPath);
            if(_args[$ "division"] != undefined) objEditor.set_div(_args.division, false);
            var _metadata = dyc_chart_get_metadata();
            var _keys = variable_struct_get_names(_args.metadata);
            for(var _i = 0; _i < array_length(_keys); _i++) _metadata[$ _keys[_i]] = _args.metadata[$ _keys[_i]];
            dyc_chart_set_metadata(_metadata);
            return mcp_chart_summary();
        case "export":
            command_check_has_timing();
            if(file_exists(_args.path) && !_args.overwrite) throw "Choose a new .xml path or set overwrite to true.";
            if(dyc_chart_export_xml(_args.path, _args.format == "dym", _args.fixErrorMs) < 0)
                throw "DyNode could not export this chart. Check the destination and Timing settings.";
            return {path: _args.path, format: _args.format};
        default: throw "Unknown DyNode MCP action.";
    }
}
