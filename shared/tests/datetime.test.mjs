import assert from "node:assert/strict";
import { test } from "node:test";
import { manilaDateKey, addCalendarDays, weekdayForDateKey, manilaDateTimeIso } from "../datetime.ts";

test("manilaDateKey uses Asia/Manila, not UTC", () => {
  // 2026-01-01 16:30 UTC is 2026-01-02 00:30 in Manila.
  assert.equal(manilaDateKey("2026-01-01T16:30:00Z"), "2026-01-02");
  assert.equal(manilaDateKey("2026-01-01T15:59:00Z"), "2026-01-01");
});

test("manilaDateKey treats YYYY-MM-DD as a Manila calendar date", () => {
  assert.equal(manilaDateKey("2026-06-15"), "2026-06-15");
});

test("addCalendarDays rolls over month/year boundaries", () => {
  assert.equal(addCalendarDays("2026-01-31", 1), "2026-02-01");
  assert.equal(addCalendarDays("2026-12-31", 1), "2027-01-01");
  assert.equal(addCalendarDays("2026-03-01", -1), "2026-02-28");
});

test("weekdayForDateKey matches JS getUTCDay for Manila date keys", () => {
  assert.equal(weekdayForDateKey("2026-01-04"), 0); // Sunday
  assert.equal(weekdayForDateKey("2026-01-05"), 1); // Monday
  assert.equal(weekdayForDateKey("2026-01-10"), 6); // Saturday
});

test("manilaDateTimeIso converts Manila wall time to UTC ISO", () => {
  assert.equal(manilaDateTimeIso("2026-01-05", "10:00:00"), "2026-01-05T02:00:00.000Z");
});
