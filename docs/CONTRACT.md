# SLNews Mobile — implementation contract

This document is the **frozen interface** between the shared core (owned by the
Lead) and the feature modules (owned by feature agents). Read it fully before
writing code. If something here is wrong or impossible, report it — do not
change shared files.

## 0. Project facts

| Item | Value |
| --- | --- |
| Project root | `C:\Users\amotc\Documents\GitHub\SLNews-App` |
| Flutter SDK (not on PATH) | `C:\Users\amotc\flutter\flutter\bin\flutter.bat` |
| Dart | 3.13.5 (Flutter 3.47.7, stable) |
| State management | Riverpod **3.4.3** (`flutter_riverpod`) |
| Routing | `go_router` 18.1.0 |
| Storage | Hive (`hive`, `hive_flutter`) |
| Networking | `dio` (inside the data layer only) |
| Fonts | bundled Inter variable font, family `SLNewsSans` |
| Lints | `flutter_lints` + `unused_import`/`unused_local_variable`/`unawaited_futures` are **errors** |

PowerShell form for every command:

```powershell
& 'C:\Users\amotc\flutter\flutter\bin\flutter.bat' analyze lib/features/<yours>
& 'C:\Users\amotc\flutter\flutter\bin\flutter.bat' test test/features/<yours>
```

Do **not** run `dart format .` or `flutter analyze` (unscoped) while other agents
are mid-write; scope formatting to your own files.

## 1. Ownership map — never edit outside your scope

| Path | Owner |
| --- | --- |
| `lib/core/domain/**` (models + repository interfaces) | Lead (frozen) |
| `lib/core/theme/**` | Lead (frozen) |
| `lib/core/providers/**` | Lead (frozen) |
| `lib/core/widgets/**` | Lead (frozen) |
| `lib/core/utils/**` | Lead (frozen) |
| `lib/core/routing/**`, `lib/core/shell/**`, `lib/app.dart`, `lib/main.dart` | Lead (frozen) |
| `lib/core/data/**`, `assets/seed/**` | Data agent (in progress) |
| `lib/features/feed/**` | Feed agent |
| `lib/features/news/**` | News agent |
| `lib/features/sports/**` | Sports agent |
| `lib/features/following/**` | Following agent |
| `lib/features/article/**` | Lead |
| `lib/features/bookmarks/**` | Feed agent |
| `pubspec.yaml`, `android/**`, `ios/**`, `analysis_options.yaml` | Lead (frozen) |

Feature modules may create **any** file inside their own directory
(`presentation/`, `presentation/widgets/`, `presentation/viewmodels/`).
They must not create files anywhere else.

## 2. Design tokens

Import `package:slnews_mobile/core/theme/app_typography.dart` to get both the
`context.colors` and `context.typography` extensions (it re-exports nothing else
— import `app_spacing.dart` for spacing).

### `context.colors` (`AppColors`)

`canvas`, `surface`, `surfaceMuted`, `surfaceInverse`, `onSurface`,
`onSurfaceVariant`, `onSurfaceFaint`, `onSurfaceInverse`, `divider`, `primary`,
`onPrimary`, `accentGradientStart`, `accentGradientEnd`, `skeleton`,
`skeletonHighlight`, `overlayScrim`, `live`.

Light: `canvas #F1F1F1`, `surface #FFFFFF`, `onSurface #111111`,
`onSurfaceVariant #6B6B6B`, `primary #0381FE`, `live #E03B3B`.
Dark: `canvas #000000`, `surface #171717`, `onSurface #F5F5F5`,
`onSurfaceVariant #A6A6A6`, `primary #4C9CFF`.

### `context.typography` (`AppTypography`)

`screenTitle` 34/700 · `sectionTitle` 24/700 · `groupTitle` 19/700 ·
`cardTitle` 19/700 · `cardTitleSmall` 17/700 · `heroTitle` 28/700 white ·
`articleTitle` 30/700 · `lead` 19/500 · `body` 17/400 · `caption` 13/400 ·
`meta` 13.5/500 · `publisherMark` 13/700 · `chip` 15/600 · `navLabel` 12/600 ·
`button` 15/600 · `score` 16/700 tabular · `overline` 11/700.

Never hard-code a `TextStyle`; compose from these (`context.typography.body.copyWith(...)`).
Never hard-code a colour; use `context.colors.*` (white-on-image overlays are the
only allowed exceptions).

