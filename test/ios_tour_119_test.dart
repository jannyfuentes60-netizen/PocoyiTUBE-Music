import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/widgets/artists_line.dart';
import 'package:pocoyitube_music/widgets/profile_glass_button.dart';

void main() {
  testWidgets('marquesina de artistas no desborda (run iOS #5)', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 238,
            child: ArtistsLine(
              artists: [
                for (var i = 0; i < 8; i++)
                  ArtistRef(name: 'Artista Número $i Largo'),
              ],
              style: const TextStyle(fontSize: 16),
              onTapArtist: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  });

  testWidgets('personita inactiva no declara Hero duplicado', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: TickerMode(enabled: false, child: ProfileGlassButton()),
          ),
        ),
      ),
    );
    expect(find.byType(Hero), findsNothing);
  });
}
