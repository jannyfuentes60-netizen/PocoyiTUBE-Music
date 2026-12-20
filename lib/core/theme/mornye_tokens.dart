import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'mornye_theme.dart';
import 'pocoyi_font.dart';

/// Tokens de Mornye + paleta PocoyiTUBE, copiados de la investigación
/// (`v1.12.0-mornye-investigacion.md` §§2-6) y de la paleta exacta del
/// Kotlin (`ui/theme/Color.kt`).
///
/// En Flutter NO se portan fórmulas a AGSL: el vidrio es el paquete
/// `liquid_glass_widgets` (el mismo que usa Mornye), así que estos tokens
/// son configuración, no shaders reescritos.

/// Paleta PocoyiTUBE (exacta del Kotlin v1.6+).
///
/// Superficies neutras estilo Apple Music: el primary es blanco en oscuro
/// y negro en claro. El aqua vive SOLO en tertiary (progreso y descargas).
abstract final class PocoyiColors {
  static const Color darkBackground = Color(0xFF000000);
  static const Color darkSurface = Color(0xFF0D0D0F);
  static const Color darkSurfaceVariant = Color(0xFF1C1C1E);
  static const Color darkSecondary = Color(0xFF8E8E93);
  static const Color darkOutline = Color(0xFF2C2C2E);
  static const Color darkTertiary = Color(0xFF7ED6E8); // aqua
  static const Color darkOnTertiary = Color(0xFF00344A);

  static const Color lightBackground = Color(0xFFFFFFFF);
  static const Color lightSurface = Color(0xFFF7F7F9);
  static const Color lightSurfaceVariant = Color(0xFFF2F2F7);
  static const Color lightSecondary = Color(0xFF6E6E73);
  static const Color lightOutline = Color(0xFFE5E5EA);
  static const Color lightTertiary = Color(0xFF0088B5); // aqua
}

/// Acento de Mornye (`lib/theme/mornye_theme.dart:88-91`).
///
/// El video muestra la pestaña activa en ROJO: es el acento rojo de
/// Mornye (iOS systemRed), no el primary de la paleta Pocoyi (blanco
/// en oscuro / negro en claro). La barra y sus círculos usan este rojo
/// para la pestaña activa; el resto de la app conserva su primary.
abstract final class MornyeRed {
  /// Rojo iOS oscuro (systemRed): `Color.fromRGBO(255, 69, 58, 1)`.
  static const Color redDark = Color(0xFFFF453A);

  /// Rojo claro: `Color.fromRGBO(204, 46, 51, 1)`.
  static const Color redLight = Color(0xFFCC2E33);

  static Color redOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? redDark : redLight;
}