### Spacing / radius / motion (`app_spacing.dart`)

`AppSpacing.xxs/xs/sm/md/lg/xl/xxl/xxxl` = 2/4/8/12/16/20/24/32.
`AppSpacing.page` (16 horizontal gutter), `AppSpacing.card` (16 all),
`AppSpacing.row` (16/14).
`AppRadius.sm/md/lg/xl/pill`, `AppRadius.cardRadius` (16), `AppRadius.imageRadius` (12),
`AppRadius.pillRadius`.
`AppMotion.fast` 140 ms, `AppMotion.medium` 240 ms, `AppMotion.standard` easeOutCubic.

## 3. Domain models (frozen, in `lib/core/domain/models/`)

- `Article` — `id, title, summary, bodyHtml, author, imageUrl, imageCaption, imageCredit,
  sourceUrl, publisher, publishedAt, categoryId, tags, isBreaking, isLive, readingMinutes`;
  getters `relativeAge`, `estimatedReadingMinutes`; `copyWith`, `toJson`, `fromJson`.
- `Publisher` — `id, name, wordmark, logoUrl, websiteUrl, country, isWire`; getter `mark`.
- `NewsCategory` — `id, label, icon, isDefault`; catalogue `NewsCategories.all` / `NewsCategories.byId(id)`.
- `GameScore` / `Team` / `ScoreboardSnapshot` / `TeamStanding` / `GameStatus` (`sports_models.dart`).
- `FollowTarget` / `FollowKind` / `FollowingSnapshot` / `NewsLocation` / `SlLocations` (`follow_models.dart`).
- `NotificationItem` / `NotificationKind` (`notification_item.dart`).
- `WeatherSnapshot` (`weather_snapshot.dart`), `AdUnit` (`ad_unit.dart`).
- `AppSettings` / `AppThemeMode` (`app_settings.dart`).
- `TimeAgo` + `DateTimeLabels` extension (`lib/core/utils/time_ago.dart`):
  `relativeAge`, `relativeLabel`, `shortRelativeLabel`, `absoluteLabel`,
  `shortDateLabel`, `clockLabel`.

## 4. Providers (frozen, `lib/core/providers/`)

`app_providers.dart`:

| Provider | Type |
| --- | --- |
| `topStoriesProvider` | `FutureProvider<List<Article>>` |
| `categoryFeedProvider(categoryId)` | `FutureProviderFamily<List<Article>, String>` |
| `locationFeedProvider(locationId)` | `FutureProviderFamily<List<Article>, String>` |
| `articleProvider(id)` | `FutureProviderFamily<Article?, String>` |
| `searchResultsProvider(query)` | `FutureProviderFamily<List<Article>, String>` |
| `scoreboardProvider` | `FutureProvider<ScoreboardSnapshot>` |
| `teamGamesProvider(teamId)` | `FutureProviderFamily<List<GameScore>, String>` |
| `standingsProvider(leagueId)` | `FutureProviderFamily<List<TeamStanding>, String>` |
| `adUnitsProvider(placement)` | `FutureProviderFamily<List<AdUnit>, String>` |
| `activeWeatherProvider` | `FutureProvider<WeatherSnapshot>` |
| `selectedCategoryProvider` | `NotifierProvider<SelectedCategoryController, String>` (`.select(id)`) |
| `articleRepositoryProvider`, `sportsRepositoryProvider`, `followingRepositoryProvider`, `userStateProvider`, `notificationRepositoryProvider`, `adRepositoryProvider` | repository instances |

`controllers.dart`:

| Provider | Type / API |
| --- | --- |
| `settingsControllerProvider` | `NotifierProvider<SettingsController, AppSettings>`; methods `setThemeMode`, `setTextScale`, `cycleTextScale`, `setActiveLocation`, `setBreakingNewsAlertsEnabled` |
| `bookmarksControllerProvider` | `NotifierProvider<BookmarksController, Set<String>>`; `isBookmarked(id)`, `toggle(id)` |
| `likesControllerProvider` | `NotifierProvider<LikesController, Set<String>>`; `isLiked(id)`, `toggle(id)` |
| `followingControllerProvider` | `NotifierProvider<FollowingController, FollowingSnapshot>`; `toggle(target)`, `follow(target)`, `unfollow(id)` |
| `notificationsControllerProvider` | `AsyncNotifierProvider<NotificationsController, List<NotificationItem>>`; `markRead(id)`, `markAllRead()`, `reload()`, `unreadCount` |
| `refreshFeedsProvider` | `Provider<Future<void> Function()>` — pull-to-refresh |

