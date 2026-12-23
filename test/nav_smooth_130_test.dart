// +130: minimizar más suave. Fases solapadas (sin pausa en 0.36),
// spring de colapso más largo y con menos rebote, reversible sin
// salto y extremos exactos (alineación +129 intacta).
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/theme/mornye_tokens.dart';
import 'package:pocoyitube_music/widgets/mornye_bottom_bar.dart';

void main() {
  test('fases solapadas al minimizar, sin tirón a mitad', () {
    final at36 = mornyeBarMorphPhases(0.36, 1);
    expect(at36.icon, lessThan(1)); // antes paraba en seco aquí
    expect(at36.base, greaterThan(0)); // la base ya se mueve
    // Velocidad continua: pasos iguales, cambios parecidos.
    var prev = mornyeBarMorphPhases(0, 1);
    var maxJump = 0.0;
    for (var a = 0.02; a <= 1.001; a += 0.02) {
      final next = mornyeBarMorphPhases(a.clamp(0, 1), 1);
      final jump = (next.icon - prev.icon).abs() +
          (next.base - prev.base).abs();
      if (jump > maxJump) maxJump = jump;
      prev = next;
    }
    expect(maxJump, lessThan(0.12));
    expect(prev.icon, 1);
    expect(prev.base, 1);
  });

  test('integrador reversible con solape, extremos exactos', () {
    final phases = MornyeBarPhaseIntegrator(0);
    var prev = phases.advance(0);
    for (var a = 0.02; a <= 0.7; a += 0.02) {
      final next = phases.advance(a);
      expect((next.icon - prev.icon).abs(), lessThan(0.1));
      expect((next.base - prev.base).abs(), lessThan(0.1));
      prev = next;
    }
    expect(prev.base, greaterThan(0.3)); // solape real
    for (var a = 0.68; a >= 0; a -= 0.02) {
      final next = phases.advance(a);
      expect((next.icon - prev.icon).abs(), lessThan(0.1));
      expect((next.base - prev.base).abs(), lessThan(0.1));
      prev = next;
    }
    prev = phases.advance(0);
    expect(prev.icon, 0);
    expect(prev.base, 0);
    prev = phases.advance(1);
    expect(prev.icon, 1);
    expect(prev.base, 1);
  });

  test('spring de minimizar más suave que el de expandir', () {
    expect(MornyeSprings.glassMorphCollapse.durationMs,
        greaterThan(MornyeSprings.glassMorph.durationMs));
    expect(MornyeSprings.glassMorphCollapse.bounce,
        lessThan(MornyeSprings.glassMorph.bounce));
  });
}
