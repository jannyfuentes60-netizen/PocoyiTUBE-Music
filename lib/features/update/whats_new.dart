/// Novedades por versión oficial, incrustadas en la app.
///
/// Al actualizar, la primera entrada muestra estas notas con botón
/// "Entendido" (ver UpdateController). Van incrustadas y no solo en
/// update.json porque tras instalar, update.json ya puede anunciar
/// la siguiente versión: las notas que se muestran tienen que ser
/// las de la versión que se acaba de instalar.
///
/// Clave: versionCode BASE (sin el +1000/+2000/+4000 de arquitectura).
/// Cada release oficial agrega su entrada aquí en el mismo cambio.
const Map<int, ({String es, String en})> whatsNewByBaseVersionCode =
    <int, ({String es, String en})>{
      31: (
        es:
            '¡Llegó la 1.0 oficial de PocoyiTUBE Music!\n\n'
            '• Álbumes, playlists y artistas suenan en orden; la '
            'música similar entra solo cuando se acaba la colección.\n'
            '• Descargas para cada arquitectura de celular: la app '
            'baja la que le toca a tu equipo y pesa menos.\n'
            '• El actualizador revisa cada vez que entras y solo '
            'trae versiones oficiales.\n'
            '• Liquid glass de Mornye, scroll fluido y optimización '
            'para cualquier papa, sin perder el vidrio.\n'
            '• Descargas con la mejor letra disponible incrustada.',
        en:
            'PocoyiTUBE Music 1.0 is officially here!\n\n'
            '• Albums, playlists and artists play in order; similar '
            'music only kicks in when the collection ends.\n'
            '• Downloads for every phone architecture: the app gets '
            'the one for your device, so it weighs less.\n'
            '• The updater checks every time you open the app and '
            'only brings official releases.\n'
            '• Mornye liquid glass, smooth scrolling and optimization '
            'for any potato phone, without losing the glass.\n'
            '• Downloads with the best available lyrics embedded.',
      ),
      32: (
        es:
            '¡Llegó la 1.0 oficial de PocoyiTUBE Music!\n\n'
            '• Álbumes, playlists y artistas suenan en orden; la '
            'música similar entra solo cuando se acaba la colección.\n'
            '• Contcanción tu música con los botones de audífonos y '
            'bocinas externos: play, pausa, siguiente, anterior y '
            'adelantar/retroceder.\n'
            '• Descargas para cada arquitectura de celular: la app '
            'baja la que le toca a tu equipo y pesa menos.\n'
            '• El actualizador revisa cada vez que entras y solo '
            'trae versiones oficiales.\n'
            '• Liquid glass de Mornye, scroll fluido y optimización '
            'para cualquier papa, sin perder el vidrio.\n'
            '• Descargas con la mejor letra disponible incrustada.',
        en:
            'PocoyiTUBE Music 1.0 is officially here!\n\n'
            '• Albums, playlists and artists play in order; similar '
            'music only kicks in when the collection ends.\n'
            '• Control your music with headphone and speaker buttons: '
            'play, pause, next, previous and seek.\n'
            '• Downloads for every phone architecture: the app gets '
            'the one for your device, so it weighs less.\n'
            '• The updater checks every time you open the app and '
            'only brings official releases.\n'
            '• Mornye liquid glass, smooth scrolling and optimization '
            'for any potato phone, without losing the glass.\n'
            '• Downloads with the best available lyrics embedded.',
      ),
      33: (
        es:
            'PocoyiTUBE Music 1.0.1\n\n'
            '• Pausar con los audífonos o la bocina ya no cierra '
            'la app: solo pausa y reanudas con el mismo botón.\n'
            '• Las actualizaciones se buscan solo al entrar a la '
            'aplicación.',
        en:
            'PocoyiTUBE Music 1.0.1\n\n'
            '• Pausing with your headphones or speaker no longer '
            'closes the app: it just pauses, and the same button '
            'resumes.\n'
            '• Updates are checked only when you open the app.',
      ),
      34: (
        es:
            'PocoyiTUBE Music 1.0.2\n\n'
            '• El botón de actualizaciones ya funciona: tócalo y '
            'busca de verdad, con el resultado a la vista.\n'
            '• En PC ya no sale el icono de la personita y el '
            'botón de Ajustes abre como debe.',
        en:
            'PocoyiTUBE Music 1.0.2\n\n'
            '• The updates button works now: tap it and it really '
            'checks, with the result on screen.\n'
            '• On PC the little person icon is gone and the '
            'Settings button opens properly.',
      ),
      35: (
        es:
            'PocoyiTUBE Music 1.0.3\n\n'
            '• El liquid glass se ve igual deslizando y en reposo: '
            'ya no pierde los bordes 3D ni se pone más brilloso '
            'al soltar.\n'
            '• En el menú de 3 puntos el vidrio y las opciones '
            'grandes se quedan fijos: solo se desliza la lista de '
            'opciones.',
        en:
            'PocoyiTUBE Music 1.0.3\n\n'
            '• Liquid glass looks the same while scrolling and at '
            'rest: it no longer loses its 3D edges or gets brighter '
            'when you let go.\n'
            '• In the three-dot menu the glass and the big options '
            'stay put: only the options list scrolls.',
      ),
      36: (
        es:
            'PocoyiTUBE Music 1.0.4\n\n'
            '• El reproductor ya no es un cuadrado simple: la '
            'portada llena la pantalla y sus colores continúan '
            'abajo con blur hasta los controles.\n'
            '• Si el álbum tiene portada animada, se pone sola '
            'en el reproductor.',
        en:
            'PocoyiTUBE Music 1.0.4\n\n'
            '• The player is no longer a plain square: the '
            'artwork fills the screen and its colors continue '
            'below with blur all the way to the controls.\n'
            '• If the album has animated artwork, it shows up '
            'in the player by itself.',
      ),
      97: (
        es:
            'PocoyiTUBE Music 1.0.8\n\n'
            '• Ecualizador nuevo: Manual con 7 bandas, presets, '
            'preamplificador y balance, o Dinámico con pad de tono '
            'Amplio/Enfocado. Solo suena el modo seleccionado; el '
            'otro se guarda sin sumarse.\n'
            '• Mejora DSP por canción al instante y lossless buscando '
            'solo en segundo plano, sin retrasar al reproducir, cambiar '
            'o mezclar con AutoMix.\n'
            '• Diseño y fluidez renovados: Ajustes como BitChord, '
            'liquid glass de Mornye, títulos grandes que colapsan '
            'continuo, Ver todo a todo el espacio y solo el botón '
            'de 3 puntos en canciones y listas.\n'
            '• Arreglos de tacto y scroll: primer toque, menús, '
            'división reproductor/secciones y Buscar con teclado '
            'sin que la barra se vaya arriba.',
        en:
            'PocoyiTUBE Music 1.0.8\n\n'
            '• New equalizer: Manual with 7 bands, presets, '
            'preamp and balance, or Dynamic with a Broad/Focused '
            'tone pad. Only the selected mode affects the sound; '
            'the other is saved without being added.\n'
            '• Instant per-song DSP enhancement, with lossless '
            'searching only in the background so tapping, skipping '
            'and AutoMix are never delayed.\n'
            '• Renewed design and fluidity: BitChord-style '
            'Settings, Mornye liquid glass, large titles that '
            'collapse continuously, full-space See all pages and '
            'only the three-dot button on songs and lists.\n'
            '• Touch and scroll fixes: first tap, menus, the '
            'player/sections split and Search with the keyboard '
            'without the bar jumping to the top.',
      ),
      98: (
        es:
            'PocoyiTUBE Music 1.0.9 (prueba)\n\n'
            '• Radio infinita: iníciala desde los 3 puntos de una '
            'canción, artista, álbum o playlist, o desde el menú del '
            'reproductor, y siguen canciones parecidas sin acabarse.\n'
            '• La radio carga más antes de que se acabe la cola, '
            'sin repetir en corto; en A continuación ves qué sigue, '
            'puedes salir de la radio y reintentar si la fuente '
            'falla.',
        en:
            'PocoyiTUBE Music 1.0.9 (test)\n\n'
            '• Infinite radio: start it from the 3-dot menu of a '
            'song, artist, album or playlist, or from the player '
            'menu, and similar songs keep coming.\n'
            '• Radio loads more before the queue runs out, without '
            'short repeats; Up Next shows what is coming, lets you '
            'exit radio and retry if the source fails.',
      ),
      99: (
        es:
            'PocoyiTUBE Music 1.0.9 (prueba)\n\n'
            '• Nueva sección Radio: los mixes que YouTube Music '
            'hace según los gustos de tu cuenta, o mixes '
            'recomendados sin sesión. Toca uno y comienza al '
            'instante con su cola y relleno infinito.\n'
            '• Si la app se cierra en Buscar o Biblioteca '
            'escuchando una canción, al abrir queda como estaba: '
            'misma sección, misma canción y posición, lista para '
            'reanudar.',
        en:
            'PocoyiTUBE Music 1.0.9 (test)\n\n'
            '• New Radio section: the mixes YouTube Music makes '
            'from your account taste, or recommended mixes '
            'signed out. Tap one and it starts instantly with '
            'its queue and infinite refill.\n'
            '• If the app closes in Search or Library while a '
            'song is playing, reopening restores the same '
            'section, song and position, ready to resume.',
      ),
      100: (
        es:
            'PocoyiTUBE Music 1.0.9 (prueba)\n\n'
            '• Letra estable: ya no parpadea entre portada y letra '
            'ni salta de línea en línea; la línea activa se centra '
            'con suavidad.\n'
            '• AutoMix más suave: el cambio de ritmo ya no se '
            'traba al mezclar.\n'
            '• El menú de tres puntos se desplaza con más '
            'fluidez, e Ir al álbum ahora dice Ir al single o Ir '
            'al EP cuando corresponde, sin bloquear la app si no '
            'encuentra la colección.\n'
            '• Textos en español neutro en toda la app.',
        en:
            'PocoyiTUBE Music 1.0.9 (test)\n\n'
            '• Stable lyrics: no more flickering between artwork '
            'and lyrics or jumping line to line; the active line '
            'centers smoothly.\n'
            '• Smoother AutoMix: tempo changes no longer stutter '
            'while mixing.\n'
            '• The three-dot menu scrolls more smoothly, and Go '
            'to album now says Go to single or Go to EP when '
            'applicable, without freezing the app if the '
            'collection is not found.',
      ),
    };

/// Notas de novedades para [baseVersionCode] en [languageCode]
/// ('es' o 'en'), o null si esa versión no trae notas incrustadas.
String? whatsNewNotes(int baseVersionCode, String languageCode) {
  final entry = whatsNewByBaseVersionCode[baseVersionCode];
  if (entry == null) return null;
  return languageCode == 'en' ? entry.en : entry.es;
}
