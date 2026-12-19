import { describe, it } from "node:test";
import assert from "node:assert/strict";
import { formatOrderExactTime, formatOrderTimeAgo } from "../src/utils/orderDates.ts";

void describe("Order dates", () => {
  const now = new Date("2026-12-09T12:00:00Z").getTime();

  void it("formats recent order timestamps as relative French time", () => {
    assert.equal(formatOrderTimeAgo("2026-12-09T11:55:00Z", now), "il y a 5 minutes");
    assert.equal(formatOrderTimeAgo("2026-12-09T10:00:00Z", now), "il y a 2 heures");
  });

  void it("handles absent and invalid timestamps explicitly", () => {
    assert.equal(formatOrderTimeAgo(null, now), "Date indisponible");
    assert.equal(formatOrderExactTime("not-a-date"), "Date indisponible");
  });

  void it("formats exact order timestamps for the details view", () => {
    assert.match(formatOrderExactTime("2026-12-09T12:00:00Z"), /9 déc\. 2026/);
  });
});
