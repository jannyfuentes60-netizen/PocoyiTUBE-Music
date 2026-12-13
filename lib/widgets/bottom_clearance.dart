import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/providers/providers.dart';
import '../core/theme/mornye_tokens.dart';
import 'desktop_platform.dart';

/// Despeje inferior dentro de la deslizada (4.2): el alto del cromo
/// real (pastilla + barra) para que el último ítem suba por encima.
///
/// 5.0 fluidez: es SU PROPIO widget que observa el colapso del cromo
/// y si hay rola. Antes cada pantalla observaba eso en su `build`, así
/// que al deslizar y plegarse/desplegarse la barra se reconstruía la
/// pantalla ENTERA (Inicio con todas sus secciones, Biblioteca,
/// Buscar) en pleno scroll: un tirón justo al empezar a deslizar.
/// Ahora solo se reconstruye este espaciador.
class BottomClearanceSpace extends ConsumerWidget {
  const BottomClearanceSpace({super.key, this.extra = 0});

  /// Aire extra sobre el despeje del cromo (dp).
  final double extra;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // En PC el reproductor va fuera del contenido: solo aire final,
    // sin el despeje de la barra de teléfono.
    if (isDesktopPlatform) return SizedBox(height: extra + 24);
    return SizedBox(
      height:
          extra +
          MornyeBarSizes.contentBottomInset(
            collapsed: ref.watch(chromeCollapsedProvider),
            hasPlayer: ref.watch(
              playerStateProvider.select((state) => state.hasTrack),
            ),
            systemBottomInset: MediaQuery.paddingOf(context).bottom,
          ),
    );
  }
}
