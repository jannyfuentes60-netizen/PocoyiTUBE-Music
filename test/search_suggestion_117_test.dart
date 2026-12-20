import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pocoyitube_music/core/channels/host_channel.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/core/providers/providers.dart';
import 'package:pocoyitube_music/features/search/search_screen.dart';

class _FakeHost extends HostChannel {
  final List<String> searched = <String>[];

  @override
  Future<List<String>> searchSuggestions(String query) async => <String>[
    '$query de rodeo',
  ];

  @override
  Future<CategorizedSearchResults> searchYtmusicCategorized(
    String query, {
    int limit = 40,
  }) async {
    searched.add(query);
    return const CategorizedSearchResults(
      songs: <MediaItem>[
        MediaItem(
          id: 'payaso1',
          title: 'Payaso de Rodeo',
          channel: 'Caballo Dorado',
          durationMs: 180000,
        ),
      ],
    );
  }

  @override
  Future<void> prebufferVisible(List<MediaItem> items) async {}
}

void main() {
  testWidgets('+117 picar sugerencia busca esa sugerencia, no Recientes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final host = _FakeHost();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hostChannelProvider.overrideWithValue(host),
          glassActuallyEnabledProvider.overrideWithValue(false),
        ],
        child: const MaterialApp(home: Scaffold(body: SearchScreen())),
      ),
    );
    await tester.pump();

    await tester.enterText(find.byType(TextField), 'payaso');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    final suggestion = find.byWidgetPredicate(
      (w) => w is RichText && w.text.toPlainText() == 'payaso de rodeo',
    );
    expect(suggestion, findsOneWidget);

    // Dedo real: baja, pasa un frame (el campo pierde foco por
    // tap-outside) y recién sube. Con tap() instantáneo no se ve.
    final gesture = await tester.startGesture(tester.getCenter(suggestion));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(host.searched, <String>['payaso de rodeo']);
    expect(find.text('Payaso de Rodeo'), findsWidgets);
    expect(find.text('Recientes'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });
}
