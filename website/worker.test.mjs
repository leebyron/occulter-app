import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import worker, { destinations } from "./worker.mjs";

const page = readFileSync(new URL("./public/index.html", import.meta.url), "utf8");
const req = (path, method = "GET") => new Request("https://occulter.app" + path, { method });
for (const [path, url] of destinations) {
  test(path + " has a fixed target and counts only GET by path", () => {
    const points = [];
    const env = { REDIRECTS: { writeDataPoint: point => points.push(point) } };
    const response = worker.fetch(req(path + "?next=https://example.org"), env);
    assert.equal(response.status, 307);
    assert.equal(response.headers.get("location"), url);
    assert.equal(new URL(url).hostname, "github.com");
    assert.equal(response.headers.get("cache-control"), "no-store");
    assert.equal(worker.fetch(req(path,"HEAD"), env).status, 307);
    assert.equal(worker.fetch(req(path,"POST"), env).status, 405);
    assert.deepEqual(points,[{ indexes: [path], blobs: [path] }]);
    assert.equal(worker.fetch(req(path), {}).status, 307);
  });
}
test("other paths use static assets", () => {
  const request = req("/missing");
  assert.equal(worker.fetch(request, { ASSETS: { fetch: r => r } }), request);
});

test("Mac download leads directly to the versioned ZIP even with an Intel-style UA", () => {
  const request = new Request("https://occulter.app/download", {
    headers: { "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15" },
  });
  const response = worker.fetch(request, { REDIRECTS: {writeDataPoint() {}} });
  assert.equal(response.headers.get("Location"), "https://github.com/leebyron/occulter-app/releases/download/v0.113/Occulter-0.113-arm64.zip");
  assert.match(page, /href="\/download"/);
});

test("the static asset router passes every redirect through the Worker", () => {
  const config = JSON.parse(readFileSync(new URL("./wrangler.jsonc", import.meta.url), "utf8"));
  assert.deepEqual(new Set(config.assets.run_worker_first), new Set(destinations.keys()));
});

test("homepage links resolve to known redirects or the privacy page", () => {
  for (const [, path] of page.matchAll(/<a [^>]*href="(\/[^"]+)"/g)) {
    assert.ok(path === "/privacy" || destinations.has(path), path);
  }
});