/// Tema claro/oscuro de la app.
abstract final class PocoyiTheme {
  static final ThemeData dark = ThemeData(
    // 1.0.8+92: Inter (gemela legal de SF Pro) en TODA la app.
    fontFamily: PocoyiFont.family,
    fontFamilyFallback: PocoyiFont.fallback,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: PocoyiColors.darkBackground,
    colorScheme: const ColorScheme.dark(
      primary: Colors.white,
      onPrimary: Colors.black,
      secondary: PocoyiColors.darkSecondary,
      tertiary: PocoyiColors.darkTertiary,
      onTertiary: PocoyiColors.darkOnTertiary,
      surface: PocoyiColors.darkSurface,
      onSurface: Colors.white,
      // Superficies neutras iOS fijadas (1.0.8+85): sin esto,
      // surfaceContainer salía del gris/morado por defecto de
      // Material y las tarjetas de Ajustes se veían lavadas.
      onSurfaceVariant: Color(0xFF98989F),
      surfaceContainerLowest: Color(0xFF000000),
      surfaceContainerLow: Color(0xFF121214),
      surfaceContainer: Color(0xFF1C1C1E),
      surfaceContainerHigh: Color(0xFF2C2C2E),
      surfaceContainerHighest: Color(0xFF3A3A3C),
      outline: PocoyiColors.darkOutline,
      outlineVariant: Color(0xFF38383A),
    ),
    // Extensión de Mornye (solo vidrio): la leen `MornyeGlass` y la
    // píldora vendoreados (`glassClarityOf`, `navigationOpacity`, …).
    // 1.0.8+81: todo un pelín más grande (pedido del usuario).
    // Escala tipográfica iOS, no un zoom que rompa layouts fijos.
    textTheme: TextTheme(
      displayLarge: TextStyle(
        fontFamily: PocoyiFont.displayFamily,
        fontSize: 58,
        height: 1.05,
        letterSpacing: -1.2,
      ),
      displayMedium: TextStyle(
        fontFamily: PocoyiFont.displayFamily,
        fontSize: 47,
        height: 1.08,
        letterSpacing: -0.9,
      ),
      displaySmall: TextStyle(
        fontFamily: PocoyiFont.displayFamily,
        fontSize: 38,
        height: 1.1,
        letterSpacing: -0.7,
      ),
      headlineLarge: TextStyle(
        fontFamily: PocoyiFont.displayFamily,
        fontSize: 34,
        height: 1.12,
        letterSpacing: -0.6,
      ),
      headlineMedium: TextStyle(
        fontFamily: PocoyiFont.displayFamily,
        fontSize: 30,
        height: 1.15,
        letterSpacing: -0.5,
      ),
      headlineSmall: TextStyle(
        fontFamily: PocoyiFont.displayFamily,
        fontSize: 25,
        height: 1.18,
        letterSpacing: -0.4,
      ),
      titleLarge: TextStyle(
        fontFamily: PocoyiFont.displayFamily,
        fontSize: 23,
        height: 1.2,
        letterSpacing: -0.4,
      ),
      titleMedium: TextStyle(fontSize: 17.5, height: 1.25, letterSpacing: -0.3),
      titleSmall: TextStyle(fontSize: 15.5, height: 1.3, letterSpacing: -0.2),
      bodyLarge: TextStyle(fontSize: 17, height: 1.35, letterSpacing: -0.25),
      bodyMedium: TextStyle(fontSize: 15.5, height: 1.35, letterSpacing: -0.2),
      bodySmall: TextStyle(fontSize: 13.5, height: 1.35, letterSpacing: -0.1),
      labelLarge: TextStyle(fontSize: 15, height: 1.3, letterSpacing: -0.15),
      labelMedium: TextStyle(fontSize: 13, height: 1.3, letterSpacing: -0.05),
      labelSmall: TextStyle(fontSize: 12, height: 1.3, letterSpacing: 0),
    ),
    // 1.0.8+82: color EXPLÍCITO. En la +81 el iconTheme solo traía
    // tamaño y Flutter ya no aplicaba su color por defecto
    // (iconTheme ??= claro/oscuro): los iconos sin color propio
    // caían al DefaultTextStyle negro y se veían prietos en oscuro.
    iconTheme: const IconThemeData(size: 26, color: Colors.white),
    primaryIconTheme: const IconThemeData(size: 26, color: Colors.white),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontSize: 16.5,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontSize: 16.5,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 44),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
      ),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titleTextStyle: TextStyle(
        fontFamily: PocoyiFont.displayFamily,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
      ),
      contentTextStyle: const TextStyle(
        fontSize: 15.5,
        height: 1.35,
        letterSpacing: -0.2,
      ),
    ),
    splashColor: Colors.transparent,
    highlightColor: Colors.white.withValues(alpha: 0.08),
    hoverColor: Colors.transparent,
    extensions: const <ThemeExtension<dynamic>>[MornyeTheme()],
    // Mensajes de abajo estilo iOS: pastilla flotante redondeada,
    // nada de la barra Android pegada al borde.
    snackBarTheme: SnackBarThemeData(
      backgroundColor: const Color(0xE62C2C2E),
      contentTextStyle: const TextStyle(
        color: Colors.white,
        fontSize: 16,
        fontWeight: FontWeight.w500,
      ),
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      // 1.0.8+94: sobre la barra overlay (126 + aire).
      insetPadding: const EdgeInsets.fromLTRB(24, 0, 24, 142),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
      ),
    ),
    useMaterial3: true,
  );

  static final ThemeData light = ThemeData(
    fontFamily: PocoyiFont.family,
    fontFamilyFallback: PocoyiFont.fallback,
    brightness: Brightness.light,
    scaffoldBackgroundColor: PocoyiColors.lightBackground,
    colorScheme: const ColorScheme.light(
      primary: Colors.black,
      onPrimary: Colors.white,
      secondary: PocoyiColors.lightSecondary,
      tertiary: PocoyiColors.lightTertiary,
      surface: PocoyiColors.lightSurface,
      onSurface: Colors.black,
      onSurfaceVariant: PocoyiColors.lightSecondary,
      surfaceContainerLowest: Color(0xFFFFFFFF),
      surfaceContainerLow: Color(0xFFF7F7F9),
      surfaceContainer: Color(0xFFF2F2F7),
      surfaceContainerHigh: Color(0xFFE9E9EE),
      surfaceContainerHighest: Color(0xFFE5E5EA),
      outline: PocoyiColors.lightOutline,
      outlineVariant: Color(0xFFD1D1D6),
    ),
    // 1.0.8+81: todo un pelín más grande (pedido del usuario).
    // Escala tipográfica iOS, no un zoom que rompa layouts fijos.
    textTheme: TextTheme(
      displayLarge: TextStyle(
        fontFamily: PocoyiFont.displayFamily,
        fontSize: 58,
        height: 1.05,
        letterSpacing: -1.2,
      ),
      displayMedium: TextStyle(
        fontFamily: PocoyiFont.displayFamily,
        fontSize: 47,
        height: 1.08,
        letterSpacing: -0.9,
      ),
      displaySmall: TextStyle(
        fontFamily: PocoyiFont.displayFamily,
        fontSize: 38,
        height: 1.1,
        letterSpacing: -0.7,
      ),
      headlineLarge: TextStyle(
        fontFamily: PocoyiFont.displayFamily,
        fontSize: 34,
        height: 1.12,
        letterSpacing: -0.6,
      ),
      headlineMedium: TextStyle(
        fontFamily: PocoyiFont.displayFamily,
        fontSize: 30,
        height: 1.15,
        letterSpacing: -0.5,
      ),
      headlineSmall: TextStyle(
        fontFamily: PocoyiFont.displayFamily,
        fontSize: 25,
        height: 1.18,
        letterSpacing: -0.4,
      ),
      titleLarge: TextStyle(
        fontFamily: PocoyiFont.displayFamily,
        fontSize: 23,
        height: 1.2,
        letterSpacing: -0.4,
      ),
      titleMedium: TextStyle(fontSize: 17.5, height: 1.25, letterSpacing: -0.3),
      titleSmall: TextStyle(fontSize: 15.5, height: 1.3, letterSpacing: -0.2),
      bodyLarge: TextStyle(fontSize: 17, height: 1.35, letterSpacing: -0.25),
      bodyMedium: TextStyle(fontSize: 15.5, height: 1.35, letterSpacing: -0.2),
      bodySmall: TextStyle(fontSize: 13.5, height: 1.35, letterSpacing: -0.1),
      labelLarge: TextStyle(fontSize: 15, height: 1.3, letterSpacing: -0.15),
      labelMedium: TextStyle(fontSize: 13, height: 1.3, letterSpacing: -0.05),
      labelSmall: TextStyle(fontSize: 12, height: 1.3, letterSpacing: 0),
    ),
    iconTheme: const IconThemeData(size: 26, color: Colors.black),
    primaryIconTheme: const IconThemeData(size: 26, color: Colors.black),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontSize: 16.5,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontSize: 16.5,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 44),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
      ),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titleTextStyle: TextStyle(
        fontFamily: PocoyiFont.displayFamily,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
      ),
      contentTextStyle: const TextStyle(
        fontSize: 15.5,
        height: 1.35,
        letterSpacing: -0.2,
      ),
    ),
    splashColor: Colors.transparent,
    highlightColor: Colors.black.withValues(alpha: 0.06),
    hoverColor: Colors.transparent,
    extensions: const <ThemeExtension<dynamic>>[MornyeTheme()],
    snackBarTheme: SnackBarThemeData(
      backgroundColor: const Color(0xE61C1C1E),
      contentTextStyle: const TextStyle(
        color: Colors.white,
        fontSize: 16,
        fontWeight: FontWeight.w500,
      ),
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      // 1.0.8+94: sobre la barra overlay (126 + aire).
      insetPadding: const EdgeInsets.fromLTRB(24, 0, 24, 142),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    useMaterial3: true,
  );
}

