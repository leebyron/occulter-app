import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";

const script = readFileSync(new URL("./public/download.js", import.meta.url), "utf8");
const page = readFileSync(new URL("./public/index.html", import.meta.url), "utf8");

async function selected(userAgentData, maxTouchPoints = 0) {
  let destination;
  const menu = {
    addEventListener() {},
    matches: () => false,
    querySelector(selector) {
      if (selector === "summary") return {};
      const href = selector.match(/href="([^"]+)"/)[1];
      return page.includes(`href="${href}"`) ? { href } : null;
    },
    replaceWith(link) { destination = link.href; },
  };
  const document = {
    addEventListener() {},
    querySelector: () => menu,
    createElement: () => ({ setAttribute() {}, querySelector: () => ({}) }),
  };
  const navigator = { userAgentData, maxTouchPoints, platform: "MacIntel",
    userAgent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)" };
  await runInNewContext(script, { document, navigator });
  return destination;
}

test("only explicit desktop Mac architecture hints replace the chooser with a ZIP link", async () => {
  const mac = architecture => ({ platform: "macOS", getHighEntropyValues: async () => ({ architecture }) });
  assert.match(page, /<details class="downloads">[\s\S]*<summary class="download">/);
  assert.equal(await selected(mac("arm")), "/download/arm64");
  assert.equal(await selected(mac("x86")), "/download/x86_64");
  assert.equal(await selected(mac("unknown")), undefined);
  assert.equal(await selected(undefined), undefined);
  assert.equal(await selected({ platform: "macOS", getHighEntropyValues: async () => { throw Error(); } }), undefined);
  assert.equal(await selected(mac("arm"), 5), "/release");
  assert.equal(await selected({ ...mac("x86"), platform: "Windows" }), "/release");
});
