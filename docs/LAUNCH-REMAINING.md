# Launch: what is actually left

Status date: **2026-12-05**, `master` at `1cfb929`, version `1.0.0+79`, code 79.
This supersedes the status lines in [PLAY-STORE-LAUNCH.md](PLAY-STORE-LAUNCH.md)
where they disagree; the older doc keeps the reasoning and the policy detail.

The short version: **the app side is done**. What remains is Play Console work,
one device-verified crash check, real-device screenshots, and the content-rights
sign-off. None of it needs a feature.

## 1. Verified done (with evidence)

| Area | State | Evidence |
|---|---|---|
| v1 product | Feature-complete | For You, News, sections, Sports, Following, Search, Saved, reader, alerts, Settings, onboarding |
| Quality | 925 tests, 82.73 % lines, 9 goldens, analyzer clean, debt allowlist empty | `flutter test … --coverage`, `python scripts/check_app_coverage.py` |
| Signed release pipeline | CI signs only protected-branch builds; R8 shrinking on; `SENTRY_DSN` required | `.github/workflows/build-apk.yml`, `docs/RELEASE-ROLLBACK.md` §3 |
| Account deletion | Implemented app-side: destructive confirm, local state cleared, sign-out, error surfaced | `lib/features/auth/data/account_deletion_service.dart`, `test/features/auth/account_page_test.dart`, `test/features/settings/legal_and_deletion_test.dart` |
| Privacy / Terms | Live URLs and in-app rows | `lib/core/config/legal_links.dart`, Settings sections |
| Market data attribution | Visible Yahoo Finance link + “Not investment advice. Quotes may be delayed or indicative.” | `lib/features/markets/presentation/widgets/market_data_notice.dart` |
| Store assets | Icon 512, feature graphic, 7 screenshots, listing copy | `store/play/`, `store/play/STORE-LISTING.md` |
| Declarations | Full answer sheet: data safety, ads, content rating, audience, access, financial, news, permissions, export, Play signing | `store/play/DATA-SAFETY.md` |
| Content rights | **Option A adopted 2026-11-23**: excerpt + link-out, no publisher images/logos, no full text | `docs/CONTENT-RIGHTS.md` §1a, `test/data/outlet_rights_test.dart` |
| Security / CI | Secret scan, gitleaks, push protection, lockfile gate, trusted tooling approval, Actions event policy | `docs/SECRET-HYGIENE.md` |

## 2. Remaining — owner only (Play Console / legal)

These cannot be done from the repository. Each is small; the calendar time is
verification and closed testing.

| # | Action | Where | Acceptance |
|---|---|---|---|
| 1 | Finish Play Console account verification (identity, and payments profile if required) | Play Console → Setup | Account shows “verified”; app can create releases |
| 2 | Enroll the app in **Play App Signing** | Release → Setup → App signing | Play shows the app-signing certificate SHA-256/SHA-1 |
| 3 | Send the **Play signing SHA-1** so the API key can be restricted | back to engineering (see §3.1) | Key lists 3 SHA-1s: upload, debug, Play |
| 4 | Paste the declarations | App content | Values match `store/play/DATA-SAFETY.md` exactly |
| 5 | Upload the signed AAB to **internal testing**; add yourself | Testing → Internal testing | Release rolls out; install link works |
| 6 | Run the **pre-launch report** | Quality → Pre-launch report | Zero crashes and no accessibility blockers on the crawl |
| 7 | Capture **real-device screenshots**, replace the test captures | device → `store/play/captures/` → `python tools/generate_store_assets.py` | 7 PNGs, no offline banner, no debug UI, same names as `store/play/README.md` |
| 8 | Closed test if the account type requires it | Testing → Closed testing | 12 testers for 14 consecutive days (personal accounts; organisation accounts may differ) |
| 9 | Content-rights sign-off | product/legal | `docs/CONTENT-RIGHTS.md` §7 decision record completed: launch position, outreach owner, legal review of excerpt length, public policy copy |
| 10 | Staged rollout | Production → staged rollout | Follow the gates in `docs/RELEASE-ROLLBACK.md` §4 |

## 3. Remaining — engineering (after the owner unblocks)

### 3.1 Restrict the API key to Play signing

Play-installed builds are signed by Google, not the upload key. Until the Play
SHA-1 is added, FCM and other restricted APIs fail in production while working
in internal testing (upload-key signed).

```powershell
gcloud services api-keys describe `
  projects/355372969415/locations/global/keys/43df5a2c-25b5-46b3-86d6-798b00a40c4a `
  --format="json(restrictions.androidKeyRestrictions)"
```

Expected after the update: three fingerprints (`C1:28…` upload, `F5:63…` debug,
Play’s own). Package stays `com.slnews.mobile`.

### 3.2 Crash reporting proof (device + Sentry access)

`docs/RELEASE-ROLLBACK.md` §3 has the exact build and steps. Acceptance: both
`verification=release` events arrive in Sentry under `slnews-mobile@1.0.0+<code>`
and `production`, and the exception stack is readable. Then rebuild without
`SENTRY_VERIFY` and compare the SHA-256 before uploading.

### 3.3 Retain the R8 mapping privately

Per release: upload `build/app/outputs/mapping/release/mapping.txt` to Play
Console’s deobfuscation field (or the Sentry release), **never** as a GitHub
Actions artifact (#94 removed that). Do it before promoting beyond internal
testing, and keep the previous release’s mapping until the rollout completes.

### 3.4 Optional, still worth scheduling

- Scraper robots.txt + descriptive User-Agent with a contact URL — a defect fix
  independent of the rights decision (`docs/CONTENT-RIGHTS.md` §5.3).
- Permission register plumbing and per-source `contentMode` — only if the owner
  wants to upgrade specific outlets to full text before launch; not required for
  Option A.
- Store copy refresh after the legal review so nothing implies full in-app
  articles (`store/play/STORE-LISTING.md` guardrails already say this).

## 4. Critical path

| Step | Lead time |
|---|---|
| Account verification | days |
| Declarations + internal track | an afternoon |
| Pre-launch report | hours |
| Real-device screenshots | an hour once a device is connected |
| Closed testing (if required) | **14 days, cannot be compressed** |
| Content-rights sign-off | the long pole — outreach and legal review run in parallel |

So: **3–6 weeks from starting verification**, dominated by the closed-test window
and the rights sign-off, not by code.

## 5. Next three actions

1. Enroll in Play App Signing and send the signing SHA-1 (§2.2–2.3).
2. Paste `store/play/DATA-SAFETY.md` into App content and create the internal
   testing release (§2.4–2.5).
3. Complete `docs/CONTENT-RIGHTS.md` §7 — even if the answer is “Option A, legal
   review done on this date”.
