import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slnews_mobile/core/domain/models/article.dart';
import 'package:slnews_mobile/core/routing/app_router.dart';
import 'package:slnews_mobile/core/routing/app_routes.dart';
import 'package:slnews_mobile/core/theme/app_theme.dart';

import 'support/fakes.dart';
import 'support/test_harness.dart';

/// Integration check: the real shared router (bottom-navigation shell included)
/// must mount [ForYouPage] as tab 1 and render its content.
///
/// The focused widget tests use a hand-built router so they stay independent of
/// the other feature modules; this one proves the frozen wiring still works.
void main() {
  test('shared router keeps all named route paths stable', () {
    final router = createAppRouter();
    addTearDown(router.dispose);

    expect(router.namedLocation(RouteNames.forYou), '/for_you');
    expect(router.namedLocation(RouteNames.news), '/news');
    expect(router.namedLocation(RouteNames.sports), '/sports');
    expect(router.namedLocation(RouteNames.following), '/following');
    expect(
      router.namedLocation(RouteNames.notificationHistory),
      '/following/notifications',
    );
    expect(
      router.namedLocation(RouteNames.manageSources),
      '/following/sources',
    );
    expect(router.namedLocation(RouteNames.manageTopics), '/following/topics');
    expect(router.namedLocation(RouteNames.manageSports), '/following/sports');
    expect(
      router.namedLocation(
        RouteNames.manageLeagueTeams,
        pathParameters: <String, String>{'leagueId': 'epl'},
      ),
      '/following/sports/epl',
    );
    expect(
      router.namedLocation(
        RouteNames.article,
        pathParameters: <String, String>{'id': 'story-1'},
      ),
      '/article/story-1',
    );
    expect(
      router.namedLocation(
        RouteNames.articleOriginal,
        pathParameters: <String, String>{'id': 'story-1'},
      ),
      '/article/story-1/original',
    );
    expect(router.namedLocation(RouteNames.saved), '/saved');
    expect(router.namedLocation(RouteNames.account), '/account');
    expect(router.namedLocation(RouteNames.signIn), '/sign_in');
    expect(
      router.namedLocation(
        RouteNames.video,
        pathParameters: <String, String>{'id': 'clip-1'},
      ),
      '/video/clip-1',
    );
    expect(
      router.namedLocation(
        RouteNames.league,
        pathParameters: <String, String>{'id': 'epl'},
      ),
      '/sports/league/epl',
    );
    expect(
      router.namedLocation(
        RouteNames.team,
        pathParameters: <String, String>{'id': 'team-1'},
      ),
      '/sports/team/team-1',
    );
    expect(
      router.namedLocation(
        RouteNames.publisherName,
        pathParameters: <String, String>{'id': 'publisher-1'},
      ),
      '/publisher/publisher-1',
    );
    expect(
      router.namedLocation(
        RouteNames.section,
        pathParameters: <String, String>{'id': 'politics'},
      ),
      '/section/politics',
    );
    expect(router.namedLocation(RouteNames.topStories), '/top_stories');
    expect(router.namedLocation(RouteNames.search), '/search');
    expect(router.namedLocation(RouteNames.stocks), '/stocks');
    expect(router.namedLocation(RouteNames.settings), '/settings');
  });

  testWidgets('first run shows onboarding even while signed out', (
    WidgetTester tester,
  ) async {
    await useTallSurface(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: feedTestOverrides(
          articles: FakeArticleRepository(
            topStories: <Article>[
              testArticle(id: 'a', title: 'Integration headline'),
            ],
          ),
        ),
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: createAppRouter(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Make the feed yours'), findsOneWidget);
    expect(find.text('Integration headline'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the shared router renders the For You feed', (
    WidgetTester tester,
  ) async {
    await useTallSurface(tester);

    final FakeUserStateRepository userState = FakeUserStateRepository()
      ..onboardingCompleted = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: feedTestOverrides(
          userState: userState,
          articles: FakeArticleRepository(
            topStories: <Article>[
              testArticle(id: 'a', title: 'Integration headline'),
            ],
          ),
        ),
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: createAppRouter(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Integration headline'), findsOneWidget);
    expect(find.text('For you'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
