# Integrations

Two external systems belong to the SLNews platform: the **scraper API**
(`SLNewsAPIScapper`, content) and **Clerk** (identity). This document records
what is wired up, what is deliberately not, and how to verify each one.

## 1. SLNews scraper API (content)

### Contract (verified against the deployed service)

Base URL: `https://slnewsapiscapper.onrender.com` (Render web service
`sl-news-api` + hourly cron `sl-news-scraper`).

| Endpoint | Auth | Notes |
| --- | --- | --- |
| `GET /api/health` | none | `{status, database, timestamp}`; unthrottled |
| `GET /v1/public/news` | none | public, read-only news fallback |
| `GET /v1/public/videos` | none | public, read-only video fallback |
| `GET /v1/news` | `Authorization: Bearer <API_KEY>` | **primary**: `{data:[…], meta:{page,page_size,total,has_more}}` |
| `GET /v1/videos` | bearer | authenticated versioned video contract |
| `GET /api/news` | bearer | fallback: bare array + `X-Total-Count` header |
| `GET /api/news/:id` | bearer | single raw row (full text lives only here) |
| `GET /api/stats` | bearer | not consumed by the app |

`/v1` is the deliberate commercial contract: metadata + summary only
(`id, title, summary, source, category[], url, published_at`). Article bodies are
never exposed there, and **SLNews Mobile does not ingest them** — the reader
shows the summary and offers "Open in browser" to the publisher. That keeps the
mobile client inside the same licence boundary as paying API customers.

### How the app consumes it

`SlNewsApiSource` (`lib/core/data/sources/sl_news_api_source.dart`) implements the
existing `FeedSource` contract, so it plugs into the offline-first pipeline
without special cases: it is one more source that
`OfflineFirstArticleRepository` merges, de-duplicates by id, caches in Hive and
falls back from when the network is unavailable.

- Article ids are namespaced `slnews-api:<row id>` so scraper rows can never
  collide with RSS ids (which are hashes of canonical URLs).
- Two credentials are accepted by the deployed service: a static API key and a
  Clerk session JWT. Requests go through `ApiClient`, which attaches the session
  token to this host whenever the reader is signed in (`authTokenProvider` +
  `authTokenHosts`), so a shipped build can authenticate with a short-lived token
  instead of a key embedded in the binary.
- **Public fallback is always enabled.** Anonymous readers use
  `/v1/public/news` and `/v1/public/videos`. Those live read-only routes do not
  require an embedded key. Clerk or a static key only enables the authenticated
  variant.
- **The session token wins** when both are present: `ApiClient` overwrites the
  `Authorization` header for allow-listed hosts, so a build that carries a key and
  a signed-in reader still sends the reader's token.

### Configuration

Nothing is hard-coded or committed. Values come from `--dart-define` (or a local,
git-ignored `.env.local` used by the helper scripts):

```powershell
# a build that embeds no scraper secret: sign-in supplies the credential
flutter run --dart-define=CLERK_PUBLISHABLE_KEY=$env:CLERK_PUBLISHABLE_KEY
```

```powershell
# keyed build (still supported, e.g. for a signed-out demo)
.\scripts\build_apk.ps1 -DartDefine @('SLNEWS_API_KEY=...', 'CLERK_PUBLISHABLE_KEY=pk_...')
```

| Name | Default | Purpose |
| --- | --- | --- |
| `SLNEWS_API_URL` | the Render host | base URL, for a self-hosted instance |
| `SLNEWS_API_KEY` | empty (**token-only mode**) | optional static bearer key; lives in Render's `API_KEY` env var |
| `SLNEWS_API_PAGE_SIZE` | `20` | page size (1–100) |
| `CLERK_PUBLISHABLE_KEY` | empty (**auth off**) | Clerk publishable key; enables the sign-in credential |

### Security note

A static bearer key embedded in a mobile binary is extractable — an earlier build
of this app shipped one, and it can be pulled straight out of `libapp.so`. The
release profile therefore ships **no key** by design. Signed-out readers use
the public `/v1/public/*` routes and signed-in readers present a short-lived
Clerk session JWT, which the scraper verifies with `CLERK_SECRET_KEY` (see
`SLNewsAPIScapper#8`). A keyed build remains possible for isolated demos, but CI
warns when a static key would be embedded and it must not be used for store
distribution.

### Verifying it

```powershell
.\scripts\smoke_api.ps1                       # reads .env.local or $env:SLNEWS_API_KEY
.\scripts\smoke_api.ps1 -Key <key>            # one-off, key not echoed
```

Observed on this machine (no key configured):

```
[1/3] GET /api/health (no auth)          ok: status=ok database=connected
[2/3] GET /v1/news without a key         ok: unauthenticated request rejected
[3/3] authenticated /v1/news             skipped: no API key available
```