Consumption pattern (Riverpod 3, no code generation):

```dart
class ForYouPage extends ConsumerWidget {
  const ForYouPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<Article>> stories = ref.watch(topStoriesProvider);
    final bool isLiked = ref.watch(likesControllerProvider).contains(article.id);
    return stories.when(
      data: (List<Article> data) => ...,
      loading: () => const ArticleTileSkeleton(),
      error: (Object error, StackTrace stack) => ErrorStateView(onRetry: () => ref.invalidate(topStoriesProvider)),
    );
  }
}
```

### Riverpod 3 rules

- Providers are **not** auto-dispose by default (`isAutoDispose = false`); do not
  add `.autoDispose`.
- `Ref` is **not** generic: write `(Ref ref, String arg) => ...`, never `Ref<Foo>`.
- Do **not** use `StateProvider`, `StateNotifierProvider` or `ChangeNotifierProvider`
  (legacy in v3). Use the controllers listed above or a local
  `NotifierProvider<MyNotifier, MyState>(MyNotifier.new)`.
- Mutating a `Set`/`List` in place does not notify: assign a new instance
  (`state = <String>{...state, id}`).
- `ref.invalidate(someFamilyProvider)` invalidates every instance of a family
  (used by pull-to-refresh).
- Never call `ref.read` inside `build`; use `ref.watch` for reactive reads.

## 5. Shared widgets (frozen, `lib/core/widgets/`)

```dart
// Page chrome. brandMark != null → compact "SLNews ⋮" row, and you render the
// page title in the content with SlPageTitle (For You, News).
SlPageScaffold({
  required String title,
  String? brandMark,
  List<Widget> actions = const <Widget>[],
  List<Widget> slivers = const <Widget>[],
  Widget? body,
  PreferredSizeWidget? bottom,          // e.g. pinned CategoryPillStrip
  bool showOverflow = true,
  ValueChanged<ArticleAction>? onOverflowSelected,
  Future<void> Function()? onRefresh,   // wraps content in RefreshIndicator
  Widget? floatingActionButton,
  bool showTitleInAppBar = true,
});

SlPageTitle({required String title, VoidCallback? onTap, Widget? trailing});

SectionHeader({
  required String title,
  VoidCallback? onTap,                  // draws the trailing "›"
  Widget? trailing,
  EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(16, 20, 16, 12),
  bool compact = false,
});

ArticleHeroCard({                      // full-bleed graded hero with overlaid headline
  required Article article,
  VoidCallback? onTap, VoidCallback? onLike,
  ValueChanged<ArticleAction>? onMore,
  bool isLiked = false, double height = 420,
  bool showPublisherMark = true, bool showSummary = false,
  EdgeInsetsGeometry margin = EdgeInsets.zero,
});

ArticleTile({                          // text + right thumbnail card
  required Article article,
  VoidCallback? onTap, VoidCallback? onLike,
  ValueChanged<ArticleAction>? onMore,
  bool isLiked = false,
  double thumbnailWidth = 122, double thumbnailHeight = 120,
  bool showPublisherMark = true, bool showSummary = false, bool showThumbnail = true,
});

ArticleGridTile({                      // 2-column grid card, image on top
  required Article article,
  VoidCallback? onTap, ValueChanged<ArticleAction>? onMore,
  double imageAspectRatio = 16 / 10, int maxTitleLines = 3,
});

PublisherMark({required Publisher publisher, double logoHeight = 18, Color? color, double maxWidth = 160});
SlNetworkImage({String? url, double? width, double? height, BoxFit fit = BoxFit.cover,
                BorderRadius? borderRadius, String? placeholderLabel, Alignment alignment = Alignment.center});
LikeButton({required bool isLiked, VoidCallback? onPressed, double size = 20, String? semanticLabel});
OverflowMenuButton({ValueChanged<ArticleAction>? onSelected, List<ArticleAction> items = const <ArticleAction>[...],
                    double size = 20, Color? color, String tooltip = 'More options'});
FollowChip({required bool isFollowing, required VoidCallback? onPressed,
            String followLabel = 'Follow', String followingLabel = 'Following', bool dense = false});
CategoryPill({required String label, required bool selected, VoidCallback? onTap, IconData? icon});
CategoryPillStrip({required List<NewsCategory> categories, required String selectedId,
                   required ValueChanged<NewsCategory> onSelected,
                   EdgeInsetsGeometry padding = ..., bool showIcons = false, ScrollController? controller});
AdCard({required AdUnit unit, VoidCallback? onCtaPressed, ValueChanged<AdUnit>? onOpened});
SkeletonBox({double? width, double? height, BorderRadius borderRadius, BoxShape shape});
ArticleTileSkeleton(); HeroCardSkeleton({double height = 420});
ErrorStateView({String message, VoidCallback? onRetry, IconData icon});
EmptyStateView({required String title, String? message, String? actionLabel, VoidCallback? onAction, IconData icon});
OfflineBanner({required bool isOffline, String message, DateTime? lastSyncedAt});
AppGlyphs.category(key) / AppGlyphs.weather(key) / AppGlyphs.follow(FollowKind) /
AppGlyphs.notification(key) / AppGlyphs.initials(label);
HtmlContent({required String html, double spacing = 16});   // article bodies
```

