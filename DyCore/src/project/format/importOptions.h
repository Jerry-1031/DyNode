#pragma once

struct ChartImportOptions {
    bool clearNotes = false;
    bool resetTiming = false;
    // A side-loaded chart starts a new editor session, invalidating unread
    // saves.
    bool newProject = false;
    // Require a source tempo map before replacing the editor's Timing.
    bool requireTiming = false;
};
