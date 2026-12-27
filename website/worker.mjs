const repo = "https://github.com/leebyron/occulter-app";
const release = repo + "/releases/latest";
export const destinations = new Map([
  ["/download", release],
  ["/download/arm64", release],
  ["/download/x86_64", release],
  ["/release", release],
  ["/github", repo],
  ["/build", repo + "/blob/main/agents/testing.md#build-from-source"],
  ["/automation", repo + "/blob/main/Automation.md"],
]);

// Resolve only a numeric version from GitHub. Never forward visitor headers,
// query strings or an upstream Location to the browser.
async function latestVersion() {
  try {
    const response = await fetch(release, {
      method: "HEAD", redirect: "manual", signal: AbortSignal.timeout(5000),
    });
    const prefix = repo + "/releases/tag/v";
    const tag = response.headers.get("location");
    if (response.status !== 302 || !tag?.startsWith(prefix)) return null;
    const version = tag.slice(prefix.length);
    return /^\d+\.\d+(?:\.\d+)?$/.test(version) ? version : null;
  } catch {
    return null;
  }
}

async function download(arch) {
  const version = await latestVersion();
  if (!version) return release;
  // The last release before paired builds shipped only on Apple silicon.
  if (version === "0.113" && arch === "x86_64") return repo + "/blob/main/agents/testing.md#build-from-source";
  // The website can deploy before the first DMG release.
  const [major, minor, patch = 0] = version.split(".").map(Number);
  const legacy = major === 0 && (minor < 123 || (minor === 123 && patch === 0));
  const extension = legacy ? "zip" : "dmg";
  return repo + `/releases/download/v${version}/Occulter-${version}-${arch}.${extension}`;
}

export default {
  async fetch(request, env) {
    const path = new URL(request.url).pathname;
    let location = destinations.get(path);
    if (!location && path !== "/version") return env.ASSETS.fetch(request);
    if (!["GET", "HEAD"].includes(request.method)) {
      return new Response(null, { status: 405, headers: { Allow: "GET, HEAD" } });
    }
    if (path === "/version") {
      const version = await latestVersion();
      return new Response(version && request.method === "GET" ? "v" + version : null, {
        status: version ? 200 : 503,
        headers: { "Cache-Control": "no-store", "Content-Type": "text/plain; charset=utf-8" },
      });
    }
    if (path.startsWith("/download/")) location = await download(path.split("/")[2]);
    if (request.method === "GET") {
      try {
        env.REDIRECTS.writeDataPoint({ indexes: [path], blobs: [path] });
      } catch {
        // A metrics outage should never break navigation.
        console.warn("Redirect counter unavailable");
      }
    }
    return new Response(null, {
      status: 307,
      headers: { Location: location, "Cache-Control": "no-store", "Referrer-Policy": "no-referrer" },
    });
  },
};