extension PocoyiExpressiveTheme on PocoyiTheme {
  static ThemeData expressive(ColorScheme scheme) {
    final base = scheme.brightness == Brightness.dark
        ? PocoyiTheme.dark
        : PocoyiTheme.light;
    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      splashColor: scheme.primary.withValues(alpha: 0.12),
      highlightColor: scheme.primary.withValues(alpha: 0.08),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainer,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.secondaryContainer,
        selectedColor: scheme.primaryContainer,
        shape: const StadiumBorder(),
        side: BorderSide.none,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainer,
        indicatorColor: scheme.secondaryContainer,
        elevation: 0,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.surfaceContainerHighest,
        thumbColor: scheme.primary,
        trackHeight: 6,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? scheme.onPrimary
              : scheme.outline,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.surfaceContainerHighest,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHighest,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          minimumSize: const Size(64, 56),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
      ),
    );
  }
}

/// Radios Mornye (§6.4).
abstract final class MornyeRadii {
  static const double panel = 34;
  static const double navBar = 34;
  static const double compactCircle = 27;
  static const double miniPlayer = 34;
  static const double topPicksCard = 14;
  static const double shelfCover = 12;
  static const double quickPlay = 12;
  static const double sheet = 34;
  static const double chip = 26;
  static const double miniCover = 14;
}

