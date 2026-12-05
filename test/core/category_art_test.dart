import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slnews_mobile/core/domain/models/news_category.dart';

/// Guards the owned category artwork: every public category must ship an
/// illustration, and the bytes must be a real PNG. This catches a missing
/// asset declaration before the fallback silently becomes a plain gradient.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every news category has a bundled illustration', () async {
    final List<String> ids = <String>[
      ...NewsCategories.all.map((NewsCategory c) => c.id),
    ];
    for (final String id in ids) {
      final ByteData data = await rootBundle.load(
        'assets/seed/images/categories/$id.png',
      );
      expect(
        data.lengthInBytes,
        greaterThan(10000),
        reason: '$id.png is missing or truncated',
      );
      final Uint8List bytes = data.buffer.asUint8List();
      expect(bytes.sublist(0, 8), <int>[
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
      ], reason: '$id.png is not a PNG');
    }
  });
}
