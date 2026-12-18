import 'package:flutter/material.dart';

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
///
/// 1.0.8+92: ni eso. `contentBottomInset` devuelve el despeje
/// completo constante desde la 1.0.6+59 (reproductor + secciones +
/// aire, colapse o no), así que observar colapso/rola solo
/// reconstruía el espaciador en pleno scroll para dar la misma
/// altura. Sin watches: altura fija, cero rebuilds al dividirse
/// la barra.
class BottomClearanceSpace extends StatelessWidget {
  const BottomClearanceSpace({super.key, this.extra = 0});

  /// Aire extra sobre el despeje del cromo (dp).
  final double extra;

  @override
  Widget build(BuildContext context) {
    // En PC el reproductor va fuera del contenido: solo aire final,
    // sin el despeje de la barra de teléfono.
    if (isDesktopPlatform) return SizedBox(height: extra + 24);
    // 1.0.8+94: viewPadding, NO padding. El shell usa
    // Scaffold(extendBody: true): padding.bottom del body es el
    // ALTO DE LA BARRA, que se anima 126→54 al dividirse. Leerlo
    // aquí hacía que este despeje cambiara ~72 dp durante el
    // morph y el maxScrollExtent de la lista se moviera en pleno
    // scroll (tirón principal de la división). viewPadding es el
    // inset del sistema, inmune al Scaffold: altura constante.
    return SizedBox(
      height:
          extra +
          MornyeBarSizes.contentBottomInset(
            collapsed: false,
            hasPlayer: true,
            systemBottomInset: MediaQuery.viewPaddingOf(context).bottom,
          ),
    );
  }
}
