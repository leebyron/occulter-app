import { test } from "node:test";
import assert from "node:assert/strict";
import { appendFileSync, writeFileSync, cpSync, existsSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { build } from "./build.mjs";

test("published URLs follow content changes through CSS and the halo preload", t => {
  const root = mkdtempSync(join(tmpdir(), "occulter-"));
  t.after(() => rmSync(root, {recursive:true}));
  const source = join(root,"src"), output = join(root,"dist");
  cpSync(new URL("./public/", import.meta.url), source, {recursive:true});
  const read = path => readFileSync(join(output, path), "utf8");
  function render() {
    build(source, output);
    const html = read("index.html");
    const privacy = read("privacy.html");
    const faq = html.match(/<\/article>\s*<section class="faq"[^>]*>([\s\S]*?)<\/section>\s*<footer>/);
    assert.ok(faq);
    assert.equal(faq[1].match(/<details>\s*<summary>.+?<\/summary>\s*<p>.+?<\/p>\s*<\/details>/g)?.length, 5);
    assert.match(html, /<footer>[\s\S]*href="\/privacy">Privacy<\/a>/);
    assert.match(privacy, /href="\/"/);
    assert.doesNotMatch(privacy, /<script/i);
    assert.match(read("_headers"), /\/privacy\s+Cache-Control: [^\n]*no-transform/);
    const halo = html.match(/rel="preload" href="([^"]+)"/)[1];
    const css = html.match(/rel="stylesheet" href="([^"]+)"/)[1];
    assert.ok(read(css).includes(halo));
    for (const url of (html + privacy + read(css)).match(/\/assets\/[\w.-]+/g)) {
      assert.match(url, /\.[a-f0-9]{16}\./);
      assert.ok(existsSync(join(output,url)));
    }
    const font = read(css).match(/url\((\/assets\/fraunces\.[a-f0-9]{16}\.woff2)\)/)[1];
    assert.match(read("_headers"), /font-src 'self';/);
    return { halo, css, font };
  }
  const first = render();
  assert.deepEqual(render(), first);
  appendFileSync(join(source,"corona.webp"), "changed");
  const next = render();
  assert.notEqual(next.halo, first.halo);
  assert.notEqual(next.css, first.css);
  assert.equal(next.font, first.font);
  appendFileSync(join(source,"fraunces.woff2"), "changed");
  const updated = render();
  assert.notEqual(updated.font, next.font);
  assert.notEqual(updated.css, next.css);
  assert.match(read("_headers"), /\/assets\/\*\s+Cache-Control: public, max-age=31536000, immutable/);
});

test("the demo starts with Hide Screen available and both submenus in app order", () => {
  const html = readFileSync(new URL("./public/index.html", import.meta.url), "utf8");
  assert.match(html, /<button class="hide">Hide Screen/);
  assert.match(html, /aria-controls="durations"/);
  assert.match(html, /disabled class="after"[^>]*aria-controls="delays"/);
  const options = name => [...html.matchAll(new RegExp('data-' + name + '="([^"]+)">([^<]+)', 'g'))]
    .map(([, value, label]) => [value, label.trim()]);
  assert.deepEqual(options("duration"), [
    ["-1", "Always"], ["5", "5m"], ["15", "15m"], ["30", "30m"],
    ["60", "1h"], ["360", "6h"], ["until", "Until"], ["0", "Off"],
  ]);
  assert.deepEqual(options("delay"), [
    ["away", "Walking Away"], ["1", "1 min"], ["5", "5 min"], ["10", "10 min"], ["30", "30 min"], ["0", "Off"],
  ]);
});

test("About Occulter ships in the initial HTML with the published version", t => {
  const root = mkdtempSync(join(tmpdir(), "occulter-version-"));
  t.after(() => rmSync(root, {recursive:true}));
  const source = join(root, "src"), output = join(root, "dist");
  cpSync(new URL("./public/", import.meta.url), source, {recursive:true});
  for (const tag of ["v0.126", "v1.2.3"]) {
    writeFileSync(join(source, "version.txt"), tag + "\n");
    build(source, output);
    const html = readFileSync(join(output, "index.html"), "utf8");
    assert.ok(html.includes(`About Occulter… <span class="version">${tag}</span>`));
    const demo = html.match(/src="(\/assets\/demo\.[a-f0-9]+\.js)"/)[1];
    assert.doesNotMatch(readFileSync(join(output, demo), "utf8"), /\/version/);
  }
  for (const tag of ["", "v1.0-beta", "v1.2<script>"]) {
    writeFileSync(join(source, "version.txt"), tag);
    assert.throws(() => build(source, output), /Invalid release tag/);
  }
});
