# Deployment and releases

This page covers publishing the documentation site, self-hosting the PWA and sync server, and cutting shared-version releases for web/server and iOS.

## Documentation on GitHub Pages

The technical docs are Material for MkDocs sources committed under `docs/` with configuration in `mkdocs.yml` and dependencies pinned in `requirements-docs.txt`.

- **Published URL:** `https://giraycoskun.github.io/Tally/`
- **Workflow:** `.github/workflows/pages.yml`
- **Pages settings:** repository Pages build type is **GitHub Actions** (deployment environment `github-pages`)

On every push to `main` (or manual `workflow_dispatch`), the Docs workflow:

1. Checks out the repository.
2. Sets up Python 3.12 with pip caching keyed on `requirements-docs.txt`.
3. Configures GitHub Pages with `actions/configure-pages@v5`.
4. Installs `requirements-docs.txt` (`mkdocs`, `mkdocs-material`).
5. Runs `mkdocs build --strict` with `MKDOCS_SITE_URL` set to `https://<owner>.github.io/<repo>/`.
6. Uploads the `site/` directory as a Pages artifact.
7. Deploys the artifact with `actions/deploy-pages@v4` in the `github-pages` environment.

The `CI` workflow also has a `docs` job that runs `mkdocs build --strict` on pull requests and pushes to `main`, so documentation failures are caught before deployment.

### Local preview

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements-docs.txt
.venv/bin/mkdocs serve
```

Open `http://127.0.0.1:8000`. To match CI:

```bash
.venv/bin/mkdocs build --strict
```

The build output goes to `site/`, ignored by Git. Add new pages under `docs/` and list them in `mkdocs.yml` `nav`. `edit_uri` points to `edit/main/docs/`, and Material `generator: false` removes the MkDocs generator credit from the footer.

## CI checks

`.github/workflows/ci.yml` runs on pushes to `main`, pull requests targeting `main` or `dev`, manual dispatch and reusable workflow calls.

| Job | Environment | Steps |
| --- | --- | --- |
| `verify` | Ubuntu, Node 24 | `npm ci`, `npm run typecheck`, `npm run lint`, `npm test`, `npm run build`, `npm audit --omit=dev` |
| `docs` | Ubuntu, Python 3.12 | Install `requirements-docs.txt`, `mkdocs build --strict` |

The PWA build outputs `dist/web` (including `manifest.webmanifest`, `sw.js` and Workbox runtime) and the server bundle outputs `dist/server/index.js`. iOS builds are handled locally or by the iOS release workflow, not by PR CI.

## Self-hosting the sync server and PWA

The Fastify server is API-only and does not serve the PWA or docs. It provides account authentication and account-scoped habit sync. The PWA expects `/api` on the same origin (Vite proxies it in development); the iOS app connects to the server URL entered in Settings and should use HTTPS in production. A typical production setup puts the built PWA and API behind one HTTPS reverse proxy.

### Build

```bash
npm ci
npm run build
```

Artifacts:

- `dist/web/` for the PWA static server/host
- `dist/server/index.js` (and source map) for Fastify
- `src/server/migrations/*.sql` must remain available relative to the server process working directory

### Run the server

```bash
NODE_ENV=production \
HOST=127.0.0.1 \
PORT=3000 \
DATABASE_PATH=/var/lib/tally/tally.sqlite \
SESSION_DAYS=60 \
ALLOW_REGISTRATION=false \
TRUST_PROXY=127.0.0.1 \
node dist/server/index.js
```

Run `node dist/server/index.js` from the repository root (or copy migrations and adjust the working directory) because `runMigrations` resolves `src/server/migrations` from `process.cwd()`. The process creates the database directory, applies pending migrations on boot and closes SQLite on `SIGINT`/`SIGTERM`.

### Serve the PWA and proxy the API

Example Nginx server block:

```nginx
server {
    listen 443 ssl http2;
    server_name tally.example.com;

    root /var/www/tally;           # contents of dist/web
    index index.html;

    location /api/ {
        proxy_pass http://127.0.0.1:3000;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }

    location / {
        try_files $uri $uri/ /index.html;
    }
}
```

- Use a real TLS certificate; PWA installation and service worker scope require HTTPS (localhost is exempt for development).
- Set `TRUST_PROXY` to the proxy address (`127.0.0.1` in this example) so Fastify uses `X-Forwarded-For` for rate limiting. Do not trust arbitrary forwarded headers.
- `try_files ... /index.html` provides SPA fallback for `/app`, `/app/stats`, `/app/settings` and `/app/habits/:id`; the service worker also uses `/index.html` as its navigation fallback for offline launches.
- The server sends no CORS headers. Keep the PWA and `/api` under the same origin, or add a proxy; cross-origin browser calls will fail.
- Set `ALLOW_REGISTRATION=false` after creating your sync account to close signup. Back up `DATABASE_PATH` together with SQLite WAL files, or stop the server before copying.

### PWA hosting note

GitHub Pages in this repository is used for the MkDocs documentation site, not for the PWA build. Deploy `dist/web/` to any HTTPS static host or the reverse proxy above. The landing page is the root `/`; installed PWAs open `/app` from the manifest `start_url`.

## Shared versioning

Both clients share one semantic version:

| File | Value role |
| --- | --- |
| `package.json` | npm package version and source for web `__APP_VERSION__` |
| `package-lock.json` | Locked root package version |
| `ios/Version.xcconfig` | `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` build number |
| `ios/CHANGELOG.md` | Required `## [X.Y.Z]` section for iOS release validation |
| `CHANGELOG.md` | Web/PWA and server release notes |
| `README.md`, `ios/README.md`, docs | Version references when behavior changes |

