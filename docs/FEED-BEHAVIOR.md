# Feed behaviour

How stories are ranked, promoted and used in experiments.

## For You personalization

### Decision

For the current traffic stage SLNews uses an **explainable, on-device rule-based
ranker**, not a social-media-style ML feed. The full social feed architecture
(candidates → signals → ranking → re-ranking → feedback) is copied in principle;
the heavy ML and server-side profile are deliberately deferred until there is
enough traffic and interaction data.

### Phase 1 — shipped foundation

- `PersonalizationEngine` in `lib/core/domain/personalization.dart` is pure Dart
  and test-covered.
- Signals:
  - explicit follows (topics, publishers, city/topic tags)
  - reading history
  - saved stories
  - liked stories
  - topic and publisher affinity derived from the above
- Ranking keeps the editorial **Sierra Leone-first → international → sports**
  buckets, then ranks within each bucket.
- Hero diversification caps publishers and categories.
- A **From your follows** rail promotes explicit-follow stories and explains
  why they are there; those stories are removed from the rest of the stream.
- A **Settings → Personalize For You** toggle disables ranking and the follows
  rail. The device-local preference defaults to on.
- Reading history, dwell/progress and the derived affinity profile are scoped
  per local account and never leave the device. Saved stories, likes and follows
  are account state and may sync; ranking uses the saved/liked sets present on
  the device, so synced items can influence ranking. Reading history and the
  affinity profile itself are not synchronized.

Known Phase 1 limit: affinity is derived only from stories still present in the
current candidate pool. Phase 2 adds a persistent local interest profile so older
reads/saves continue to matter.

### Phase 2 — behavioural learning (shipped)

- Local event log: opened, read (dwell + progress), saved, liked, skipped and
  explicit dismissals.
- Topic/publisher affinity over a 30-day window, with full weight inside 7 days
  and half weight up to 30 days.
- Short, shallow reads become negative skip signals.
- **Show less like this** hides the story immediately and lowers its
  topic/publisher affinity.
- **Continue reading** rail resolves unfinished reading positions and shows
  progress.
- **Settings → Personalization data** shows local signal counts and can reset
  the profile.
- Sync-applied saves/likes never train the profile; only reader actions do.
- Reading history and the engagement profile are isolated per account, so a
  shared device cannot carry one reader's interests into another's For You.
- Explicit team and league follows tag sports stories and rank them ahead of
  recency-only sports stories.
- Followed publisher and city candidates are included even when they are absent
  from the general top/story feed.
- Shared tags contribute topic affinity, duplicate story occurrences are counted
  once, and the follows rail keeps local coverage ahead of international
  coverage.
- Exploration reserves in-bucket feed slots for a less-personalized story; it is
  not just a small score bonus.
- No server profile; all ranking is still on-device.

Known Phase 2 limit: it remains a transparent weighted model, not a learned
ranking model. Phase 3 defines experimentation and privacy-safe scaling.

### Tuning (Phase 2 follow-up)

All ranking weights live in `lib/core/domain/personalization_tuning.dart` so
they can be adjusted without touching the algorithm:

- **Reads:** skip when dwell is under 6 s and progress under 12%; deep read when
  dwell is at least 15 s and progress at least 60%.
- **Weights:** save 5, like 4, deep read 3, normal read 1, skip -2.5, explicit
  dismissal -6, open 0.2. Deliberate saves/likes and completed reads therefore
  outweigh a casual open.
- **Follows:** topic +24, publisher +20, tag/city/team +8 capped at +16.
- **Affinity:** normalised to a 12-point ceiling; read stories that are not
  saved/liked carry a 12-point penalty.
- **Diversity:** at most 2 stories per publisher and 3 per category inside a
  12-story window.
- **Exploration:** one reserved slot per six ranked stories, swapped within the
  same audience bucket so Sierra Leone-first ordering is preserved.

These are conservative defaults rather than claims of an optimised model; they
should be revisited with aggregate usage data before Phase 3 experiments.

### Phase 3 — experimentation and scale

Phase 3A is tracked in the Phase 3 section below: anonymous sticky
assignment, local aggregate metric/guardrail shapes, the privacy boundary and
the gates before any upload or server-side ranking are enabled.

Only after enough monthly active readers and interaction data:

- privacy-safe, aggregated ranking experiments
- A/B framework and guardrail metrics
- on-device model or server-side ranker if justified
- collaborative/foundation signals only if content/data density supports them

