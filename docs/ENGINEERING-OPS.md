# Engineering operations

How the repository is operated: observability, branches and dependency updates. Release steps live in RELEASE-ROLLBACK.md.

## Observability — crash and error reporting

Status: **live.** Project `firstmiledevs/slnews-mobile` (id `4512278655139840`); DSN stored
as the `SENTRY_DSN` GitHub secret and passed by both CI workflows; a direct event POST
returned HTTP 200, so ingest is verified. Builds without the secret still run with
reporting disabled by design. The wizard's release-upload token lives in the gitignored
`sentry.properties` and is unused by the app.

The backend is already instrumented: `SLNews` uses `@sentry/nextjs`
(`sentry.server.config.ts`, `sentry.edge.config.ts`, `tracesSampleRate: 0.1`, enabled
only when `SENTRY_DSN` is set in Vercel).

---

### What the app reports (with `SENTRY_DSN` set)

| Sent fronted data | Not sent |
| --- | --- |
| Dart/Flutter uncaught exceptions with stack traces | IP address (`sendDefaultPii: false`; also disable IP storage in the project — see below) |
| Native Android crashes (Sentry Android SDK, auto-init) | User email, name or account id (no `Sentry.setUser`) |
| App version (`slnews-mobile@1.0.0+79`), environment | Screenshots, view hierarchy, request bodies |
| Breadcrumbs (navigation, lifecycle) | Reading, search or saved-story content |
| A bootstrap failure ticket if the app cannot start | Advertising identifiers |

Traces are sampled at **5 %** — this is crash reporting, not full APM. Errors are
captured at **100 %**.

### Configuration (all build-time)

| Define | Required | Meaning |
| --- | --- | --- |
| `SENTRY_DSN` | for reporting | project client key; empty disables everything |
| `SENTRY_ENV` | no | `production` (default in release), `staging`, `development` |
| `SLNEWS_RELEASE` | no | defaults to `slnews-mobile@<pubspec version>` |

Sources of truth:

- **Local builds**: `$env:SENTRY_DSN` is picked up by `scripts/build_apk.ps1`; the AAB
  script reads it directly and stamps the release.
- **CI**: repository secret `SENTRY_DSN`, passed to the build as a dart-define by
  the `bundle` job in `build-apk.yml` and the protected-branch APK step.
  Protected-branch APKs and store bundles now fail when the DSN is absent.

### Creating the Sentry projects (org `firstmiledevs`)

**One project is enough** for Android and iOS: Sentry accepts both from a single Flutter
project and separates them by platform. Recommended:

| Project slug | Platform | Used by |
| --- | --- | --- |
| `slnews-flutter` | Flutter/Dart | Android now, iOS later |
| `slnews` (existing) | Next.js | website + API (already instrumented) |

The project exists (created by the Flutter wizard) and its DSN is stored as the
`SENTRY_DSN` GitHub secret. Project toggles that still need a human:
**Prevent Storing of IP Addresses** and a daily **rate limit** in Inbound Filters.
3. **Settings → Security & Privacy**: turn on **Prevent Storing of IP Addresses** (keeps
   the privacy policy's "no IP" claim true).
4. **Settings → Inbound Filters**: enable "Filter out errors known to be caused by browser
   extensions" (harmless) and set a **rate limit** (e.g. 1 000 events/day) so a loop cannot
   exhaust quota.
5. **Settings → Release details**: Android releases use R8. Archive the Gradle
   `mapping.txt` generated with each candidate and upload it through Sentry or
   Play before investigating minified native stack traces. Dart stack traces do
   not use Dart obfuscation yet.

The wizard's own token is scoped for release uploads only (the API answers 403 for
project metadata); the DSN was copied from the project UI and stored as a secret, never in
source.

### Verifying a report

1. Build with the DSN: `$env:SENTRY_DSN='…'; powershell -File scripts/build_apk.ps1`.
2. In a **debug** build — or a release candidate compiled with
   `--dart-define=SENTRY_VERIFY=true` — Settings → About shows two actions (only when
   reporting is enabled): **Send test event** posts a message, and **Send test exception** throws and
   captures `StateError('This is test exception')`. Both set
   `verification=release` and show the returned Sentry event ID in the app.
   Record the message and exception IDs, confirm both show the candidate release
   and `production` environment, then rebuild the upload candidate without
   `SENTRY_VERIFY=true`.
3. Or use the real path: the bootstrap error screen calls `reportError`, and uncaught Dart
   errors go through Sentry's handlers automatically.

### Before shipping reporting to production

- [x] Project created; DSN in CI secret and local env.
- [x] **Privacy policy updated** (`SLNews` → `/privacy` PR `chore/sentry-diagnostics`):
      Sentry in the provider list, crash-diagnostics paragraph, 90-day retention.
- [x] **Data safety updated** (`store/play/DATA-SAFETY.md`): Diagnostics → Crash logs
      (and sampled performance) collected, not shared, encrypted in transit, deletion
      available.
- [ ] "Prevent Storing of IP Addresses" enabled for the project (Sentry UI).
- [ ] Daily rate limit set in Inbound Filters (Sentry UI).
- [ ] Verify from a real device with the verification APK (Settings → About), and
      record both Sentry event IDs in the release checklist.
- [x] Checklist B6 closed.

### Deliberately not collected

No user identity is attached (`Sentry.setUser` is never called), no PII, no screenshots.
If support ever needs to correlate a report with an account, do it through the
`user_${hash}` pattern rather than email addresses, and disclose it.


---

## Branch hygiene

The repository accumulated **94 local + remote-tracking branches** by
2026-11-27, mostly because squash-merged feature branches are not ancestors of
`master` and therefore do not disappear with `git branch -d`.

