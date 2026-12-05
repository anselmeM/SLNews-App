import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slnews_mobile/core/widgets/sl_network_image.dart';

void main() {
  testWidgets('renders editorial artwork when there is no image', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 200,
            height: 140,
            child: SlNetworkImage(
              seed: 'story-1',
              placeholderLabel: 'SLT',
              fallbackIcon: Icons.sports_soccer,
            ),
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.sports_soccer), findsOneWidget);
    expect(find.text('SLT'), findsOneWidget);
  });

  testWidgets(
    'uses the owned category illustration when the category is known',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 200,
              height: 140,
              child: SlNetworkImage(
                categoryId: 'politics',
                seed: 'story-2',
                placeholderLabel: 'POLITICO',
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final Image image = tester.widget<Image>(find.byType(Image));
      expect(
        (image.image as AssetImage).assetName,
        'assets/seed/images/categories/politics.png',
      );
      expect(find.text('POLITICO'), findsOneWidget);
      expect(find.byIcon(Icons.newspaper), findsNothing);
    },
  );

  testWidgets('keeps the gradient fallback for an unknown category', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 200,
            height: 140,
            child: SlNetworkImage(
              categoryId: 'not-a-category',
              seed: 'story-3',
              placeholderLabel: 'SLT',
            ),
          ),
        ),
      ),
    );

    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.newspaper), findsOneWidget);
    expect(find.text('SLT'), findsOneWidget);
  });
}
