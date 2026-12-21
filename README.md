<div align="center">

# PocoyiTUBE Music

**Un reproductor de música libre y de código abierto, con dos diseños a elegir:
Liquid Glass o Material 3 Expressive.**

[![Versión oficial](https://img.shields.io/github/v/release/jannyfuentes60-netizen/PocoyiTUBE-Music?label=oficial&color=1db954)](https://github.com/jannyfuentes60-netizen/PocoyiTUBE-Music/releases/latest)
[![Licencia](https://img.shields.io/badge/licencia-GPL--3.0-blue)](LICENSE)
[![Plataformas](https://img.shields.io/badge/plataformas-Android%20%7C%20iOS%20%7C%20Windows-lightgrey)](#descargas)
[![Página oficial](https://img.shields.io/badge/web-pocoyitube.vercel.app-black)](https://pocoyitube.vercel.app)

[Descargar](#descargas) · [Funciones](#funciones) · [Diseños](#dos-diseños-un-solo-reproductor) · [Compilar](#compilar-desde-el-código) · [Créditos](#créditos-y-licencias)

</div>

---

PocoyiTUBE Music reproduce música en streaming, sin anuncios y sin cuentas
pagadas. La configuración inicial se presenta en Material 3 y, al final,
cada persona elige el diseño que prefiera: **Material 3 Expressive** o
**Liquid Glass**. El color de Material 3 se puede cambiar en cualquier
momento desde Ajustes → Apariencia.

La versión oficial actual es **1.0.12** para Android.

## Funciones

- **Inicio, Radio, Biblioteca y Buscar** con secciones reales de YouTube
  Music: recomendaciones, mixes, novedades y búsqueda con sugerencias en
  vivo. Sin resultados inventados: si una sección no carga, la app lo dice.
- **DJ Pocoyin IA**: una sesión infinita armada con tus gustos (historial,
  favoritos, descargas y playlists). Pocoyin aparece como una pista más
  dentro del reproductor normal y presenta un bloque cada tres canciones,
  en español o inglés según el idioma del teléfono.
- **Radio infinita** desde cualquier canción, álbum o playlist, con su
  propia sección Radio.
- **AutoMix**: mezcla automática tipo DJ entre canciones, con duración
  inteligente o manual, y creador de transiciones con presets (incluido el
  preset Alternado). Las transiciones guardadas se aplican solas.
- **Lossless integrado**: cuando existe una fuente FLAC verificada, la app
  la reproduce en segundo plano sin retrasar el inicio ni el cambio de
  canción. La etiqueta de formato es honesta: solo FLAC, WAV o ALAC
  verificados se marcan «sin pérdida»; OPUS, MP3, M4A, AAC y OGG se marcan
  «con pérdida».
- **Letra sincronizada** con el tiempo real del proveedor, barrido por
  palabra cuando existe ese dato, coros en su propia línea y cuenta atrás
  en los silencios instrumentales. Sin tiempos inventados.
- **Ecualizador** manual de 7 bandas con presets, preamplificador y
  balance, y modo dinámico con panel de tono. Solo suena el modo
  seleccionado; el otro se guarda sin sumarse. Mejora DSP opcional por
  canción.
- **Descargas** con elección de formato y calidad, progreso visible y
  Biblioteca actualizada en vivo, sin reiniciar la app.
- **Playlists de tu cuenta**: inicia sesión dentro de la app (sin navegador
  externo) para ver y crear playlists, y agregar canciones desde el menú
  de tres puntos.
- **Discord Rich Presence**: inicia sesión dentro de la app y tu estado
  muestra la canción que suena. Sin pegar IDs ni claves: todo viene
  configurado.
- **Portadas reales** en buena calidad, artistas completos y seleccionables,
  filtro en todas las listas y controles externos (notificación, pantalla
  de bloqueo, Bluetooth y auriculares).
- **Actualizador integrado**: avisa solo de versiones oficiales y permite
  comprobar actualizaciones manualmente desde Ajustes.

> **En prueba:** el **Wrapped** (tu resumen de escucha: minutos, canciones
> y artistas más escuchados, hábitos y póster para compartir, en
> Ajustes → Tus datos) está disponible en la versión de prueba. Todavía no
> forma parte de la versión oficial.

## Dos diseños, un solo reproductor

| | Liquid Glass | Material 3 Expressive |
|---|---|---|
| Barra inferior | Pastilla de vidrio flotante | NavigationBar de Material |
| Superficies | Vidrio con desenfoque y borde 3D | Superficies tonales planas |
| Iconos | Estilo iOS | Material Symbols |
| Color | Tintes del vidrio | Semilla elegible (8 colores) o color dinámico del sistema en Android |

El diseño se cambia en **Ajustes → Apariencia → Diseño**, sin perder la
biblioteca ni la sesión. En iPhone, Liquid Glass usa el vidrio nativo de
Apple (iOS 26 o posterior) y la tipografía SF Pro del sistema.

## Descargas

### Android (oficial)

| Arquitectura | Enlace |
|---|---|
| arm64-v8a (la mayoría de teléfonos actuales) | [pocoyitube-arm64-v8a.apk](https://github.com/jannyfuentes60-netizen/PocoyiTUBE-Music/releases/latest/download/pocoyitube-arm64-v8a.apk) |
| armeabi-v7a | [pocoyitube-armeabi-v7a.apk](https://github.com/jannyfuentes60-netizen/PocoyiTUBE-Music/releases/latest/download/pocoyitube-armeabi-v7a.apk) |
| x86_64 | [pocoyitube-x86_64.apk](https://github.com/jannyfuentes60-netizen/PocoyiTUBE-Music/releases/latest/download/pocoyitube-x86_64.apk) |
| Universal | [pocoyitube.apk](https://github.com/jannyfuentes60-netizen/PocoyiTUBE-Music/releases/latest/download/pocoyitube.apk) |

Estos enlaces siempre descargan la última versión oficial. Cada versión
oficial se instala encima de la anterior sin perder la biblioteca. Si
Play Protect muestra una advertencia, elige «Más detalles» → «Instalar de
todos modos».

### iPhone (prueba, AltStore)

La versión para iPhone se distribuye como IPA sin firmar para
[AltStore](https://altstore.io): cada persona la firma con su propio Apple
ID gratuito (caduca a los 7 días y se renueva desde AltStore).

```
https://github.com/jannyfuentes60-netizen/PocoyiTUBE-Music/releases/download/ios-prueba/pocoyitube-ios-altstore.ipa
```

### Windows (prueba)

El instalador de Windows está en la pre-release
[`windows-prueba`](https://github.com/jannyfuentes60-netizen/PocoyiTUBE-Music/releases/tag/windows-prueba).
Es una versión de prueba: puede mostrar la advertencia de SmartScreen por
no estar firmado.

### Versiones de prueba

Las funciones nuevas se prueban antes en la pre-release
[`prueba`](https://github.com/jannyfuentes60-netizen/PocoyiTUBE-Music/releases/tag/prueba)
(Android) e [`ios-prueba`](https://github.com/jannyfuentes60-netizen/PocoyiTUBE-Music/releases/tag/ios-prueba)
(iPhone). El actualizador de la app solo anuncia versiones oficiales,
nunca versiones de prueba.

## Plataformas

| Plataforma | Estado | Notas |
|---|---|---|
| Android | **Oficial 1.0.12** | arm64-v8a, armeabi-v7a, x86_64 y universal |
| iPhone | Prueba (AltStore) | IPA sin firmar; Liquid Glass y SF Pro nativos |
| Windows | Prueba | Instalador sin firmar |

## Tecnología

- **Interfaz**: Flutter/Dart, con Riverpod y GoRouter. El vidrio Liquid
  Glass en Android se dibuja con Impeller; en iPhone se usa el efecto de
  vidrio nativo de UIKit.
- **Audio en Android**: ExoPlayer con MediaSession, servicios en primer
  plano, Cast y controles externos.
- **Motor**: InnerTube para el catálogo y las recomendaciones; yt-dlp y
  ffmpeg en Android para resolución y descargas. En iPhone y Windows, un
  motor Dart equivalente (sin subprocesos).
- **Datos locales**: Room/DataStore en Android; sesiones de YouTube y
  Discord cifradas en el dispositivo. Nada se sube a servidores propios.

## Compilar desde el código

Requisitos: Flutter 3.47.9 (canal estable) y, para Android, el SDK de
Android con JDK 17.

```bash
git clone https://github.com/jannyfuentes60-netizen/PocoyiTUBE-Music.git
cd PocoyiTUBE-Music
git checkout flutter-2.0
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi
```

La rama principal de desarrollo es `flutter-2.0`. Las compilaciones
oficiales se generan en GitHub Actions y se publican como releases; los
APK oficiales van firmados con la clave del proyecto, por lo que una
compilación local no se instala encima de la oficial sin desinstalarla
antes.

## Privacidad

- Sin cuentas pagadas, sin anuncios y sin rastreadores propios.
- El inicio de sesión de YouTube y Discord ocurre dentro de la app; las
  sesiones se guardan cifradas en el teléfono y no se comparten.
- El historial de escucha (incluido el del Wrapped de prueba) se guarda
  solo en el dispositivo.

## Créditos y licencias

PocoyiTUBE Music es software libre bajo la
[GNU General Public License v3.0](LICENSE).

- **Mornye** (© 2026 zarzet, LGPL-3.0-only): el vidrio Liquid Glass y
  varios componentes de interfaz se adaptan de
  [Mornye](https://github.com/mornyeapp/Mornye) con sus valores exactos.
  Detalle completo en [NOTICE](NOTICE) y texto de licencia en
  `licenses/Mornye-LGPL-3.0.txt`.
- **liquid_glass_widgets** (Sebastian Degenaar): MIT.
- **InnerTubeX**: GPL-3.0.
- **yt-dlp / youtubedl-android**: Unlicense.
- **Inter** (tipografía en Android y Windows): SIL Open Font License 1.1,
  texto en `licenses/Inter-OFL-1.1.txt`. En iPhone se usa la SF Pro del
  sistema, sin incluir archivos de Apple en el repositorio.

PocoyiTUBE Music no está afiliado a YouTube, Google, Apple, Discord ni
Spotify. Todas las marcas pertenecen a sus respectivos propietarios.

---

<div align="center">

Hecho por **DJ Faraón** · [pocoyitube.vercel.app](https://pocoyitube.vercel.app)

</div>
