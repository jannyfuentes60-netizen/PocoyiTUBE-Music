import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/providers/providers.dart';
import 'package:pocoyitube_music/main.dart';
import 'package:pocoyitube_music/widgets/cover_image.dart';

void main() {
  group('5.8 papa: nivel por RAM sin perder el liquid glass', () {
    test('gama baja (<=3.2 GB) arranca con vidrio frosted, no OFF', () {
      for (final mb in [1024, 2048, 3072, 3200]) {
        final tier = RuntimeTier.forRamMb(mb);
        expect(tier.lowEnd, isTrue, reason: '$mb MB');
        expect(tier.initialGlassMode, GlassMode.frost, reason: '$mb MB');
        expect(tier.imageCacheMaximumSizeBytes, 16 << 20);
      }
    });
    test('estándar (A07 4 GB) frosted con caché acotado', () {
      final tier = RuntimeTier.forRamMb(4096);
      expect(tier.lowEnd, isFalse);
      expect(tier.initialGlassMode, GlassMode.frost);
      // 5.10: caché que retiene el recorrido de Inicio.
      expect(tier.imageCacheMaximumSize, 320);
      expect(tier.imageCacheMaximumSizeBytes, 48 << 20);
    });
    test('alta (>=6 GB) full; sin dato, estándar seguro', () {
      expect(RuntimeTier.forRamMb(8192).initialGlassMode, GlassMode.full);
      expect(RuntimeTier.forRamMb(0), RuntimeTier.standard);
    });
    test('cubetas de decodificación finas para filas', () {
      // Fila 52 dp a densidad 2 = 104 px: antes 192, ahora 128.
      expect(CoverImage.decodeBucket(104), 128);
      expect(CoverImage.decodeBucket(96), 96);
      expect(CoverImage.decodeBucket(700), 768);
      expect(CoverImage.decodeBucket(620), CoverImage.decodeBucket(624));
    });
  });
}