The release client does not rely on step 2 for content: its public routes were
verified on 2026-12-03 and returned HTTP 200 for both `/v1/public/news` and
`/v1/public/videos`.

## 2. Clerk (identity)

### Why the app did not simply "add auth"

The app was anonymous and device-local by design: bookmarks, likes and follows
live in Hive. Clerk's value is not gating content (the scraper serves public
news) — it is letting a reader use **the same account as the web app**, so saved
stories, reactions, comments and push subscriptions follow them. That makes this
a data-ownership change, not just a login screen.

### What is implemented

| Layer | File | Role |
| --- | --- | --- |
| Contract | `lib/core/domain/auth/auth_repository.dart` | `AuthStatus`, `AuthUser`, `AuthState`, `AuthRepository` — pure Dart, no SDK types |
| Wiring | `lib/core/providers/auth_providers.dart` | `authRepositoryProvider`, `authControllerProvider`, `signInSurfaceProvider`, `SignInSurface` |
| UI | `lib/features/auth/presentation/` | `SignInPage` (`/sign_in`) and `AccountCard` (top of the Following tab) |
| Adapter | `lib/core/data/auth/clerk_auth_repository.dart` | the only file that imports the Clerk SDK |

The beta SDK is quarantined behind two seams: `AuthRepository` for session state
and `SignInSurface` for the provider's own widgets. Feature code imports neither
`clerk_flutter` nor `clerk_auth`, so replacing the SDK — or dropping it — is a
one-file change.

### Choosing a Clerk path

`clerk_flutter` (pub.dev, currently `0.0.18-beta`) is **community-maintained and
explicitly "provided as-is — not officially supported by Clerk"**, with breaking
changes expected before 1.0. It requires Flutter ≥ 3.27.4 (this project is on
3.47.7) and pulls in `webview_flutter`, `passkeys`, `image_picker`,
`phone_input` and `flutter_svg`.

Two ways forward, both behind the same contract:

1. **`clerk_flutter` (chosen)** — fastest to a working native sign-in with the
   existing publishable key; beta risk is contained by the seams above.
2. **Bring-your-own Frontend API client** — sign-in via Clerk's FAPI
   (email code / password / OAuth PKCE), session JWT in secure storage. No beta
   dependency, but the session lifecycle becomes code we own.

### Backend

Two independent decisions, neither required for the app to work today:

- **Scraper**: replace the static `API_KEY` with Clerk JWT verification
  (`@clerk/express` `clerkMiddleware()` + `getAuth(req)`), so mobile and web
  present the same credentials.
- **PWA**: its `/api/*` routes already use `auth()` and its user-scoped data
  (bookmarks, reactions, comments, push subscriptions) is what the mobile app
  would sync against — that is the next slice of work, and it needs the PWA's
  data model to be reachable from a mobile client (either the PWA routes or a
  shared backend service).

### Not done yet (explicitly out of scope for this pass)

- User-scoped sync: bookmarks/follows are still device-local. The migration
  needs a merge-on-first-sign-in rule and a backend that accepts the JWT.
- Production Clerk instance: `SLNews` already documents the rollout in
  `docs/CLERK-PRODUCTION-SETUP.md` (live keys, `clerk.slnews.sl` CNAME, optional
  `frontendApiProxy`). This app only needs the matching publishable key.

## 3. Mobile sync API (reader state)

Bookmarks, likes and follows sync to the reader's Clerk account through the PWA's
`/api/mobile/v1/sync` so they survive a reinstall and follow the reader between
devices. The contract is [CONTRACT.md](CONTRACT.md); the platform plan is
[ROADMAP.md](ROADMAP.md).