### Policy

1. Enable **Automatically delete head branches** in GitHub repository settings.
2. Squash-merge feature branches; delete the remote branch immediately.
3. Keep only active release, hotfix and long-lived spike branches.
4. Prune remote-tracking refs after deleting branches.
5. A release branch is cut from a protected-branch commit, never from an
   unreviewed tag or feature branch.

### Safe audit before deleting

Squash merges make `git branch --merged master` unreliable. Confirm the PR is
merged first:

```bash
gh pr list --state merged --limit 200 --json headRefName --jq '.[].headRefName'
```

Then compare with local and remote branches:

```bash
git for-each-ref --format='%(refname:short)' refs/heads
git branch -r
git remote prune origin
```

### Cleanup (explicit confirmation required)

Do this only after the PR list above shows the branches are merged. There is no
undo for a deleted remote branch other than recreating it from its last commit.

```bash
# Dry run: show merged PR head branches still present locally
comm -12 \
  <(gh pr list --state merged --limit 200 --json headRefName --jq '.[].headRefName' | sort -u) \
  <(git for-each-ref --format='%(refname:short)' refs/heads | sort -u)

# Delete one confirmed-merged local branch
git branch -D <branch>

# Delete one confirmed-merged remote branch
git push origin --delete <branch>

# Remove stale remote-tracking refs
git remote prune origin
```

Never bulk-delete with a generated list without reviewing the dry-run output.
Branches without a merged PR may contain unmerged work.

### Review cadence

- Monthly: list branches older than 30 days and close or delete them.
- Quarterly: audit protected-branch rules and required checks.
- After each release: prune remote refs and remove temporary release branches.

### Current state (2026-12-05)

1 local branch and 39 remote-tracking refs, after deleting the merged release and
verification branches. The remaining remote branches are mostly November feature
branches whose PRs were squash-merged or abandoned; run the dry-run above before
deleting them. Target fewer than 20 remote branches.


---

## Dependency automation

The app uses GitHub Dependabot for scheduled dependency PRs and a validation gate
before auto-merging safe updates.

### What runs automatically

| Ecosystem | Schedule | Grouping | Auto-merge |
|---|---|---|---|
| `pub` (Flutter/Dart) | Mondays 06:00 Africa/Freetown | Patch + minor in one grouped PR | Yes, after the dependency check and APK build pass |
| `gradle` (`/android`) | Mondays 06:30 | Patch + minor grouped | No — manual review |
| `github-actions` | Mondays 07:00 | Patch + minor grouped | No — manual review |

Major `pub` updates are always separate PRs and are never auto-merged. The same
applies to every Gradle and GitHub Actions update, because those can change the
release build itself.

Dependabot **security updates** are enabled in repository settings; they arrive
as normal Dependabot PRs and follow the same patch/minor auto-merge rule. A
security update that requires a major version jump stays open for manual review.

### Auto-merge gate

`dependabot-auto-merge.yml` runs from `pull_request_target` with a write token,
but deliberately does not check out or execute PR code. That event is allowed by
the repository Actions event policy (Settings → Actions → Policies); without it
the workflow fails at startup with `startup_failure` (see
[SECRET-HYGIENE.md](SECRET-HYGIENE.md#actions-event-policy-required)). For a
Dependabot **pub** patch/minor PR it waits for both:

1. `Verify pub dependency update` — the secret-free `Dependency check` workflow
   (`flutter pub get`, format check, analyze, full test suite, coverage ratchet).
2. `Analyze, test and package the release APK` — compile/package validation.

Once both are green it squash-merges and deletes the branch. A failure or a
45-minute timeout leaves the PR open.

Both workflows also enforce **lockfile reproducibility**: they run
`flutter pub get` and fail if it rewrites `pubspec.lock`. A Dependabot PR that
ships a lock resolved by a different Flutter version therefore fails until the
lock is regenerated on the pinned SDK (3.47.7).

Dependabot PR workflows do not receive repository secrets. The AAB is no longer
built on PRs at all: the `bundle` job in `build-apk.yml` runs on a `master` push
only, after the APK gate has validated the same commit. This removed a duplicate
test+build pair from every PR. There are no tag-triggered builds: a tag can be
pointed at an unreviewed commit, and release secrets must only build code that
passed the gate.

### Manual refresh

When you want the same refresh immediately:

```powershell
flutter pub upgrade          # newest versions allowed by pubspec.yaml
flutter pub outdated         # check remaining majors
flutter analyze
flutter test --concurrency=4
```

To accept a new direct minor/patch, update its constraint in `pubspec.yaml`;
Dependabot will keep it fresh after that. Do not run
`flutter pub upgrade --major-versions` without reviewing the migration notes.
Deliberately held versions:

- `sentry_flutter` 10.4.0 — 10.6.0+ fail Android release compilation; Dependabot
  ignores `>= 10.6.0` until upstream fixes it.
- `flutter_local_notifications` 22.x — major 23 needs `compileSdk 37`, which the
  current Flutter toolchain does not default to.
- `xml` 7.0.1 — a `clerk_flutter → flutter_svg → vector_graphics_compiler` cap
  keeps it below 7.1.0.

### Failure handling

- **Dependency check fails** — fix or reply on the PR; the auto-merge job exits.
- **APK build fails** — same; do not merge until the Dart tests/analyze and APK
  build both pass.
- **AAB fails after merge** — the master push is red; fix forward or revert the
  merge commit. Dependabot will retry the update if it is still needed.
- **Major update** — review the changelog, run the app on a device, then merge
  manually.
