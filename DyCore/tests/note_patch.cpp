#include <doctest/doctest.h>

#include "notePoolManager.h"

TEST_CASE("Range edits preserve IDs and reject invalid batches without deleting notes") {
    auto& pool = get_note_pool_manager();
    pool.clear_notes();
    Note old{0, 2, 100, 1, 2, 125, 0, "old", "end"};
    Note tap{1, 0, 150, 2, 3, 0, 0, "tap", ""};
    Note other{2, 0, 300, 2, 2, 0, 0, "outside", ""};
    pool.patch_notes({}, {old, other});
    CHECK_THROWS(pool.patch_notes({"old"}, {tap, tap}));
    CHECK_THROWS(pool.patch_notes({"old"}, {tap, other}));
    CHECK_THROWS(pool.patch_notes({"old", "old"}, {tap}));
    CHECK_THROWS(pool.patch_notes({"end"}, {tap}));
    CHECK_THROWS(pool.patch_notes({"old", "missing"}, {tap}));
    CHECK(pool.get_note_count() == 3);
    CHECK(pool.get_note("old").subNoteID == "end");
    CHECK_FALSE(pool.note_exists("tap"));
    for (int i = 0; i < 3; ++i) {
        pool.patch_notes({"old"}, {tap});
        pool.array_sort_request();
        CHECK(pool.get_note_count() == 2);
        CHECK_FALSE(pool.note_exists("end"));
        CHECK(pool.get_note("outside").time == 300);
        pool.patch_notes({"tap"}, {old});
        pool.array_sort_request();
        CHECK(pool.get_note_count() == 3);
        CHECK(pool.get_note("end").subNoteID == "old");
        CHECK(pool.get_note("end").time == 225);
    }
    pool.clear_notes();
}