| Piece | Where |
| --- | --- |
| Contract | `docs/CONTRACT.md` (this repo, frozen) |
| Backend | `SLNews` — `src/app/api/mobile/v1/sync/route.ts`, `src/lib/mobile-sync/` |
| Tables | `MobileBookmark`, `MobileReaction`, `MobileFollow` — applied by the deployment (`SLNews` PR [#102](https://github.com/anselmeM/SLNews-Web/pull/102)); idempotent SQL in `SLNews/docs/mobile-sync-migration.sql` |
| Client | `lib/core/data/sync/`, contract in `lib/core/domain/sync/` |
| Server notes | `SLNews/docs/mobile-sync-api.md` |

Why its own tables: the PWA's `SavedArticle` points at a PWA `Article` row, while
mobile items are external ids (`slnews-api:4821`, `rss:<hash>`) with no PWA row to
reference. Sync rows are therefore user-scoped snapshots keyed by the mobile item
id — no change to the existing web tables, and `sourceUrl` is already carried for
the later reconciliation in roadmap phase 5.

Configuration: `--dart-define=SLNEWS_SYNC_URL=<origin>`. The default is the live
Vercel origin **`https://sl-news.vercel.app`** — verified 2026-10-16: `/api/health`
returns `healthy`, `/api/mobile/v1/sync` answers `401 {"error":"Unauthorized"}` for
anonymous GET and POST, and the full 17-check end-to-end run passes against it
(`node SLNews/scripts/verify-mobile-sync.mjs --base https://sl-news.vercel.app`).
The intended public domain `slnews.sl` does **not** resolve yet, so a release
build should pass the origin explicitly rather than trust the default: a wrong
origin degrades to "sync silently does nothing". Signed-out readers keep using
device-local storage exactly as before.

## 4. Firebase (push notifications)

FCM needs the Android client config at `android/app/google-services.json`. That
file is deliberately untracked: the API key is client-side by design, but the file
identifies the production project and app, so it is injected at build time rather
than committed.

| Context | How the config is supplied |
| --- | --- |
| CI | `FIREBASE_GOOGLE_SERVICES_JSON_BASE64` repository secret, decoded before the Gradle build; PR builds fall back to the non-secret placeholder |
| Local release build | `scripts/restore_google_services.ps1` reads the same base64 from the environment or the git-ignored `.env.local` |
| Public builds, no config | `android/app/google-services.json.example`; push registration stays disabled and the app degrades gracefully |

```powershell
# Once per machine, with the secret value provided by your secret manager.
$env:FIREBASE_GOOGLE_SERVICES_JSON_BASE64 = '<base64 of google-services.json>'
powershell -NoProfile -File scripts/restore_google_services.ps1 -Force
```

`scripts/build_apk.ps1` and `scripts/build_aab.ps1` call
`restore_google_services.ps1 -RequireReal` on every build, not only when the file
is missing: a missing, corrupt, placeholder or stale config fails the build
instead of being packaged, and a supplied secret replaces a stale file atomically
(write to a temporary file, then replace). The script selects the client entry
whose package matches the app's `applicationId`, so a multi-client config works,
and it refuses a config whose package does not match.

### API key restrictions

The Android key (`Android key (auto created by Firebase)`, `43df5a2c-…` in
`slnews-prod`) is restricted to package `com.slnews.mobile` with the upload-key
and debug SHA-1s, while keeping the key's 27 Firebase API targets. Two rules
follow from that:

- **Before the first Play release**, add the Play App Signing SHA-1 (Play Console
  → Setup → App signing) with the same command, or FCM breaks for Play installs
  because Google re-signs the bundle with its own certificate.
- **Rotating the key** means replacing the API key of the client whose package is
  `com.slnews.mobile` — not `client[0]`, which is the wrong entry in a
  multi-client config:

  ```powershell
  $cfg = Get-Content android/app/google-services.json -Raw | ConvertFrom-Json
  $client = $cfg.client | Where-Object {
    $_.client_info.android_client_info.package_name -eq 'com.slnews.mobile'
  } | Select-Object -First 1
  $client.api_key[0].current_key = '<new key>'
  [IO.File]::WriteAllText(
    'android/app/google-services.json',
    ($cfg | ConvertTo-Json -Depth 20),
    (New-Object System.Text.UTF8Encoding($false))
  )
  ```

  The assignment alone is in-memory; the `WriteAllText` call is what updates the
  git-ignored file. The replacement key must carry the same app + API
  restrictions, and the updated file has to be re-encoded into
  `FIREBASE_GOOGLE_SERVICES_JSON_BASE64` for CI.

```powershell
gcloud services api-keys update <key-uid> --project=slnews-prod `
  --allowed-application="sha1_fingerprint=<SHA1>,package_name=com.slnews.mobile" `
  --append
```

`--append` merges with the existing restrictions instead of replacing them, so
the API targets survive. Omitting it would silently drop them.

Note on history: the real config was committed before commit `27f2477` removed it,
so it remains readable in this public repository's history. Firebase keys are
restricted by package name and signing certificate, but if that exposure is not
acceptable, restrict or rotate the key in the Google Cloud console.

## Roadmap

| Step | State |
| --- | --- |
| Scraper API source + `ApiClient` auth seams | done (43 tests) |
| Clerk contract, wiring, sign-in page, account card | done |
| `clerk_flutter` dependency + adapter + APK build | done |
| Sync contract + tables applied by the deploy | done |
| Mobile sync routes (PWA) + scraper Clerk JWT verification | done (#101, #8, #9 merged) |
| Sync client, offline queue, merge-on-first-sign-in | done (358 tests) |
| User-scoped sync end-to-end on device | after deploy + keys |
| Web ↔ mobile saved-story reconciliation, mobile push | roadmap phases 5–6 |

### Dependency trade-off introduced by the beta SDK

`clerk_flutter` → `flutter_svg` → `vector_graphics_compiler` caps `xml` at
`7.0.1`, so the app's RSS/Atom parser dependency moved from `xml ^7.1.0` to
`xml ^6.6.1`. The parser only uses the stable document/element API, and
`test/data/rss_parser_test.dart` (part of the 264-test suite) guards that
behaviour; the pin and its reason are commented in `pubspec.yaml`.

The SDK also adds ~7.6 MB to the release APK (56.8 MB → 64.4 MB) because of
`webview_flutter`, `passkeys`, `image_picker` and `flutter_svg`. If that cost or
the beta status becomes unacceptable, delete
`lib/core/data/auth/clerk_auth_repository.dart`, drop the dependency and the two
overrides in `AppBootstrap`, and re-point `AuthRepository` at a Frontend-API
client — no feature, page or test outside the adapter knows Clerk exists.

---

## HTTPS App Links

Shared `https://` links are supposed to open the app. The code side is done; the
remaining step is a domain you control. This is the flip checklist.

### What is already in place

| Piece | Where | State |
|---|---|---|
| Custom scheme `slnews://article/<id>` | `AndroidManifest.xml` | declared, `autoVerify=false` |
| HTTPS filter `https://slnews.sl/article/<id>` | `AndroidManifest.xml` | declared, `autoVerify=true` |
| Host placeholder | `android/app/build.gradle.kts` (`deepLinkHost`) | `slnews.sl` |
| URI → route normalisation | `lib/core/routing/deep_link_uri.dart` | both shapes → `/article/:id` |
| Verification file | web `src/app/.well-known/assetlinks.json/route.ts` | serves the upload-key fingerprint |
| Tests | `test/core/deep_link_uri_test.dart`, `test/security/android_manifest_test.dart`, web route test | green |

Until the domain resolves and serves the file, Android simply leaves links in the
browser — a failed verification never breaks the app.

### Fingerprints

`assetlinks.json` must list **every** certificate that can sign an installed APK:

1. **Upload key** — signs CI and local release builds; already the default:
   `70:8D:7C:54:9C:10:F2:6A:39:E5:E7:59:DE:62:F6:C5:28:DF:92:B2:5F:AB:7B:2D:13:2A:B1:61:B0:44:A3:F2`
2. **Play app-signing key** — after Play App Signing is enrolled, copy the
   SHA-256 from Play Console → Setup → App signing and add it to the
   `ANDROID_APP_LINK_FINGERPRINTS` environment variable in Vercel, comma-separated:

   ```
   ANDROID_APP_LINK_FINGERPRINTS=70:8D:...,AB:CD:...
   ```

   The route normalises case/colons, deduplicates, and ignores malformed values.
   Redeploy after changing it; the cache header is 5 minutes.

### Flip checklist

1. **Point the domain at the web app.** Add `slnews.sl` (and `www`) in Vercel →
   Domains, then create the DNS records Vercel shows at the registrar. Confirm
   `https://slnews.sl/privacy` loads.
2. **Move Clerk to the production instance** on that domain (see
   [`LAUNCH-REMAINING.md`](LAUNCH-REMAINING.md) B10).
3. **Confirm the verification file:**
   ```bash
   curl -s https://slnews.sl/.well-known/assetlinks.json | jq .
   ```
   It must contain `com.slnews.mobile` and the upload-key fingerprint.
4. **Rebuild the app** (no code change needed; the host is already `slnews.sl`).
   Bump the version code; Play requires a new upload anyway.
5. **Verify on a device** with the production-signed build installed:
   ```bash
   adb shell pm get-app-links com.slnews.mobile
   adb shell pm verify-app-links --reverify com.slnews.mobile
   adb shell am start -a android.intent.action.VIEW \
     -d "https://slnews.sl/article/slnews-api:4821"
   ```
   `get-app-links` should report `verified` for `slnews.sl`; the last command must
   open the reader, not the browser.
6. **Test the real path:** share an article from the web app into WhatsApp and tap
   the link on a phone with the app installed.

### If verification fails

- `curl` the file over HTTPS and check the JSON is served as `application/json`.
- Compare the fingerprint byte-for-byte with
  `apksigner verify --print-certs <apk>`; a Play-installed build is signed by the
  Play key, not the upload key.
- `adb shell pm get-app-links com.slnews.mobile` reports `1024` style legacy
  states when the filter did not match; check `pathPrefix` and that the manifest
  was actually rebuilt.
- Verification is retried by Android periodically; `pm verify-app-links
  --reverify` forces it immediately.

### Changing the host

If the domain changes, update all four places in one commit: the Gradle
placeholder, `appLinkHosts` in `deep_link_uri.dart`, the manifest test
expectation, and the docs in this file.
