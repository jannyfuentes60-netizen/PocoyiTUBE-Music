import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/perf/adaptive_perf.dart';

void main() {
  test('+146 Ahorro sin lente shader en reposo, premium bajo el dedo', () {
    expect(
      glassRasterMode(PerfLevel.saver, focal: true, interaction: false),
      GlassRasterMode.groupedBlur,
    );
    expect(
      glassRasterMode(PerfLevel.saver, focal: false, interaction: false),
      GlassRasterMode.tintOnly,
    );
    expect(
      glassRasterMode(PerfLevel.saver, focal: true, interaction: true),
      GlassRasterMode.lens,
    );
    expect(
      glassRasterMode(PerfLevel.balanced, focal: true, interaction: false),
      GlassRasterMode.lens,
    );
    expect(
      glassRasterMode(PerfLevel.premium, focal: false, interaction: false),
      GlassRasterMode.groupedBlur,
    );
  });

  test('+146 versión y sombra apagada en Ahorro', () {
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('version: 1.0.13+146'),
    );
    final chrome = File('lib/widgets/mornye_chrome.dart').readAsStringSync();
    expect(chrome, contains('rasterMode == GlassRasterMode.lens'));
    expect(chrome, contains('perfLevel == PerfLevel.saver'));
  });
}