/// Diseño unificado 5.5 (Mornye + referencia visual BitChord, sin
/// copiar su código): un solo margen de página, radios de portada/
/// tarjeta/pastilla y tipografía de título grande y de sección para
/// Inicio, Biblioteca, Buscar, álbum/playlist, artista y detalle de
/// rola. Las pantallas usan estos valores en vez de números sueltos.
abstract final class PocoyiDesign {
  static const double pageMargin = 20;
  static const double coverRadius = 14;
  static const double cardRadius = 18;
  static const double rowCoverRadius = 10;
  static const double shelfCoverRadius = 12;
  static const double detailCoverRadius = 18;

  /// Título grande de raíz de pestaña (Biblioteca/Descargas de la
  /// captura: grande, negrita, tracking cerrado).
  static const TextStyle tabTitle = TextStyle(
    fontSize: 34,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.5,
    height: 1.1,
  );

  /// Título de sección ("Agregados recientemente").
  static const TextStyle sectionTitle = TextStyle(
    fontSize: 23,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
  );

  /// Rosa de la insignia de descargas activas (captura: círculo rosa
  /// claro con el número en oscuro).
  static const Color badgeBackground = Color(0xFFFFC9D1);
  static const Color badgeForeground = Color(0xFF7A1020);
}

/// Opacidades de tinte Mornye (§2.2).
/// navigation: oscuro 0.36 / claro 0.49; chrome: oscuro 0.60 / claro 0.70;
/// panel 0.60 (fuerte 0.80); con color de portada: navegación 0.24, chrome 0.36.
/// Claridad por defecto 0.75.
abstract final class MornyeTint {
  static const double navigationDark = 0.36;
  static const double navigationLight = 0.49;
  static const double chromeDark = 0.60;
  static const double chromeLight = 0.70;
  static const double panel = 0.60;
  static const double panelStrong = 0.80;
  static const double navigationWithCover = 0.24;
  static const double chromeWithCover = 0.36;
  static const double defaultClarity = 0.75;
}

/// Muelles de Mornye (`lib/theme/app_motion.dart`).
///
/// En Flutter los muelles se expresan como [SpringDescription] para usar
/// con [SpringSimulation]: rigidez = (2π/T)² (masa 1),
/// amortiguación = 2 · dampingRatio · √(rigidez),
/// dampingRatio ≈ 1 − rebote.
class MornyeSpring {
  const MornyeSpring(this.durationMs, this.bounce);

  /// Muelle a partir de duración (ms) y rebote (0-1) estilo SwiftUI.
  SpringDescription get description {
    final t = durationMs / 1000.0;
    final stiffness = math.pow(2 * math.pi / t, 2).toDouble();
    final dampingRatio = 1.0 - bounce;
    final damping = 2 * dampingRatio * math.sqrt(stiffness); // masa 1
    return SpringDescription(mass: 1, stiffness: stiffness, damping: damping);
  }

