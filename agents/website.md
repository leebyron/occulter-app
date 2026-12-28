# Website operations

The source of truth is website/. The app build and website deploy are independent. The Worker is named occulter-website. Wrangler runs build.mjs to fingerprint website/public/ into website/dist/. Only dist/ is served. Keep artwork/occulter.png in sync with app/Artwork/build-icon.sh. Run website/optimize.sh when the artwork changes.

Cloudflare Workers Builds connects `leebyron/occulter-app` to `occulter-website`. Under Settings → Builds, keep production on `main`, previews disabled, root directory `/website`, and the sole include path `website/*`. Cloudflare runs `node --test` before `npx wrangler deploy`. Verify the build for the pushed commit and check production below.

The About Occulter label is part of the initial HTML. After GitHub publishes a new latest release, the release workflow updates `website/public/version.txt` on main, which matches the existing build path. Check the Workers Builds result on that follow-up commit and verify the live homepage HTML contains the tag. The demo does not request `/version`.

For manual deployment, run these from website/ with Wrangler 4 and a current Node release. Confirm the account and intended target before publishing.

```sh
node --test
wrangler deploy --dry-run
wrangler whoami
wrangler deploy
```

Verify HTTPS, the page title, icon, stylesheet, unknown-path 404 and each redirect with curl. Use HEAD when checking links to avoid counting tests. Check the deployment ID with `wrangler deployments list`. For an incident, use `wrangler rollback` with a known working version and check custom domain bindings separately.

The Worker restricts redirects to the Occulter GitHub repo. Keep wrangler.jsonc run_worker_first aligned with the routes in worker.mjs. /release and the generic /download point to GitHub’s latest release. For /download/arm64 and /download/x86_64 the Worker resolves the numeric tag with a HEAD request to releases/latest and constructs the versioned DMG URL. Releases through v0.123 use ZIPs. If lookup fails, send visitors to the release page. For the older Apple silicon-only v0.113 release, Intel links to the build instructions in agents/testing.md. Verify a Mac GET follows the redirect to the correct file and matches the published digest. Never infer CPU architecture from an Intel-style browser user agent. Do not pass query strings or user identifiers into metrics. Analytics Engine estimates redirect requests, including bots and repeated visits. They are neither unique users nor completed installs.

```sql
SELECT blob1 AS path, SUM(_sample_interval) AS requests
FROM occulter_redirects
WHERE timestamp >= NOW() - INTERVAL '7' DAY
GROUP BY path
```

## Domain

DNSimple is the registrar for occulter.app. The custom domain binding in website/wrangler.jsonc lets Cloudflare manage the apex record and HTTPS. Check the zone status and public delegation before assuming that a successful deploy is reachable at the apex. The alternate address is https://occulter-website.lee-57a.workers.dev. Never copy authentication files into the repo.
