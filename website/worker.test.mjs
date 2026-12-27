import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import worker, { destinations } from "./worker.mjs";

const page = readFileSync(new URL("./public/index.html", import.meta.url), "utf8");
const req = (path, method = "GET") => new Request("https://occulter.app" + path, { method });
for (const [path, url] of destinations) {
  if (path.startsWith("/download/")) continue;
  test(path + " has a fixed target and counts only GET by path", async () => {
    const points = [];
    const env = { REDIRECTS: { writeDataPoint: point => points.push(point) } };
    const response = await worker.fetch(req(path + "?next=https://example.org"), env);
    assert.equal(response.status, 307);
    assert.equal(response.headers.get("location"), url);
    assert.equal(new URL(url).hostname, "github.com");
    assert.equal(response.headers.get("cache-control"), "no-store");
    assert.equal((await worker.fetch(req(path,"HEAD"), env)).status, 307);
    assert.equal((await worker.fetch(req(path,"POST"), env)).status, 405);
    assert.deepEqual(points,[{ indexes: [path], blobs: [path] }]);
    assert.equal((await worker.fetch(req(path), {})).status, 307);
  });
}
test("other paths use static assets", async () => {
  const request = req("/missing");
  assert.equal(await worker.fetch(request, { ASSETS: { fetch: r => r } }), request);
});

test("each architecture uses the latest final DMG and counts GET only", async t => {
  const repo = "https://github.com/leebyron/occulter-app";
  let tag = "v1.2.3";
  const calls = [];
  t.mock.method(globalThis, "fetch", async (url, options) => {
    calls.push([url, options.method, options.redirect]);
    if (!tag) throw new Error("offline");
    return Response.redirect(repo + "/releases/tag/" + tag);
  });
  const points = [];
  const env = { REDIRECTS: { writeDataPoint: point => points.push(point) } };
  const get = async (arch, method = "GET") =>
    (await worker.fetch(req("/download/" + arch + "?ignored", method), env)).headers.get("location");
  for (const arch of ["arm64", "x86_64"]) {
    const path = "/download/" + arch;
    assert.ok(page.includes(`href="${path}"`));
    const url = repo + "/releases/download/v1.2.3/Occulter-1.2.3-" + arch + ".dmg";
    assert.equal(await get(arch), url);
    assert.equal(await get(arch, "HEAD"), url);
    assert.equal(await get(arch, "POST"), null);
    assert.deepEqual(points.shift(), { indexes: [path], blobs: [path] });
    assert.equal(points.length, 0);
  }
  assert.deepEqual(calls, Array(4).fill([repo + "/releases/latest", "HEAD", "manual"]));
  tag = "v0.123";
  assert.equal(await get("x86_64"), repo + "/releases/download/v0.123/Occulter-0.123-x86_64.zip");
  tag = "v0.124";
  assert.equal(await get("arm64"), repo + "/releases/download/v0.124/Occulter-0.124-arm64.dmg");
  tag = "v0.113";
  assert.equal(await get("arm64"), repo + "/releases/download/v0.113/Occulter-0.113-arm64.zip");
  assert.equal(await get("x86_64"), repo + "/blob/main/agents/testing.md#build-from-source");
  for (tag of ["v1.2-rc", "v1.2/other", ""]) {
    assert.equal(await get("arm64"), repo + "/releases/latest");
  }
});

test("the static asset router passes every redirect through the Worker", async () => {
  const config = JSON.parse(readFileSync(new URL("./wrangler.jsonc", import.meta.url), "utf8"));
  assert.deepEqual(new Set(config.assets.run_worker_first), new Set(["/version", ...destinations.keys()]));
});

test("homepage links resolve to known redirects or the privacy page", async () => {
  for (const [, path] of page.matchAll(/<a [^>]*href="(\/[^"]+)"/g)) {
    assert.ok(path === "/privacy" || destinations.has(path), path);
  }
});

test("demo version follows published tags without counting downloads or rebuilding", async t => {
  const repo = "https://github.com/leebyron/occulter-app";
  let tag = "v1.2";
  t.mock.method(globalThis, "fetch", async (url, options) => {
    assert.equal(url, repo + "/releases/latest");
    assert.equal(options.method, "HEAD");
    return Response.redirect(repo + "/releases/tag/" + tag);
  });
  const points = [];
  const env = { REDIRECTS: { writeDataPoint: point => points.push(point) } };
  const get = (method = "GET") => worker.fetch(req("/version", method), env);
  assert.match(page, /About Occulter… <span class="version"><\/span>/);
  assert.equal(await (await get()).text(), tag);
  tag = "v1.2.1";
  const response = await get();
  assert.equal(response.headers.get("cache-control"), "no-store");
  assert.equal(await response.text(), tag);
  assert.equal(await (await get("HEAD")).text(), "");
  assert.equal((await get("POST")).status, 405);
  tag = "v1.3-beta";
  assert.equal((await get()).status, 503);
  assert.deepEqual(points, []);
});
