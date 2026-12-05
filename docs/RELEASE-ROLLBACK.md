# Release and rollback runbook

The app ships as a signed AAB to Google Play, backed by two services that deploy
independently: the Next.js web app on Vercel and the scraper on Render. This is
the procedure for shipping a build and for getting back to a known-good state
when one of the three moves badly.

## 1. What ships where

| Component | Artefact | Where it runs | Deploy trigger |
|---|---|---|---|
| Android app | `app-release.aab` (signed) | Google Play | manual upload / CI artefact |
| Web | Next.js build | Vercel | push to `master` |
| Scraper + API | Node service | Render | push to `master` |
| Database | additive SQL (`docs/mobile-sync-migration.sql`) | managed Postgres | `vercel-build` script |

The app is the only component users install, so it is the slowest to roll back.
Treat its release as the last step, after the services are verified.

## 2. Pre-release checklist

1. `pubspec.yaml` versionCode is **higher than the last uploaded build**.
2. CI green on `master`: APK + AAB jobs, coverage gate, new-file gate, secret scan.
3. Web and scraper deployed from the same commit range and healthy:
   - `https://sl-news.vercel.app/api/health`
   - `https://slnewsapiscapper.onrender.com/api/health`
4. Crash reporting verified (section 3).
5. Upload the AAB's R8 `mapping.txt` to Sentry or retain it in Play Console's
   private release tooling. Never publish it as a GitHub Actions artifact.
6. Install the release APK on a physical device and walk: For You → article →
   save → follow a topic → Sports → Markets. Check the account row and alerts.
7. Store listing, data-safety and content-rating answers still match behaviour.

## 3. Verifying crash reporting before a release

The Settings verification rows are hidden in production builds unless the build
opts in, so a store-pipeline check is a separate build:

```bash
flutter build apk --release \
  --dart-define=SENTRY_DSN="$SENTRY_DSN" \
  --dart-define=SENTRY_ENV=production \
  --dart-define=SENTRY_VERIFY=true
```

Install it on a real device, open **Settings → About**, and run both **Send test
event** and **Send test exception**. Record the event IDs shown by the app. In
Sentry, confirm both `verification=release` events use the exact candidate release
(`slnews-mobile@1.0.0+<code>`) and `production` environment, and verify the
exception's stack trace is readable. Do not upload the `SENTRY_VERIFY` build;
rebuild the exact version without that define and compare the candidate SHA-256
before upload.

If no event arrives, check in this order: the DSN is present in the APK
(`strings libapp.so | grep -i sentry`), the device has network, and the Sentry
project's inbound filters are not dropping the release.

## 4. Shipping to Play

1. Upload the AAB to the **internal testing** track first.
2. Complete the pre-launch report; a crash there blocks promotion.
3. Promote to **closed testing**; keep the tester list current.
4. Promote to production with a **staged rollout** (10 % → 50 % → 100 %), holding
   each step for at least a day and promoting only while every gate below holds.

| Gate | Threshold per step | If missed |
|---|---|---|
| Sentry crash-free sessions | ≥ 99.5 % | Halt the rollout, fix, restart at 10 % |
| Sentry crash-free users (24 h) | ≥ 99.0 % | Halt |
| ANR rate (Play vitals) | < 0.5 % of sessions | Halt |
| Pre-launch report crashes | 0 | Do not promote |
| FCM delivery on a Play-signed install | Push received and routed | Do not promote — check the API-key SHA-1 restriction |
| API error rate (`/v1/news`) | < 2 % | Pause and check the backend |
| Open P0/P1 bugs | 0 | Do not promote |

5. Keep the previous AAB and its `mapping.txt` available in Play Console or
   Sentry until the rollout reaches 100 %.

## 5. Rollback

### 5.1 Android app

Google Play does not allow installing a lower versionCode, so "rollback" means
one of:

- **Halt the staged rollout** (Play Console → Release → Halt rollout). Users who
  have not updated stay on the previous version; users who did keep the new one.
- **Ship a hotfix** with a versionCode higher than the bad build, reverting the
  offending change. This is the only way to move everyone back.

