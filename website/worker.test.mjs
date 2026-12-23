import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import worker, { destinations } from "./worker.mjs";

const page = readFileSync(new URL("./public/index.html", import.meta.url), "utf8");
const req = (path, method = "GET") => new Request("https://occulter.app" + path, { method });
for (const [path, url] of destinations) {
  test(path + " has a fixed target and counts only GET by path", () => {
    assert.ok(page.includes('href="' + path + '"'));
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