  final int durationMs;
  final double bounce;
}

abstract final class MornyeSprings {
  static const fast = MornyeSpring(250, 0);
  static const standard = MornyeSpring(350, 0);
  static const slow = MornyeSpring(500, 0);
  static const snappy = MornyeSpring(350, 0.15);
  static const carry = MornyeSpring(480, 0.15);
  static const landing = MornyeSpring(500, 0.22);
  static const glassPress = MornyeSpring(300, 0.25);
  static const glassMorph = MornyeSpring(480, 0.22);
  static const effectsFast = MornyeSpring(150, 0);
  static const effects = MornyeSpring(250, 0);
}

/// Tamaños de la barra inferior Mornye (§6.4).
abstract final class MornyeBarSizes {
  static const double sideMargin = 20;
  static const double bottomMargin = 8;
  static const double maxWidth = 600;
  static const double iconSize = 26;
  static const double labelSize = 11.5;
  static const double minItemHeight = 56;
  static const double compactCircle = 54;
  static const double playerRowHeight = 52;

  /// Hueco entre la pastilla del reproductor y la barra de pestañas
  /// (Mornye `tabGap` 8 con pestañas de vidrio: el pad de 8 de
  /// MornyeTabBar ya lo reserva; aquí la píldora es de 64 sin pad, así
  /// que el hueco va explícito).
  static const double playerGap = 8;

  /// Altura total en estado normal: 48 (pastilla) + 8 (hueco) + 64
  /// (barra) = 120. El video muestra ese hueco entre pastilla y barra.
  static const double normalHeight = playerRowHeight + playerGap + tabBarHeight;

  /// Claro inferior del contenido según el cromo REAL que se ve.
  ///
  /// 4.1: la 4.0 usaba un fijo de 152 dp (120 barra + 8 margen + 24
  /// aire) y dejaba un hueco negro enorme abajo cuando no sonaba nada
  /// (sin píldora solo hacen falta 64 dp) o cuando la barra estaba
  /// plegada (solo 52 dp de círculos). Ahora el despeje sigue al
  /// estado real: plegada 52, desplegada sin rola 64, desplegada con
  /// rola 120, más el inset del sistema y 8 dp de aire. La barra va
  /// pegada hasta abajo (sin el margen flotante de 8 dp de la 4.0),
  /// así el contenido queda justo encima de ella.
  static double contentBottomInset({
    required bool collapsed,
    required bool hasPlayer,
    required double systemBottomInset,
  }) {
    // 1.0.6+59: despeje SIEMPRE completo (reproductor + secciones
    // + aire), aunque la barra esté plegada o no suene nada: al
    // llegar hasta abajo el cromo se despliega y el último
    // contenido quedaba amontonado debajo de la barra.
    return normalHeight + systemBottomInset + 24;
  }

  /// Altura EXACTA de la MornyeSelectionPill ("la pastillita
  /// deslizante"): 5 (pad píldora) + 54 (ítem minHeight) + 5 = 64.
  /// Medido en Mornye real (head a5ee06b): mornye_chrome.dart:755-758
  /// (padding vertical 5) y :805 (minHeight 54). La barra de pestañas
  /// mide exactamente esto — sin el pad exterior de 8+8 de MornyeTabBar
  /// (que la dejaba en 80) — por decisión del usuario en la fase 3.3.
  static const double tabBarHeight = 66;
  static const double miniCover = 42;
  static const double foldThresholdDp = 28;
}

/// Medidas del reproductor Mornye (fase 3.3, port fiel del clon
/// `mornyeapp/Mornye`: `now_playing_screen.dart`,
/// `mornye_player_layout.dart`, `player_playback_controls.dart`,
/// `player_lyrics.dart`, `player_lyrics_line_style.dart`,
/// `mornye_player_slider.dart`, `player_volume_control.dart`,
/// `mornye_player_queue.dart`, `now_playing_route.dart`,
/// `app_tokens.dart`).
abstract final class MornyePlayer {
  /// Portada: radio 12, escala 0.73 al pausar (TweenAnimationBuilder
  /// con panel motion), 0.94 es solo el crecimiento de una portada
  /// nueva en crossfade (`player_artwork.dart:19`).
  static const double coverRadius = 12;
  static const double coverMaxPhone = 360;
  static const double coverMaxLarge = 520;
  static const double coverPausedScale = 0.73;
  static const double coverGrowFrom = 0.94;

