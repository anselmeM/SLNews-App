# Secret hygiene and exposure checks

`.gitignore` is not a security control for things that already happened. It only
affects **untracked** files: it does not untrack a file that is already in the
index, and it cannot touch history at all. The Firebase client config in this
repository is the worked example - committed in `fa69f9c`, deleted from tracking
in `27f2477`, and still readable in public history today.

This page describes the four layers that now check for that class of mistake and
what to do when one fires.

## The layers

| Layer | Runs | What it catches |
| --- | --- | --- |
| `scripts/check-secrets.ps1` | `scripts/build_apk.ps1` (release builds) | Token-shaped strings in tracked working-tree files |
| `scripts/check-exposure.ps1` | Locally, on demand | Tracked-but-ignored files, ignore-rule gaps, new sensitive paths in history (including renames), and gitleaks over tree + history |
| `.github/workflows/secret-scan.yml` | Every push to `master` and every PR | The same exposure checks, with a checksum-pinned gitleaks binary and the base branch's rules |
| GitHub secret scanning + push protection | Server side, on push | Known provider token formats and blocked pushes before they land |

Enable the last one in **Settings -> Code security and analysis**: *Secret
scanning* and *Push protection* are free for public repositories and would have
blocked the original `google-services.json` commit at push time.

### CI trust model

A pull request must not be able to weaken the scan that judges it, so the
workflow runs on `pull_request_target`, which always executes the copy of
`.github/workflows/secret-scan.yml` from the **base branch**. The pull-request
tree is fetched into a separate worktree and only read as data - no script from
the PR is executed.

#### Actions event policy (required)

Since 2026-12-02 GitHub blocks `pull_request_target` by default in public
repositories unless an Actions event policy allows it. A blocked run completes
as `startup_failure` with zero jobs and no check run, so the scan and the
auto-merge bot disappear silently. This repository carries one repository policy
(**Settings → Actions → Policies**, name *Allow pull_request_target for trusted
PR workflows*):

- enforcement: active
- workflow paths: `.github/workflows/secret-scan.yml`,
  `.github/workflows/dependabot-auto-merge.yml`
- allowed events: `push`, `pull_request_target`, `workflow_dispatch`

If either workflow is renamed or moved, update the policy in the same change -
otherwise the pull-request scan stops running, while `push` scans on `master`
keep working. The policy is a repository setting, not code, so it is not covered
by review; verify it after any workflow rename.

- The scan uses the base branch's `.gitleaks.toml`; a PR-supplied
  `.gitleaksignore` cannot suppress findings because gitleaks is pointed at an
  empty trusted ignore path.
- The PR tree is fetched at the event's exact `HEAD_SHA`. If the PR head moved
  while the run started, the run fails rather than scanning a different commit
  than the one it reports on. A `refs/secret-scan/pr-head` ref is created so the
  history scan also covers commits that only exist on the PR.
- Results are published as a `trusted-secret-scan` check run on the PR head SHA
  for visibility, with completion retries that fail loudly. It is **advisory, not
  a required check**: GitHub did not accept a green run created from a
  `pull_request_target` workflow as satisfying branch protection (the merge was
  rejected with "Required status check ... is expected"), so the required gate
  remains the APK check. Treat a red trusted check as a merge blocker manually,
  and revisit this if GitHub's required-check handling changes or a required-
  workflow ruleset becomes available.
- Changes to `.github/workflows/secret-scan.yml`, `.github/CODEOWNERS`,
  `.gitguardian.yaml`, `scripts/check-exposure.ps1`, `scripts/check-secrets.ps1`,
  `scripts/restore_google_services.ps1`, `.gitleaks.toml` or `.gitleaksignore`
  require a `security-reviewed` label that is **currently applied** (exact label
  match, not substring) and whose `labeled` timeline event appears **after** the
  latest `committed`, `head_ref_force_pushed` or `base_ref_changed` event.
  Approval is checked by event order, not timestamps: GitHub's timeline is
  chronological and cannot be backdated, and the `committed` events carry no
  timestamp to trust. All timeline pages are concatenated before the comparison.
- **Actor verification is deliberately not attempted.** `GITHUB_TOKEN` cannot
  read collaborator permissions (the endpoint requires Administration read), so
  the previous check failed closed for everyone. Only users with write or triage
  access can apply a label, and this repository currently has a single admin
  collaborator. If more collaborators are added, enable "Require review from
  Code Owners" so the protection no longer depends on a label.
- Removing the label triggers the `unlabeled` run, which fails the
  `trusted-secret-scan` check on the same head SHA; do not merge until that run
  finishes green.
- `.github/CODEOWNERS` covers the same files - including itself,
  `.gitguardian.yaml` and `.gitleaksignore` - so "Require review from Code
  Owners" can enforce a human review independently of the label.

The remaining trust assumption is GitHub itself: a PR from a fork does not get
repository secrets and workflow runs from forks require maintainer approval.

### GitGuardian

`.gitguardian.yaml` ignores `.gitleaks.toml` because that file has to name the
already-public Firebase Android client API key in order to allowlist it. The value
is client-side by design, app-restricted (package + signing certificate) and
already present in this repository's history; it is not a server credential. The
ignore file is itself protected tooling: a PR that broadens it needs the same
review as the scanner.

`scripts/check-secrets.ps1` also scans the git-ignored working-tree
`android/app/google-services.json` when it exists, since that file - not the
tracked list - is what the build packages. Only the reviewed key is exempt there;
any other Google API key in it fails the release build.

