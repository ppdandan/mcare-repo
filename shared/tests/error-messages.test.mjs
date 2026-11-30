import assert from "node:assert/strict";
import { test } from "node:test";
import { userFacingErrorMessage } from "../error-messages.ts";

test("weekend errors map to weekday guidance", () => {
  assert.match(userFacingErrorMessage(new Error("Weekend appointment bookings are not allowed"), "fb"), /Monday to Friday/);
});

test("double-booking code 23P01 maps to slot-taken guidance", () => {
  assert.match(userFacingErrorMessage({ code: "23P01", message: "exclusion violation" }, "fb"), /no longer available/);
});

test("auth failures never leak raw messages", () => {
  assert.equal(userFacingErrorMessage(new Error("invalid login credentials"), "fb"), "The email address or password is incorrect.");
});

test("unknown errors return the fallback", () => {
  assert.equal(userFacingErrorMessage(new Error("something odd"), "Try again."), "Try again.");
  assert.equal(userFacingErrorMessage(null, "Try again."), "Try again.");
});
