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
        } catch(_e) {
            if(queryId != "") stop();
            finish("failed", is_struct(_e) ? _e.message : string(_e));
        }
    };
}

/// @description Thin console entry point for the same job used by the editor bridge.
function CommandDynaria() : CommandSignature("dynaria") constructor {
    add_variant(1, 0, "dynaria status | cancel | stop");
    add_variant(3, -1, "dynaria [ms] from to difficulty [auto|base|giga] [midi] [confirm]");

    static execute = function(_args, _variant) {
        command_check_in_editor();
        if(!instance_exists(objManager)) throw "Editor unavailable.";
        var _jobs = objManager.dynariaJobs;
        var _mode = string_lower(_args[0]);
        if(array_length(_args) == 1) {
            switch(_mode) {
                case "status":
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
                default: throw "Use dynaria status, cancel or stop.";
            }
        }

        var _ms = _mode == "ms";
        var _first = _ms ? 1 : 0;
        if(array_length(_args) < _first + 3) throw "Specify start, end and difficulty.";
        for(var _i = _first; _i < _first + 3; _i++) command_arg_check_real(_args[_i]);
        var _start = real(_args[_first]);
        var _end = real(_args[_first + 1]);
        var _opts = {difficulty: real(_args[_first + 2])};
        var _params = _ms ? {fromMs: _start, toMs: _end} : {from: _start, to: _end};
        for(var _i = _first + 3; _i < array_length(_args); _i++) {
            var _arg = string_lower(_args[_i]);
            switch(_arg) {
                case "auto": case "base": case "giga": _opts.model = _arg; break;
                case "midi": _opts.enable_midi = true; break;
                case "confirm": _params.confirmTiming = true; break;
                default: throw "Unknown Dynaria option: " + _arg;
            }
        }
        _params.options = _opts;
        var _job = _jobs.submit(_params);
        console_echo(_job.message + " " + _job.jobId);
    };
}