`ArticleAction` enum: `bookmark, removeBookmark, share, openInBrowser,
followPublisher, hide, report` — each has `.label` and `.icon`.

## 6. Visual language (must match the reference screens)

- Page background is `canvas` (soft grey / black), every card is a **white
  `surface` with 16pt radius and no shadow**. Cards are separated by 12pt gaps.
- Feed cards: outlet mark (or wordmark) on top, bold 19pt headline, then a meta
  row with the age on the left and like + kebab on the right.
- Hero cards: 420pt tall image, dark bottom-up scrim, 28pt white headline,
  then outlet wordmark · age, then like + kebab. Add a red `BREAKING`/`LIVE`
  tag when `article.isBreaking` / `article.isLive` (already handled by the widget).
- Section headers are 24pt bold and tappable, with a trailing `›`.
- Category pills: selected = near-black pill with white 15/600 label;
  unselected = white pill, dark label.
- Tap targets ≥ 44pt; nothing below 12pt type; all list content scrolls
  (`BouncingScrollPhysics` not required — default platform physics).
- Images: always via `SlNetworkImage` (never `Image.network`), always with a
  fixed width/height or `AspectRatio` so loading never shifts layout.
- Accessibility: wrap icon-only controls in `Semantics`/`Tooltip` as the shared
  widgets do; keep text contrast as provided by the tokens.

## 7. Deliverable expectations per feature

- Page class with the **exact constructor** listed below, implemented with
  `ConsumerWidget` (add a private `ConsumerStatefulWidget` only when local
  widget state is unavoidable, e.g. a `TabController` or animation).
- Handle all three `AsyncValue` states and the empty case; never show a raw
  exception string.
- Any destructive/remote action shows a `SnackBar` confirmation via
  `ScaffoldMessenger`.
- Widget tests under `test/features/<yours>/` that pump the page with
  `ProviderScope(overrides: [...])` using the in-memory fakes from
  `test/support/fakes.dart` (created by the Lead; if it is not there yet,
  create **only** the fakes your tests need inside your own test directory).
- Line-level doc comments on public classes and non-obvious decisions.

Frozen page constructors:

```dart
class ForYouPage extends ConsumerWidget { const ForYouPage({super.key}); }
class NewsPage extends ConsumerWidget { const NewsPage({super.key}); }
class SportsPage extends ConsumerWidget { const SportsPage({super.key}); }
class FollowingPage extends ConsumerWidget { const FollowingPage({super.key}); }
class NotificationHistoryPage extends ConsumerWidget { const NotificationHistoryPage({super.key}); }
class SavedStoriesPage extends ConsumerWidget { const SavedStoriesPage({super.key}); }
```

Routes already wired by the Lead in `app_router.dart` — do not edit the router:

| Route | Page | Notes |
| --- | --- | --- |
| `/for_you` | `ForYouPage` | tab 1 |
| `/news` | `NewsPage` | tab 2 |
| `/sports` | `SportsPage` | tab 3 |
| `/following` | `FollowingPage` | tab 4 |
| `/following/notifications` | `NotificationHistoryPage` | nested in tab 4, keeps the nav bar |
| `/article/:id` | `ArticlePage` | pushed above the shell (Lead-owned) |
| `/saved` | `SavedStoriesPage` | pushed above the shell |