### Guardrails

- Local-news floor and source/category diversity remain in every phase.
- Exploration slots prevent a filter bubble.
- Optimise for informed reading and retention, not clicks alone.
- Personalization must always be explainable and resettable.
- Saved stories, likes and follows may sync and can influence ranking on the
  device; reading history, dwell/progress and the affinity profile stay
  device-local.


---

## Breaking-news policy

The app no longer trusts a feed flag or the demo seed to decide what is
"breaking". `lib/core/domain/breaking_news_policy.dart` scores every incoming
story and only promotes it when the score and an impact/urgency signal agree.

### Signals

| Signal | Effect |
|---|---|
| Fresh report (≤ 2h) | +2 |
| Recent report (≤ 6h) | +1 |
| Older than 24h | −3 |
| Hard-news category (politics, world, health, business, mining) | +1 |
| Wire source | +1 |
| Explicit headline urgency ("breaking", "just in", "developing", "urgent") | +2 |
| Impact terms (deaths, explosion, fire, flood, earthquake, coup, state of emergency, outbreak, etc.) | +2 to +4 each, capped at +6 |
| Opinion / analysis / review / how-to headline | −2 |
| Editor/feed `isBreaking` flag | +1 only; cannot qualify on its own |

Promotion requires a score of at least **5** and one of:

- at least one impact term worth **3+**, or
- an urgency term in a hard-news category.

### Displayed as an alert, not a weather label

The feed exposes at most one `breakingAlert` — the newest qualifying story from
the last **6 hours**. It appears in its own dismissible row below the weather,
opens the story on tap, and disappears when the story goes stale. The weather
row itself no longer renders a `BREAKING` chip.

### Applied to

- RSS parsing (`rss_feed_source.dart`)
- Aggregator API rows (`sl_news_api_source.dart`)
- Loose JSON/REST sources (`json_article_mapper.dart`)
- Bundled seed (`seed_loader.dart`)
- Cached articles on startup, so an upgrade cannot resurrect an old banner
  (`offline_first_article_repository.dart`)

### Tuning

- Add/remove impact phrases in `_impactTerms`.
- Adjust the threshold in `BreakingNewsPolicy.threshold`.
- Keep the policy pure and add a `breaking_news_policy_test.dart` case for every
  new editorial rule.


---

## Phase 3 — experiments, metrics and scale

Status: **3B-A (dormant upload)**. This build computes an anonymous, sticky
experiment assignment, collects consent-gated aggregate counters locally, and
ships the remote-config/outbox seams. It does **not** upload any analytics and
the ranker experiment is disabled.

The reader-facing control is Settings → News → **Anonymous diagnostics**,
default **off**. With it off no aggregate counters are recorded. With it on,
only category-level local counters are written; article ids are used solely in
memory to avoid double-counting impressions and are never persisted.

The product rule stays: personalization is local-first, explainable and
account-scoped. Phase 3 must not turn reading behaviour into a server-side user
profile.

### 1. Privacy boundary

#### Never collected or uploaded

- account id, email, session token or Clerk subject
- article ids, reading positions, reading history, search text or follows
- precise location, IP-derived location, device advertising id
- raw event logs or free-text fields
- an experiment assignment linked to an account

#### Allowed for aggregate metrics (when Phase 3B is enabled)

A row may contain only:

| Dimension | Example | Why it is bounded |
|---|---|---|
| UTC day | `2026-11-25` | no session timing or timezone |
| experiment key + variant | `for_you_ranker_v1 / treatment` | no per-user assignment |
| category | `politics` | coarse content class, not article id |
| audience bucket | `sierraLeone` | existing feed ordering bucket |
| metric | `open`, `save`, … | enum with fixed meaning |
| count | `≥ 50` | suppresses small cohorts |

There is no row for a single reader or a single story. Every uploaded row must
clear **k = 50** events; rows below that stay local. Local aggregate counters
are pruned after **30 days**.

#### Experiment seed

The experiment seed is a random 32-hex install-local value generated once and
stored at `experiments.installSeed.v1`. It is not derived from the account,
advertising id or location. It exists only to make bucket assignment sticky
across launches.

### 2. Experiment design

Phase 3A adds:

