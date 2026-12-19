import { describe, it } from "node:test";
import assert from "node:assert/strict";
import { getSafeReturnPath } from "../src/utils/authRedirect.ts";

void describe("Post-login return path", () => {
  void it("keeps a protected destination with its query string", () => {
    assert.equal(
      getSafeReturnPath("/branch-id/inventory?stockStatus=low"),
      "/branch-id/inventory?stockStatus=low",
    );
  });

  void it("accepts a router location object", () => {
    assert.equal(
      getSafeReturnPath({ pathname: "/branch-id/order", search: "?page=2", hash: "#top" }),
      "/branch-id/order?page=2#top",
    );
  });

  void it("rejects external, relative and auth paths", () => {
    assert.equal(getSafeReturnPath("https://example.com"), null);
    assert.equal(getSafeReturnPath("//example.com"), null);
    assert.equal(getSafeReturnPath("branch-id"), null);
    assert.equal(getSafeReturnPath("/login"), null);
    assert.equal(getSafeReturnPath("/signup"), null);
    assert.equal(getSafeReturnPath("/forgot-password"), null);
    assert.equal(getSafeReturnPath(undefined), null);
  });
});