  /// Header compacto (letra/cola abiertas): portada 72 dp (56 en
  /// ventana corta), título 18 / artista 16.
  static const double compactCover = 76;
  static const double compactCoverShort = 60;

  /// Inset de contenido: 28 + horizontalInset 8 = 36
  /// (`mornyeLyricsContentInset`, `mornye_player_layout.dart:36`).
  static const double contentInset = 36;

  /// Header: botón 48 dp, icono compacto 28 dp, títulos 20/18 w600
  /// lineHeight 1.2, artista onSurface alfa 0.72.
  static const double headerButtonSize = 50;
  static const double compactIconSize = 29;
  static const double headerLineHeight = 1.2;
  static const double artistAlpha = 0.72;
  static const double titleFontSize = 21;
  static const double artistFontSize = 19;

  /// Timeline: padding horizontal 28, tiempos bodySmall
  /// onSurfaceVariant, levantados -12 dp bajo la pista
  /// (`mornyeTimelineLineLift`), línea de 23 dp.
  static const double timelinePadding = 28;
  static const double timelineLineLift = 12;
  static const double timelineLineHeight = 23;

  /// Slider de seek: track 6 dp, SIN perilla (verificado contra el
  /// video de Mornye: la pista es una banda fina sin thumb).
  static const double seekTrackHeight = 6;
  static const double seekThumbRadius = 0;
  static const double seekOverlayRadius = 24;

  /// Transporte (teléfono, no compacto): saltos 40 dp, play 60 dp
  /// sonando / 54 dp en pausa, mismo objetivo táctil de 68 dp,
  /// iconos de modo 20 dp, padding horizontal 32.
  static const double skipIconSize = 42;
  static const double playIconPlaying = 62;
  static const double playIconPaused = 56;
  static const double playTouchTarget = 70;
  static const double modeIconSize = 21;
  static const double transportPaddingH = 32;

  /// Volumen: alto 44 dp, pista 6 dp, activo blanco 0.70, inactivo
  /// 0.12, bocinas 16 dp alfa 0.54.
  static const double volumeHeight = 44;
  static const double volumeTrackHeight = 6;

  /// Fila inferior: 72% del ancho, spaceBetween; fila "Playing on"
  /// 36 dp solo si alto ≥ 720 dp; headroom de controles 6 dp.
  static const double bottomRowWidthFactor = 0.72;
  static const double playingOnRowHeight = 36;
  static const double playingOnMinHeight = 720;
  static const double controlsHeadroom = 6;

  /// Letra: 34 sp bold, lineHeight 1.3 (verificado contra el video y
  /// el código real de Mornye; el 1.4 de la 3.3 estaba mal), padding
  /// vertical 10 dp, inactiva alfa 0.48 (escala 0.96), focusInset 6% de
  /// la altura clamped 16–48, lista con inset horizontal 36.
  static const double lyricFontSize = 35;
  static const double lyricLineHeight = 1.3;
  static const double lyricPaddingV = 10;
  static const double lyricInactiveAlpha = 0.48;
  static const double lyricInactiveScale = 0.96;
  static const double lyricListInset = 36;

  /// Cierre por arrastre: con poquito deslizar hacia abajo ya baja
  /// (pedido del usuario, 1.0.6 fixed). Antes pedía bajar 30% de la
  /// pantalla o soltar a 1 altura/s, y un deslizamiento corto se
  /// quedaba suspendido a media pantalla. Ahora basta bajar unos
  /// 28 dp (o 3.5% del alto) o soltar con velocidad hacia abajo
  /// moderada; solo un aventón claro hacia arriba lo regresa.
  static const double dismissProgress = 0.035;
  static const double dismissDistance = 28;
  static const double dismissVelocity = 180; // dp/s hacia abajo
  static const double dismissCancelVelocity = -350; // dp/s hacia arriba

  /// Auto-ocultado de controles en letra (`PlayerControlsIdleHide`):
  /// 5 s.
  static const Duration idleHideDelay = Duration(seconds: 5);
}