### Project pinning and concurrent builds

The restore script refuses a config whose `project_info.project_id` is not the
expected one (`-ExpectedProjectId`, the `SLNEWS_FIREBASE_PROJECT_ID` environment
variable, or `slnews-prod` by default); passing an explicitly empty
`-ExpectedProjectId` disables the check. That matters on the no-secret path,
where a stale but structurally valid config from another Firebase project would
otherwise be accepted and packaged.

`scripts/build_apk.ps1` and `scripts/build_aab.ps1` hold an exclusive lock for the
restore-and-build section, so two builds in the same checkout cannot swap
`android/app/google-services.json` under each other. The lock name hashes the
checkout path (the .NET string hash is randomised per process, so it cannot be
used), and a standalone restore takes the same lock unless the build that invoked
it passed `-LockHeld`. Builds in separate checkouts are independent.

### Atomic restore, no partial files

The config is written to a temporary file in the same directory and installed
with `File.Replace`, which is atomic on NTFS; a failed replace leaves the previous
file untouched and the temporary file is removed in a `finally`. The temporary
name (`.gs-*.tmp`) is git-ignored as a second line of defence.

## Running it locally

```powershell
# Git-only checks: tracked/ignored files and history paths.
powershell -NoProfile -File scripts/check-exposure.ps1 -SkipGitleaks

# Full run. gitleaks is required: a missing binary is a failure, not a warning,
# because a silent skip would defeat the check. Install it (see below) or set
# GITLEAKS_PATH.
powershell -NoProfile -File scripts/check-exposure.ps1
```

The script exits non-zero on any failure, so it can be used in a pre-push hook:

```powershell
# .git/hooks/pre-push
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/check-exposure.ps1
```

gitleaks binaries are published at
<https://github.com/gitleaks/gitleaks/releases>; CI uses `8.30.1` with its
SHA-256 pinned. `.gitleaks.toml` extends the default rules and allowlists exactly
one value - the already-public Firebase client API key, matched against the
secret itself - plus generated directories and shipped APK/AAB artefacts. Every
other finding fails the build, including a different Google key or a private key
added to the same `google-services.json`.

## Reviewed entries in history

`scripts/check-exposure.ps1` fails when a *new* sensitive path appears in
history. The entries below were reviewed and are listed for information; adding
one to `$knownHistory` should be a deliberate, reviewed change.

| Path | Why it is accepted |
| --- | --- |
| `android/app/google-services.json` | Firebase Android client config. The API key is client-side and restricted by package + signing certificate; it is still exposed in history, so restrictions matter (see [INTEGRATIONS.md](INTEGRATIONS.md#4-firebase-push-notifications)) |
| `SLNews-1.0.0+43.aab` | Removed release artefact, still in history (71 MB) |
| `SLNews-1.0.0-43.apk` | Removed release artefact, still in history (77 MB) |

The two artefacts are also why `.git` is ~144 MB. Purging them needs a
`git filter-repo` rewrite plus a force-push, which invalidates every clone; it
is a deliberate decision, not routine hygiene.

## Decision log

**2026-11-28 — the leaked Android API key.** The public history still contains
`android/app/google-services.json` and two signed release artefacts. After review:

| Question | Decision | Why |
| --- | --- | --- |
| Rotate the key? | **No** | A replacement is equally extractable from the next APK and equally spoofable at the header level, so the steady state does not change. The package + SHA-1 restriction is the control, not the key value. Revisit only if a compliance rule demands revocation of the leaked credential. |
| Rewrite history to drop the blobs? | **Not now** | It invalidates every clone and needs a force-push for little gain once the key is restricted; the 148 MB of artefacts is the main cost. Revisit if the repository's audience or a compliance requirement changes. |
| Make the repository private? | **No** | Private does not revoke what was already cloned, and it costs the free Actions minutes plus the free secret scanning and push protection that public repositories receive. The code being public is intentional. |
| What is in place instead? | Restrictions + scanning | The Android key is restricted to `com.slnews.mobile` with the upload and debug SHA-1s and the 27 Firebase API targets; GitHub secret scanning and push protection are enabled; `secret-scan.yml` runs gitleaks over the full history on every push and PR. |

**Before the first Play release:** add the Play App Signing SHA-1 to that key
(see [INTEGRATIONS.md](INTEGRATIONS.md#api-key-restrictions)) or production FCM
breaks. Residual risk after the restriction is quota/budget abuse, so a Cloud
Billing budget alert is recommended rather than optional.

## If something leaks

1. **Revoke or rotate first** - assume the value is already public.
2. **Untrack, do not just ignore**:
   ```powershell
   git rm --cached path/to/file
   ```
   and add the path to `.gitignore` (plus the matching rule to
   `scripts/check-exposure.ps1`'s coverage list if it is a new class).
3. **Decide on history.** Rewriting removes it from future clones but breaks
   existing ones; for client-side identifiers, restricting the key and using
   App Check is usually the better trade.
4. **Update the known list only after review** so the ratchet keeps meaning
   something.

## Known gaps this does not cover

- Secrets pasted into CI logs, issues, or PR comments (not in git).
- Values encrypted in a local keystore that is itself ignored - a lost keystore
  is an availability problem, not an exposure one.
- Provider-side revocation: rotating a leaked key is a manual console step.