Vite injects `package.json` version as `__APP_VERSION__` in `vite.config.ts` and `vitest.config.ts`. Web Settings displays it and JSON exports include it. iOS displays and exports `AppVersion.version` read from the bundle's `CFBundleShortVersionString`.

When bumping a version, update `package.json`, run `npm install --package-lock-only` or update the lock root version, update `ios/Version.xcconfig` (`MARKETING_VERSION` and incremented `CURRENT_PROJECT_VERSION`), and add changelog sections. Keep docs version examples in sync.

## Release tags

Releases from `main` use separate tag namespaces so either client can ship independently:

| Tag | Scope | Notes |
| --- | --- | --- |
| `vX.Y.Z` | Web/PWA and sync server | GitHub release with notes from `CHANGELOG.md`; publishing the release triggers the configured PWA deployment webhook (no in-repo publish workflow) |
| `ios-vX.Y.Z` | Native iOS app | Runs `.github/workflows/ios-release.yml`; notes in `ios/CHANGELOG.md` |

Pre-merge iOS releases remain under their original `v*` tags in AltSource version history.

### PWA release

Publishing a GitHub release for `vX.Y.Z` sends a `release` event to the repository's configured deployment webhook, which rebuilds and deploys the PWA. The tag must point to the release commit on `main`, and `CHANGELOG.md` must contain a matching `## [X.Y.Z]` section:

```bash
python3 ios/scripts/extract-changelog.py 1.4.1 CHANGELOG.md > /tmp/tally-changelog.md
git tag v1.4.1
git push origin v1.4.1
gh release create v1.4.1 --verify-tag --title "Tally v1.4.1" --notes-file /tmp/tally-changelog.md --latest
```

### iOS release workflow

Trigger by pushing an annotated/lightweight tag such as `ios-v1.4.1`, or run the **iOS release** workflow manually with an existing tag input:

```bash
git tag ios-v1.4.1
git push origin ios-v1.4.1
```

The workflow runs only in `giraycoskun/Tally` and performs:

1. **Validate:** require tag matching `^ios-v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$`, verify the tagged commit is an ancestor of `origin/main`, verify `MARKETING_VERSION` in `ios/Version.xcconfig` matches the tag version, and verify `ios/scripts/extract-changelog.py <version> ios/CHANGELOG.md` finds a non-empty section.
2. **Build and test:** check out the tagged commit, resolve version, build number (`GITHUB_RUN_NUMBER`) and release notes, install XcodeGen if needed, regenerate `Tally.xcodeproj`, run `TallyTests` on an available iPhone simulator with manual signing disabled.
3. **Archive, sign and package:** run `xcodebuild archive` for generic iOS Release with signing disabled, then run `ios/scripts/prepare-sideload-app.sh` to ad-hoc sign `TallyWidgets.appex` and `Tally.app` with the shared App Group entitlement. Copy `Tally.app` into `Payload/`, zip into `Tally.ipa`, reject any embedded provisioning profile, verify the widget executable, widget App Intents metadata, `CFBundleIdentifier`/widget bundle id, `CFBundleShortVersionString`, ad-hoc signatures and the App Group on both bundles, record size and SHA-256, and upload the IPA as a workflow artifact. SideStore, AltStore and iloader re-sign both bundles with the user's identity and record the team-scoped App Group in the provisioning profile or `ALTAppGroups`; the app resolves it at runtime.
4. **Stage release:** create or update a draft GitHub release (notes include changelog, install steps and build details) and upload `Tally.ipa`. If the release is already published with an IPA, leave it unchanged; if published without an IPA, fail because published releases are immutable.
5. **Update the AltSource-compatible source:** check out `origin/main` in a temporary worktree, run `ios/scripts/update-altstore.py` to add the version entry pointing at the release download URL, commit `chore(ios): publish AltStore source for ios-vX.Y.Z [skip ci]` to `main` (retrying rebase/push), and upload the updated `ios/altstore.json` to the draft release.
6. **Publish:** flip the draft release to published and mark it latest.

The AltSource-compatible source URL consumed by SideStore is `https://raw.githubusercontent.com/giraycoskun/Tally/main/ios/altstore.json`. Source updates require Actions to be able to push `main`; if branch protection blocks `GITHUB_TOKEN`, allow the Actions bot for `ios/altstore.json` or move the source update to a dedicated workflow.

### Release checklist

1. Bump the shared version in `package.json`, `package-lock.json` and `ios/Version.xcconfig` (`MARKETING_VERSION` plus `CURRENT_PROJECT_VERSION`).
2. Add matching sections to `CHANGELOG.md` and `ios/CHANGELOG.md`; update version references in docs and READMEs.
3. Run `npm run typecheck`, `npm run lint`, `npm test`, `npm run build`, `npm audit --omit=dev`, the full iOS test suite, and `mkdocs build --strict` if docs changed.
4. Commit and push or merge the release commit to `main`; wait for `CI` and `Docs` success and verify `https://giraycoskun.github.io/Tally/` updates.
5. Tag `vX.Y.Z`, push the tag, and publish a GitHub release with notes from `CHANGELOG.md` to trigger the PWA deployment webhook; push `ios-vX.Y.Z` to trigger the iOS release workflow.
6. Verify the deployed PWA at its host, the GitHub releases, the AltSource-compatible source entry, the `Tally.ipa` asset and its checksum.

### Documentation deployment verification

After a push to `main`, check the Docs workflow:

```bash
gh run list --workflow=pages.yml --branch=main --limit=5
```

Or inspect the published site:

```bash
curl -I https://giraycoskun.github.io/Tally/
```

If a Pages deployment fails, verify repository **Settings → Pages** uses **GitHub Actions** as the source and that the `github-pages` environment permits the workflow.
