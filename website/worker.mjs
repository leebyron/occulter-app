const repo = "https://github.com/leebyron/occulter-app";
export const destinations = new Map([
  ["/github", repo],
  ["/build", repo + "#build-from-source"],
  ["/automation", repo + "/blob/main/Automation.md"],
]);

export default {
  fetch(request, env) {
    const path = new URL(request.url).pathname;
    const location = destinations.get(path);
    if (!location) return env.ASSETS.fetch(request);
    if (!["GET", "HEAD"].includes(request.method)) {
      return new Response(null, { status: 405, headers: { Allow: "GET, HEAD" } });
    }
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