Navigate with `context.go(AppRoutes.x)` / `context.push(AppRoutes.articleFor(id))`
(`package:slnews_mobile/core/routing/app_routes.dart`).

---

## Identity, account scope and sync

### The rule

Signing in exists **only** to sync saved stories, likes and follows. It is not a
gate for reading, saving, liking, following or onboarding.

### Local state ownership

| State | Scope |
|---|---|
| Saved stories, likes, follows | Active account, or the separate `anonymous` namespace |
| Sync ledger | Active account |
| Onboarding completion | Device |
| Theme, text size, language, weather visibility, alert switches | Device |
| Digest enabled and quiet hours | Device; never sent to a server |
| Reading history, search recents, notification history | Device |

Account storage keys are suffixed with the Clerk user id. A signed-out reader
uses `anonymous`. Legacy global keys are migrated once to the active namespace
on first read. Signing out switches the active namespace to `anonymous`; the
previous account's data stays in its own namespace and is not visible or merged
into the next sign-in. Anonymous saves/follows are adopted once by the first
account that signs in, then the anonymous copy is cleared.

### Sync

`SlNewsApp` watches authentication at app level and calls
`SyncController.mergeOnSignIn()` once per account change, including a restored
session on launch. Signing out resets account-bound sync state and cancels
pending pushes/retries.

The sync payload remains exactly:

- `bookmarks`
- `reactions`
- `follows`

### Content

Read-only news and video are public:

- App public fallback: `/v1/public/news`, `/v1/public/videos` (deployed and
  verified on the Render API)
- `SlNewsApiConfig` is enabled by host alone; anonymous requests that receive
  401/403 retry the public routes.

The API exposes only the summary-only v1 payload publicly. Internal stats and
`/api/*` full-text routes remain authenticated and are not mounted under a
public path.


---

## SLNews mobile sync API — contract v1

Status: frozen for implementation. Owner: platform.
Backend: `SLNews` (Next.js route handlers + Prisma + Neon).
Consumer: `SLNews-App` (Flutter `SyncRepository`).
Related: [ROADMAP.md](ROADMAP.md) phases 1–4.

### Why this exists

The Flutter app keeps bookmarks, likes and follows in Hive, per device. Signing in
should make exactly those three collections follow the reader between devices and
survive a reinstall, using the same Clerk account as the web app.

The PWA's own `SavedArticle` references a PWA `Article` row; mobile items come from
the scraper API and RSS, and the PWA content model has no stable external id. So
mobile sync stores **its own user-scoped snapshot rows** keyed by the mobile item
id: enough metadata to render a saved list offline, no dependence on PWA content
rows, and no change to the existing web tables.

### Transport

| | |
| --- | --- |
| Base path | `/api/mobile/v1` |
| Auth | `Authorization: Bearer <clerk session JWT>`; cookie sessions also accepted for web-originated calls |
| Content type | `application/json; charset=utf-8` |
| Rate limit | 60 requests / 15 min per user, then `429` |
| Clock | All timestamps are ISO-8601 UTC with milliseconds (`2026-10-16T05:00:00.000Z`) |

### Item identity

Mobile item ids are stable strings produced by the app's ingest layer:

| Source | Shape | Example |
| --- | --- | --- |
| Scraper API | `slnews-api:<numeric id>` | `slnews-api:4821` |
| RSS/Atom | `rss:<fnv1a-64-hex>` | `rss:9f2c4a1b77e0d135` |
| Web article | `web:<cuid>` | `web:clx1a2b3c4d5e6f7g8h` |
| Follow target | kind prefix | `team:lal`, `league:spl`, `city:freetown`, `topic:politics`, `publisher:awoko` |

The API treats ids as opaque, unbounded strings (max 128 chars). It never resolves
them to content.

### GET /api/mobile/v1/sync — delta pull

Query:

| Param | Required | Notes |
| --- | --- | --- |
| `since` | no | ISO-8601; omit for full state. Returns rows with `updatedAt > since` |
| `limit` | no | 1–500, default 500, per collection |

`200`:

```json
{
  "serverTime": "2026-10-16T05:00:00.000Z",
  "hasMore": false,
  "bookmarks": [
    {
      "itemId": "slnews-api:4821",
      "title": "Leone Stars level with Guinea",
      "sourceUrl": "https://www.thesierraleonetelegraph.com/…",
      "imageUrl": null,
      "publisher": "The Sierra Leone Telegraph",
      "publishedAt": "2026-10-15T20:12:00.000Z",
      "savedAt": "2026-10-16T04:51:02.114Z",
      "updatedAt": "2026-10-16T04:51:02.114Z",
      "deleted": false
    }
  ],
  "reactions": [{ "itemId": "slnews-api:4821", "kind": "like", "updatedAt": "…", "deleted": false }],
  "follows": [
    { "targetId": "team:lal", "kind": "team", "label": "Los Angeles Lakers", "updatedAt": "…", "deleted": false }
  ]
}
```

Tombstones (`deleted: true`) are returned so a deletion on one device removes the
row on another. `hasMore` means at least one collection was truncated: re-issue
with `since` = the largest `updatedAt` received.

### POST /api/mobile/v1/sync — batched push

Request body: the same three collections, each an array of rows (tombstones
included). Any subset may be sent; each array defaults to empty.

```json
{
  "bookmarks": [ { "itemId": "…", "title": "…", "sourceUrl": "…", "imageUrl": null,
                   "publisher": "…", "publishedAt": "…", "savedAt": "…",
                   "updatedAt": "…", "deleted": false } ],
  "reactions": [ { "itemId": "…", "kind": "like", "updatedAt": "…", "deleted": false } ],
  "follows":   [ { "targetId": "…", "kind": "team", "label": "…", "updatedAt": "…", "deleted": false } ]
}
```

`200`:

```json
{
  "serverTime": "2026-10-16T05:00:00.000Z",
  "applied": { "bookmarks": 3, "reactions": 1, "follows": 0 },
  "rejected": [{ "collection": "bookmarks", "itemId": "slnews-api:4821", "reason": "stale" }],
  "state": { "bookmarks": [], "reactions": [], "follows": [] }
}
```

`state` carries the server's rows for everything the client touched, so a client
converges in one round trip (push → read back) instead of push-then-pull.

#### Semantics

1. **Idempotent.** Re-sending the same batch makes no further change and returns
   `stale` for rows whose `updatedAt` is older than the stored value. Equal
   timestamps are idempotent-applied.
2. **Last-write-wins per row** on `updatedAt`, comparing ISO-8601 instants (not
   strings). The client's `updatedAt` is the moment the reader acted.
3. **Tombstones, never hard deletes.** `deleted: true` records `deletedAt` and the
   row keeps its `updatedAt`, so a stale device cannot resurrect it: a later
   non-deleted push is rejected as `stale`.
4. **Rejections are not errors.** They are reported per row and the rest of the
   batch still applies.
5. **Limits.** ≤ 500 rows per collection, ≤ 200 KB body. Exceeding them is
   `413`. Unknown fields are ignored; a row missing a required field is
   `400` for the whole request.

#### Required fields per row

| Collection | Required |
| --- | --- |
| `bookmarks` | `itemId`, `title`, `updatedAt` (`savedAt` defaults to `updatedAt`) |
| `reactions` | `itemId`, `kind` (`like` today), `updatedAt` |
| `follows` | `targetId`, `kind` (`team`/`league`/`location`/`topic`/`publisher`), `updatedAt` |

### Status codes

| Code | Meaning |
| --- | --- |
| `200` | applied (inspect `rejected` for per-row conflicts) |
| `400` | malformed JSON, missing required field, bad timestamp/kind |
| `401` | missing, malformed, expired or unverifiable bearer token |
| `413` | payload over the row or byte cap |
| `429` | per-user rate limit exceeded (`Retry-After` set) |
| `500` | server fault (also reported to the PWA's error reporting) |

### Merge on first sign-in (client rule)

1. The reader signs in; the app pushes every local row with its local
   `updatedAt` (the moment the reader acted, not "now").
2. Concurrently it pulls the full server state.
3. Rows from both sides are unioned; per id the newer `updatedAt` wins — so a
   bookmark made on the phone before signing in survives, and one made on the web
   five minutes later wins over an older local copy.
4. Every local deletion becomes a tombstone push, so an offline delete is not
   undone by the pull.
5. After the first pass the app pushes deltas on change (debounced) and pulls on
   launch/foreground.

### Out of scope for v1

Content reconciliation with the web app's `SavedArticle` (needs a stable source
key on PWA `Article` — ROADMAP phase 5) and push notification registration
(phase 6). Both are additive later: `bookmarks` already carries `sourceUrl`, so a
future server-side join has the key it needs.
