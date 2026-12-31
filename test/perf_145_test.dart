import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/perf/adaptive_perf.dart';
import 'package:pocoyitube_music/main.dart';

void main() {
  test('+145 fps real desde span, costo max(build,raster)', () {
    final governor = PerfGovernor(refreshRate: 120);
    for (var i = 0; i < PerfGovernor.windowSize; i++) {
      governor.feedTiming(buildMs: 2, rasterMs: 6, spanMs: 8.33);
    }
    expect(governor.stats.fps, closeTo(120, 1));
    expect(governor.stats.buildP90Ms, 2);
    expect(governor.stats.rasterP90Ms, 6);
    expect(governor.stats.p90Ms, 6); // no 2+6 sumados
    expect(governor.stats.diagnostic, contains('fps reales'));
  });

  test('+145 caché de imágenes como Mornye', () {
    expect(RuntimeTier.low.imageCacheMaximumSize, 500);
    expect(RuntimeTier.standard.imageCacheMaximumSize, 800);
    expect(RuntimeTier.high.imageCacheMaximumSize, 1000);
    expect(RuntimeTier.high.imageCacheMaximumSizeBytes, 80 << 20);
  });
}
