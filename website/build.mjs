// Publish immutable files under content-based URLs. Process CSS after its
// dependencies so a changed dependency also changes the URL of its stylesheet.
import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { join, parse } from "node:path";
import { fileURLToPath } from "node:url";

export function build(source, output) {
  const files = readdirSync(source);
  const urls = new Map();
  const read = name => readFileSync(join(source, name));
  const version = read("version.txt").toString().trim();
  if (!/^v\d+\.\d+(?:\.\d+)?$/.test(version)) throw new Error("Invalid release tag in version.txt");
  function rewrite(name) {
    return read(name).toString().replace(/\/[\w.-]+\.(?:webp|png|woff2|css|js)\b/g, path => {
      if (!urls.has(path)) throw new Error(`Unknown asset in ${name}: ${path}`);
      return urls.get(path);
    });
  }
  function emit(name, data) {
    const hash = createHash("sha256").update(data).digest("hex").slice(0, 16);
    const file = parse(name);
    const path = `assets/${file.name}.${hash}${file.ext}`;
    writeFileSync(join(output, path), data);
    urls.set("/" + name, "/" + path);
  }
  mkdirSync(join(output, "assets"), { recursive:true });
  for (const name of files.filter(n => /\.(png|webp|woff2|js)$/.test(n))) emit(name, read(name));
  for (const name of files.filter(n => n.endsWith(".css"))) emit(name, rewrite(name));
  writeFileSync(join(output, "index.html"), rewrite("index.html").replace("{{version}}", version));
  writeFileSync(join(output, "privacy.html"), rewrite("privacy.html"));
  writeFileSync(join(output, "_headers"), read("_headers"));
  for (const name of readdirSync(join(output, "assets"))) {
    if (![...urls.values()].includes("/assets/" + name)) rmSync(join(output, "assets", name));
  }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  build("public", "dist");
}