- `ExperimentAssigner` — deterministic FNV-1a/32 bucketing into 1000 buckets
- `ExperimentAssignment` — experiment key, variant, bucket, enabled
- `forYouRankingAssignmentProvider` — sticky assignment, **disabled by default**
- `RankingExperimentConfig` — the seam for a future validated remote config

Initial experiment:

| Field | Value |
|---|---|
| Key | `for_you_ranker_v1` |
| Control | current tuned on-device ranker |
| Treatment | Phase 3B candidate ranker |
| Split | 90 / 10 |
| Enabled | **false** until the gates below are met |

The assignment is computed even while disabled so the plumbing can be tested,
but the ranking path does not consume the treatment flag yet. No remote config
is fetched in 3A.

### 3. Metrics

#### Primary outcome

**Qualified story opens per feed session** — an open counts once per story per
session, only after the reader reaches the article page. This avoids rewarding
headline clicks that bounce immediately.

#### Supporting metrics

- save rate per qualified open
- like rate per qualified open
- 7-day and 30-day return rate (cohort-level only)
- completion rate from local dwell/progress classification
- Continue reading rail taps
- dismissals per feed impression

#### Guardrails

| Guardrail | Maximum acceptable change |
|---|---|
| Sierra Leone audience share in For You | no more than **1.0 percentage point** below control |
| Unique publishers in the first 12 stories | no more than **1** below control |
| Category concentration (top category share) | no more than **3 pp** above control |
| Dismiss/skip rate | no more than **2 pp** above control |
| Feed render/load latency p95 | no more than **50 ms** above control |
| Crash-free sessions | no lower than control |

A treatment that improves opens but breaches a guardrail does not ship. The
decision unit is the experiment cohort, never an individual reader.

### 3B-A implementation (this change)

- **Consent:** `analyticsEnabled` defaults to false, is device-local, and
  clearing it removes the local aggregate document and session impression set.
- **Local metrics:** impressions, opens, saves, likes, dismissals and Continue
  reading taps feed `aggregateMetricsProvider`. Counters are day/category/
  audience/variant only, pruned to 30 days and suppressed below k = 50 on
  publishable reads.
- **Remote config:** `RemoteRankingExperimentConfig` strictly parses
  `{key, enabled, treatmentPercent, killSwitch}`; malformed payloads, errors
  and timeouts return no config. A remote kill switch always disables the
  experiment. There is no endpoint or fetch in 3B-A.
- **Upload outbox:** `AggregateUploadOutbox` deduplicates k-anonymous batches,
  caps the queue, retries with backoff and deletes successful batches. No
  production code calls it and `aggregateUploadEnabled` is false.
- **Data Safety:** unchanged, because nothing is transmitted.
- **Ranking:** unchanged; the experiment remains disabled.

### 4. Gates before enabling upload (3B)

All must hold:

- at least **10,000 monthly active installs**
- at least **50,000 qualified opens per month**
- aggregate buckets routinely reach k = 50 without merging categories
- backend endpoint supports signed, idempotent aggregate batches
- Data Safety declaration and privacy policy updated for aggregate diagnostics
- a visible analytics control (off means no upload, local aggregation stops too)
- documented retention and deletion process for aggregate rows
- dashboards for primary metrics + every guardrail
- kill switch that disables assignment and upload without an app release

### 5. Gates before a server-side ranker (3C)

All must hold:

- at least **8 weeks** of clean Phase 3B data
- treatment shows a statistically credible primary-metric lift
- every guardrail remains within bounds for the full window
- no regression for new or anonymous readers
- offline feed still works with the local fallback ranker
- latency and battery budgets are measured on low-end Android devices
- a documented rollback to the local ranker

Until then, ranking stays entirely on-device and deterministic.

### 6. Rollout sequence

1. **3A (this change)** — privacy boundary, assignment/bucketing, aggregate
   metric model, guardrail + threshold documentation. No upload, no UI change.
2. **3B** — remote experiment config, opt-in aggregate upload, dashboards,
   analytics control and disclosure. Experiment stays at 10% and local ranking
   remains the control.
3. **3C** — evaluate a candidate ranker against the gates above; only then
   consider server-side learning.

### 7. Non-goals

- building a per-user server profile
- cross-device or cross-account personalization
- selling or sharing reading behaviour
- article-level analytics
- using push tokens or sponsorship install ids for experiment linkage beyond
  the anonymous seed
- launching a model before the sample-size and guardrail gates are met