Before halting, capture: the bad versionCode, the Sentry release tag, the crash
signature, and the first-seen timestamp.

### 5.2 Web (Vercel)

1. Find the last known-good deployment in the Vercel dashboard (Deployments).
2. **Promote to Production** on that deployment, or run `vercel rollback`.
3. Verify `/api/health`, sign-in and one article page.
4. The rollback is instant for new requests; cached pages may lag by the ISR
   window.

### 5.3 Scraper (Render)

1. Render dashboard → service → **Deploys** → pick the previous successful
   deploy → **Redeploy**.
2. Verify `GET /api/health` returns `{"status":"ok"}`.
3. Check the next cron run logs for `[cron] follow digest` and ingestion counts.

### 5.4 Database

Schema changes are additive and idempotent (`ALTER TABLE ... ADD COLUMN IF NOT
EXISTS`, `CREATE TABLE IF NOT EXISTS`). There is no down-migration, by design:
revert the application code and leave the columns in place. A column that is
unused costs nothing; a dropped column loses reader data.

If a write path is producing bad data, stop it at the source (halt the cron or
redeploy the previous web build) rather than mutating rows under a live app.

### 5.5 Notifications

Pushes cannot be recalled. If a bad digest or alert is sent:

1. Stop the source: disable the cron (`vercel.json` schedule) or redeploy the
   previous web build.
2. Publish a correction through the same topic if the error is material.
3. Record which topic and how many devices the FCM response reported.

## 6. Post-incident

- Add a regression test at the layer that failed (unit for logic, widget for UI,
  a fresh `test/security` case for a manifest/URL regression).
- Note the Sentry release and the fix versionCode in the issue.
- If the rollback path itself was unclear, update this document in the same PR as
  the fix.

---

## Store screenshots

The Play listing images are composed from device captures in
`store/play/captures/` by `tools/generate_store_assets.py`. This is the
procedure for taking those captures on a real phone.

### Why real captures

`test/store/screenshot_capture_test.dart` can render the screens headlessly, and
that is useful for layout checks, but it substitutes fixture photography from
`test/store/images/` because widget tests cannot make network requests. Those
renders are **illustrative, not final**: store art should show the app with real
publisher images and a real reader state.

### Before you start

1. Install the build under review (`SLNews-1.0.0-<code>.apk`) on a phone.
2. Complete onboarding, then **follow 3–4 teams, a league, 2–3 topics and a
   publisher** so Following and Sports look lived-in.
3. Sign in if you want the account row to show a real name; otherwise the
   "Not signed in" state is fine.
4. Settings: light theme, default text size, notifications on.
5. Connect the phone with USB debugging and accept the RSA prompt. Confirm:
   `adb devices` lists exactly one device.
6. Let the feed load fully; avoid the offline banner and any spinner.

### Capture

```powershell
powershell -NoProfile -File scripts/capture_store_screenshots.ps1
```

The script prompts for each screen, captures it to `store/play/captures/`, and
then runs the generator. Navigate to the named screen and press Enter:

| File | Screen |
|---|---|
| `for_you.png` | For You, scrolled just past the offline banner |
| `news.png` | News tab, first category |
| `sports.png` | Sports tab, scoreboard and standings visible |
| `following.png` | Following tab, top of the subscriptions |
| `article.png` | Any article reader, with the hero image loaded |
| `section.png` | Top stories section |
| `search.png` | Search for `leone` with results shown |

Review the regenerated `store/play/screenshots/phone-*.png`. If one is weak,
re-run with `-Only <name>` after fixing the screen state.

### Rules

- No status-bar clutter: enable demo mode if the carrier name is ugly
  (`adb shell settings put global sysui_demo_allowed 1` then a demo-mode
  broadcast), or crop is not allowed — Play accepts the status bar.
- Do not show personal data: no real email, no notification with a private
  message.
- Keep the same language and theme across all seven images.
- The first screenshot is the most important; it should be For You with a real
  lead story and no empty card.

### Fallback

If no phone is available, the generated renders are acceptable for internal
review only. Do not submit them to Play with fixture photography; the mismatch
between headlines and images is visible to reviewers and users.
