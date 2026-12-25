import 'package:flutter/widgets.dart';

/// Textos visibles de PocoyiTUBE Music (5.4).
///
/// Solo se ofrecen idiomas completos: español e inglés. Los títulos
/// de canciones, artistas, álbumes y secciones que llegan de YouTube
/// Music no pasan por aquí: se muestran tal como vienen.
class AppStrings {
  const AppStrings(this.languageCode);

  final String languageCode;
  bool get _en => languageCode == 'en';
  String _t(String es, String en) => _en ? en : es;

  static AppStrings of(BuildContext context) =>
      AppStrings(Localizations.localeOf(context).languageCode);

  // Navegación y acciones generales.
  String get home => _t('Inicio', 'Home');
  String get library => _t('Biblioteca', 'Library');
  String get search => _t('Buscar', 'Search');
  String get settings => _t('Ajustes', 'Settings');
  String get settingsSectionPersonalize => _t('Personaliza', 'Personalize');
  String get settingsSectionYourMusic => _t('Tu música', 'Your music');
  String get settingsSectionApp => _t('La app', 'The app');
  String get connections => _t('Conexiones', 'Connections');
  String get connectionsSubtitle => _t(
    'Tu cuenta de YouTube para recomendaciones',
    'Your YouTube account for recommendations',
  );
  String get youtubeConnected => _t('Conectado', 'Connected');
  String get youtubeNotConnected => _t('Sin conectar', 'Not connected');
  String get connectYouTube => _t('Conectar YouTube', 'Connect YouTube');
  String get disconnectYouTube => _t('Desconectar', 'Disconnect');
  String get youtubeLoginHint => _t(
    'Inicia sesión con tu cuenta de YouTube. Tu sesión se guarda solo en este teléfono y se usa para tus recomendaciones y para escuchar música con tu cuenta.',
    'Sign in with your YouTube account. Your session stays only on this phone and is used for your recommendations and to listen with your account.',
  );
  String get youtubeLoginWaiting => _t(
    'Cuando termines de iniciar sesión, toca Listo.',
    'When you finish signing in, tap Done.',
  );
  String get youtubeLoginFailed => _t(
    'Todavía no quedó la sesión. Termina de iniciar sesión e inténtalo otra vez.',
    'The session is not ready yet. Finish signing in and try again.',
  );
  String get pasteYouTubeCookie =>
      _t('Pegar cookie de YouTube', 'Paste YouTube cookie');
  String get pasteYouTubeCookieHint => _t(
    'Si Google bloquea el navegador interno, inicia sesión en music.youtube.com en tu navegador, copia el header Cookie y pégalo aquí. Se guarda solo en este teléfono.',
    'If Google blocks the in-app browser, sign in at music.youtube.com in your browser, copy the Cookie header and paste it here. It stays only on this phone.',
  );
  String get losslessSources => _t('Fuentes lossless', 'Lossless sources');
  String get losslessSourcesHint => _t(
    'PocoyiTUBE Lossless ya viene integrado, sin pegar link. Si tiene la canción en FLAC real, suena eso; si no, YouTube Music normal. Puedes agregar más addons por URL.',
    'PocoyiTUBE Lossless is built in, no link to paste. If it has the song in real FLAC, that plays; otherwise normal YouTube Music. You can add more addons by URL.',
  );
  String get addAddon => _t('Agregar addon', 'Add addon');
  String get addonUrlHint => _t(
    'Pega la URL del addon o de su manifest.json',
    'Paste the addon URL or its manifest.json URL',
  );
  String get addonCheck => _t('Probar', 'Test');
  String get addonRemove => _t('Quitar', 'Remove');
  String get addonOk => _t('Funcionando', 'Working');
  String get addonDown => _t('No responde', 'Not responding');
  String get addonOff => _t('Apagado', 'Off');
  String get addonChecking => _t('Probando…', 'Checking…');
  String get addonRemoved => _t('Quitado', 'Removed');
  String get addonUntested => _t('Sin probar', 'Untested');
  String get addonBitchordOnly => _t(
    'Solo acepta la app oficial de BitChord',
    'Only accepts the official BitChord app',
  );
  String get addonStreamingOnly => _t('Solo streaming', 'Streaming only');
  String get addonQuality => _t('Calidad', 'Quality');
  String get done => _t('Listo', 'Done');
  String get close => _t('Cerrar', 'Close');
  String get back => _t('Atrás', 'Back');
  String get clear => _t('Limpiar', 'Clear');
  String get delete => _t('Borrar', 'Delete');
  String get retry => _t('Reintentar', 'Retry');
  String get play => _t('Reproducir', 'Play');
  String get download => _t('Descargar', 'Download');
  String get downloads => _t('Descargas', 'Downloads');
  String get options => _t('Opciones', 'Options');
  String get moreOptions => _t('Más opciones', 'More options');
  String get share => _t('Compartir', 'Share');
  String get save => _t('Guardar', 'Save');
  String get cancel => _t('Cancelar', 'Cancel');
  String get ok => 'OK';
  String get unavailable => _t('No disponible', 'Not available');
  String get explicit => _t('Explícito', 'Explicit');
  String get editHome => _t('Editar Inicio', 'Edit Home');
  String get listsOpenElsewhere => _t(
    'Las listas se abren en una pantalla aparte',
    'Playlists open on a separate screen',
  );
  String get couldNotReadVideo => _t(
    'No se pudo leer ese video de YouTube.',
    'Could not read that YouTube video.',
  );

  // Inicio.
  String get recentlyAdded => _t('Añadidos recientemente', 'Recently added');
  String get madeForYou => _t('Hecho para ti', 'Made for you');
  String get nothingHereYet => _t('Aún no hay nada aquí', 'Nothing here yet');
  String get homeLoadFailed => _t(
    'No pudimos cargar tus secciones. Revisa tu conexión e inténtalo de nuevo.',
    'We could not load your sections. Check your connection and try again.',
  );
  String get editHomeHint => _t(
    'Elige qué secciones aparecen en Inicio y en qué orden.',
    'Choose which sections appear on Home and in what order.',
  );
  String get mixesSubtitle => _t(
    'Las mezclas y los lanzamientos del día.',
    'Mixes and today’s releases.',
  );
  String get quickPicksSubtitle => _t(
    'Tus canciones para escuchar rápido.',
    'Your songs for a quick listen.',
  );
  String get recentlyAddedSubtitle => _t(
    'Lo último que llegó a tu biblioteca.',
    'The latest additions to your library.',
  );
  String get recommendationsSubtitle => _t(
    'Sugerencias según lo que escuchas.',
    'Suggestions based on what you listen to.',
  );
  String get topPicks => _t('Selecciones para ti', 'Top Picks for You');
  String get reset => _t('Restablecer', 'Reset');
  String get recentlyPlayedSubtitle =>
      _t('Lo que escuchaste hace poco.', 'What you listened to recently.');
  String get searchSongsArtists =>
      _t('Canciones, artistas…', 'Songs, artists…');
  String get searchSongsArtistsLists =>
      _t('Canciones, artistas, listas…', 'Songs, artists, playlists…');
  String searchIn(String source) => _t('Busca en $source', 'Search $source');
  String get recentlyPlayed =>
      _t('Reproducido recientemente', 'Recently played');
  String get quickPlay => 'Quick play';
  String get recommendedForYou =>
      _t('Recomendado para ti', 'Recommended for you');

  // Biblioteca / descargas.
  String get downloadsLoadFailed => _t(
    'No se pudieron cargar las descargas.',
    'Downloads could not be loaded.',
  );
  String get noDownloadsYet =>
      _t('No hay descargas todavía', 'No downloads yet');
  String get noDownloadsHint => _t(
    'Las canciones que descargues aparecerán aquí. Los archivos que ya bajaste con la versión Kotlin se importan al abrir la app por primera vez.',
    'Songs you download will appear here. Files downloaded with the Kotlin version are imported the first time you open the app.',
  );
  String get playlists => _t('Listas de reproducción', 'Playlists');
  String get playlistsInAccount =>
      _t('En tu cuenta de YouTube', 'In your YouTube account');
  String get playlistsLocal => _t('En esta app', 'In this app');
  String get createPlaylistInAccount =>
      _t('Crear playlist en tu cuenta', 'Create playlist in your account');
  String get fillWithRecommended => _t(
    'Llenarla con recomendadas de la app',
    'Fill it with app recommendations',
  );
  String get recommendedSongs =>
      _t('Recomendadas para ti', 'Recommended for you');
  String get createEmpty => _t('Crear vacía', 'Create empty');
  String get addedToAccountPlaylist =>
      _t('Agregada a la playlist', 'Added to the playlist');
  String get playlistCreated =>
      _t('Playlist creada en tu cuenta', 'Playlist created in your account');
  String get loadingPlaylists =>
      _t('Trayendo tus playlists…', 'Loading your playlists…');
  String get artists => _t('Artistas', 'Artists');
  String get albums => _t('Álbumes', 'Albums');
  String get songs => _t('Canciones', 'Songs');
  String get genres => _t('Géneros', 'Genres');
  String get folders => _t('Carpetas', 'Folders');
  String comingWithLocalLibrary(String label) => _t(
    '$label: llega con la biblioteca local.',
    '$label: coming with the local library.',
  );
  String get openAudio => _t('Abrir audio', 'Open audio');
  String get downloadCancelled =>
      _t('Descarga cancelada', 'Download cancelled');
  String get downloadDeleted => _t('Descarga borrada', 'Download deleted');
  String get downloadRetried => _t('Descarga reintentada', 'Download retried');
  String get downloadRetryFailed => _t(
    'No se pudo reintentar la descarga.',
    'The download could not be retried.',
  );
  String get cancelDownload => _t('Cancelar descarga', 'Cancel download');
  String get viewError => _t('Ver error', 'View error');
  String get downloadFailed => _t('La descarga falló.', 'The download failed.');
  String get recoveringMetadata =>
      _t('Se están recuperando los metadatos…', 'Recovering metadata…');
  String get addedRecently => _t('Agregados recientemente', 'Recently added');
  String downloadingCount(int count) =>
      _t('Descargando ($count)', 'Downloading ($count)');
  String downloadingPercent(int percent) =>
      _t('Descargando… $percent%', 'Downloading… $percent%');
  String get queued => _t('En cola', 'Queued');
  String get startingDownload => _t('Comenzando…', 'Starting…');
  String get cancelled => _t('Cancelada', 'Cancelled');
  String get downloading => _t('Descargando', 'Downloading');
  String get completed => _t('Completadas', 'Completed');
  String get failed => _t('Fallidas', 'Failed');
  String get inProgress => _t('En curso', 'In progress');
  String downloadedCount(int count) => _t(
    count == 1 ? '1 descarga' : '$count descargas',
    count == 1 ? '1 download' : '$count downloads',
  );

  /// Insignia de la pestaña Biblioteca (lectores de pantalla).
  String activeDownloadsSemantics(int count) => _t(
    count == 1 ? '1 descarga activa' : '$count descargas activas',
    count == 1 ? '1 active download' : '$count active downloads',
  );

  /// Duración corta del detalle de canción: "2 min".
  String durationMinutes(int minutes) => '$minutes min';

  /// Fecha larga real (descarga): "16 de julio de 2026" /
  /// "July 16, 2026". Sin paquete intl: meses a mano es/en.
  String longDate(DateTime date) {
    const esMonths = <String>[
      'enero',
      'febrero',
      'marzo',
      'abril',
      'mayo',
      'junio',
      'julio',
      'agosto',
      'septiembre',
      'octubre',
      'noviembre',
      'diciembre',
    ];
    const enMonths = <String>[
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return _en
        ? '${enMonths[date.month - 1]} ${date.day}, ${date.year}'
        : '${date.day} de ${esMonths[date.month - 1]} de ${date.year}';
  }

  // Buscar.
  String get searchHint =>
      _t('Canción, artista o lista', 'Song, artist, or playlist');
  String get searchEmptyTitle => _t('Busca música', 'Search for music');
  String get searchEmptyHint => _t(
    'Escribe una canción, un artista o una lista y pulsa buscar.',
    'Type a song, artist, or playlist and tap search.',
  );
  String get searchExternalHint => _t(
    'Escribe una canción o un artista y pulsa buscar. El audio se descarga de YouTube.',
    'Type a song or artist and tap search. Audio is downloaded from YouTube.',
  );
  String get recents => _t('Recientes', 'Recent');
  String get deleteAll => _t('Eliminar todo', 'Delete all');
  String get searchFailed => _t('No se pudo buscar', 'Search failed');
  String get noResults => _t('Sin resultados', 'No results');
  String noResultsFor(String query) => query.isEmpty
      ? _t(
          'No encontramos nada para esa búsqueda.',
          'We found nothing for that search.',
        )
      : _t(
          'No encontramos nada para "$query". Prueba con otro nombre.',
          'We found nothing for "$query". Try another name.',
        );
  String get all => _t('Todo', 'All');
  String get collections => _t('Colecciones', 'Collections');
  String get listsAlbumsArtists =>
      _t('Listas, álbumes y artistas', 'Playlists, albums, and artists');
  String get removeRecent => _t('Borrar', 'Remove');

  // Hoja de descarga.
  String trackCount(int count) => _t(
    count == 1 ? '1 pista' : '$count pistas',
    count == 1 ? '1 track' : '$count tracks',
  );
  String get format => _t('Formato', 'Format');
  String get quality => _t('Calidad', 'Quality');
  String get findingSong => _t('Buscando la canción…', 'Finding the song…');
  String get songNotFoundForDownload => _t(
    'No se encontró esa canción para descargarla.',
    'That song was not found for download.',
  );
  String get downloadStarted => _t('Descarga iniciada', 'Download started');
  String downloadStartedTracks(int count) => _t(
    'Descarga iniciada ($count pistas)',
    'Download started ($count tracks)',
  );
  String get downloadStartFailed => _t(
    'No se pudo iniciar la descarga.',
    'The download could not be started.',
  );
  String get compatibleWithEverything =>
      _t('Compatible con todo', 'Compatible with everything');
  String estimatedCompatible(String size) => _t(
    '$size estimado · compatible con todo',
    '$size estimated · compatible with everything',
  );
  String get lossless => _t('Sin pérdida', 'Lossless');
  String estimatedLossless(String size) =>
      _t('$size estimado · sin pérdida', '$size estimated · lossless');
  String get bestQuality => _t('Mejor calidad', 'Best quality');
  String get videoWithAudio => _t('Video con audio', 'Video with audio');
  String downloadDestinationNote(String? folderName) => folderName == null
      ? _t(
          'Los tamaños con ~ son estimados a partir de la duración. El audio va a Music/PocoyiTUBE Music y el video a Movies/PocoyiTUBE Music.',
          'Sizes marked ~ are estimated from duration. Audio goes to Music/PocoyiTUBE Music and video to Movies/PocoyiTUBE Music.',
        )
      : _t(
          'Los tamaños con ~ son estimados a partir de la duración. Todo se guardará en $folderName.',
          'Sizes marked ~ are estimated from duration. Everything will be saved to $folderName.',
        );

  // Configuración general.
  String get searchSettings => _t('Buscar en configuración', 'Search settings');
  String noSettingsResults(String query) =>
      _t('Sin resultados para "$query".', 'No results for "$query".');
  String get profile => _t('Perfil', 'Profile');
  String get setUpProfile => _t('Configura tu perfil', 'Set up your profile');
  String get editNameAndPhoto =>
      _t('Editar nombre y foto', 'Edit name and photo');
  String get language => _t('Idioma', 'Language');
  String get languageSubtitle =>
      _t('Del dispositivo o el que elijas', 'Device language or your choice');
  String get deviceLanguage => _t('Del dispositivo', 'Device language');
  String get spanish => _t('Español', 'Spanish');
  String get english => _t('Inglés', 'English');
  String get languageNote => _t(
    'El cambio se aplica al momento y se guarda en este dispositivo. Los títulos de canciones y secciones de YouTube Music se quedan como vienen.',
    'The change applies immediately and is saved on this device. Song titles and YouTube Music sections stay as they are.',
  );
  String get appearance => _t('Apariencia', 'Appearance');
  String get appearanceSubtitle => _t('Modo de vidrio', 'Glass mode');
  String get playback => _t('Reproducción', 'Playback');
  String get playbackSubtitle => _t(
    'Ecualizador, mejora de audio y salida',
    'Equalizer, audio enhancement, and output',
  );
  String get lyrics => _t('Letra', 'Lyrics');
  String get lyricsSubtitle =>
      _t('Letra sincronizada y proveedores', 'Synced lyrics and providers');
  String get downloadSettingsSubtitle => _t(
    'Carpeta, formato y calidad por defecto',
    'Folder, default format, and quality',
  );
  String get storageAndCache => _t('Almacenamiento y caché', 'Storage & cache');
  String get storageSubtitle =>
      _t('Descargas y caché de imágenes', 'Downloads and image cache');
  String get logs => _t('Registros', 'Logs');
  String get logsSubtitle =>
      _t('Registros de la app para depurar', 'App logs for troubleshooting');
  String get updates => _t('Actualizaciones', 'Updates');
  String get updatesSubtitle => _t(
    'Se busca solo al entrar a la app',
    'Checked only when you open the app',
  );
  String get updatesOnlyOnEntry => _t(
    'Las actualizaciones se buscan solo al entrar a la aplicación.',
    'Updates are checked only when you open the app.',
  );
  String get about => _t('Acerca de', 'About');
  String versionLabel(String version) =>
      _t('Versión $version', 'Version $version');
  String get checkForUpdates =>
      _t('Buscar actualizaciones', 'Check for updates');
  String get checkingForUpdates =>
      _t('Buscando actualizaciones…', 'Checking for updates…');
  String get checkForNewVersion => _t(
    'Revisar si hay una versión nueva.',
    'Check whether a new version is available.',
  );
  String installedVersion(String name, Object build) =>
      _t('Instalada: $name (build $build)', 'Installed: $name (build $build)');
  String get latestVersionInstalled => _t(
    'Ya tienes la versión más reciente.',
    'You already have the latest version.',
  );
  String get updateCheckFailed =>
      _t('No se pudo revisar la actualización.', 'The update check failed.');

  // Descargas en configuración.
  String get downloadFolder => _t('Carpeta de descargas', 'Download folder');
  String get chooseFolder => _t('Elegir carpeta', 'Choose folder');
  String get changeFolder => _t('Cambiar carpeta', 'Change folder');
  String get useDefaultFolder =>
      _t('Usar carpeta predeterminada', 'Use default folder');
  String get defaultFolderName => _t(
    'Predeterminada: Music/PocoyiTUBE Music y Movies/PocoyiTUBE Music',
    'Default: Music/PocoyiTUBE Music and Movies/PocoyiTUBE Music',
  );
  String get folderUnavailable => _t(
    'La carpeta elegida ya no está disponible o se revocó el permiso. Las descargas nuevas usarán la carpeta predeterminada hasta que elijas otra.',
    'The chosen folder is no longer available or permission was revoked. New downloads will use the default folder until you choose another.',
  );
  String get folderChooseFailed => _t(
    'No se pudo elegir esa carpeta.',
    'That folder could not be selected.',
  );
  String get folderSaved => _t('Carpeta guardada.', 'Folder saved.');
  String get folderClearFailed => _t(
    'No se pudo volver a la carpeta predeterminada.',
    'The default folder could not be restored.',
  );
  String get defaultFolderRestored =>
      _t('Se volvió a la carpeta predeterminada.', 'Default folder restored.');
  String get defaultFormat => _t('Formato por defecto', 'Default format');
  String get defaultQuality => _t('Calidad por defecto', 'Default quality');
  String get defaultsNote => _t(
    'La hoja de descarga abre con este formato y calidad ya elegidos. Puedes cambiarlos en cada descarga.',
    'The download sheet opens with this format and quality already selected. You can change them for each download.',
  );
  String get folderNote => _t(
    'Si eliges una carpeta, el audio y el video se guardan ahí en vez de crear las carpetas de la app. Tu biblioteca actual no se mueve.',
    'If you choose a folder, audio and video are saved there instead of creating the app folders. Your current library is not moved.',
  );

  // Configuración inicial (primer arranque / actualización a 5.4).
  String get welcome =>
      _t('Bienvenido a PocoyiTUBE Music', 'Welcome to PocoyiTUBE Music');
  String get welcomeHint => _t(
    'Configura lo básico en unos pasos. Puedes cambiar todo después en Ajustes.',
    'Set up the basics in a few steps. You can change everything later in Settings.',
  );
  String stepOf(int step, int total) =>
      _t('Paso $step de $total', 'Step $step of $total');
  String get continueLabel => _t('Continuar', 'Continue');
  String get finishSetup => _t('Terminar', 'Finish');
  String get finalWelcomeTitle => _t('¡Ya quedó!', 'You’re all set!');
  String get finalWelcomeMessage => _t(
    'Tu música, tus reglas. Sube el volumen y a darle play.',
    'Your music, your rules. Volume up—now hit play.',
  );
  String get finalWelcomeHint => _t(
    'Si luego quieres moverle a algo, todo queda en Ajustes. Sin dramas.',
    'Want to tweak anything later? It’s all in Settings. No drama.',
  );
  String get enterApp => _t('Entrar y a darle play', 'Enter and hit play');
  String get useDefaultsAndContinue =>
      _t('Continuar con los predeterminados', 'Continue with defaults');
  String get mediaPermissionTitle =>
      _t('Permiso de multimedia', 'Media permission');
  String get mediaPermissionHint => _t(
    'Sirve para ver y reproducir tu música y videos guardados en la biblioteca.',
    'This lets the app see and play your saved music and videos in the library.',
  );
  String get mediaPermissionDeniedHint => _t(
    'Sin este permiso, la app no podrá mostrar ni reproducir algunos archivos guardados. Puedes seguir y darlo después.',
    'Without it, the app may not show or play some saved files. You can continue and grant it later.',
  );
  String get grantMediaPermission =>
      _t('Dar permiso de multimedia', 'Grant media permission');
  String get notificationsPermissionTitle =>
      _t('Permiso de notificaciones', 'Notifications permission');
  String get notificationsPermissionHint => _t(
    'Sirve para avisarte de las descargas y mostrar la reproducción en curso.',
    'This lets the app notify you about downloads and show current playback.',
  );
  String get notificationsPermissionDeniedHint => _t(
    'Sin este permiso, no verás avisos de descargas ni controles de reproducción en notificaciones. Puedes seguir y darlo después.',
    'Without it, you will not see download alerts or playback controls in notifications. You can continue and grant it later.',
  );
  String get grantNotificationsPermission =>
      _t('Dar permiso de notificaciones', 'Grant notifications permission');
  String get permissionGranted => _t('Permiso listo', 'Permission ready');
  String get permissionNotGranted =>
      _t('Permiso no dado', 'Permission not granted');
  String get downloadsSetupTitle => _t('Descargas', 'Downloads');
  String get downloadsSetupHint => _t(
    'Elige dónde guardar y el formato que la hoja de descarga preseleccionará.',
    'Choose where to save and the format the download sheet will preselect.',
  );
  String get permissions => _t('Permisos', 'Permissions');
  String get permissionsSubtitle =>
      _t('Multimedia y notificaciones', 'Media and notifications');

  // Apariencia / vidrio.
  String get glassMode => _t('Modo de vidrio', 'Glass mode');
  String get glassFullSubtitle =>
      _t('Calidad máxima, recomendado.', 'Maximum quality, recommended.');
  String get glassFrostSubtitle =>
      _t('Vidrio esmerilado, sin lente.', 'Frosted glass, no lens.');
  String get glassOffSubtitle =>
      _t('Superficies sólidas, sin vidrio.', 'Solid surfaces, no glass.');
  String get glassNote => _t(
    'El modo se aplica al momento y se guarda. FULL es la calidad completa; FROST y OFF quedan como preferencia personal.',
    'The mode applies immediately and is saved. FULL is the complete quality; FROST and OFF remain personal preferences.',
  );

  // Reproducción / letra / almacenamiento / registros / acerca.
  String get audioOutput => _t('Salida de audio', 'Audio output');
  String get audioOutputSubtitle => _t(
    'Elige dónde suena la música: teléfono, Bluetooth…',
    'Choose where music plays: phone, Bluetooth…',
  );
  String get equalizer => _t('Ecualizador', 'Equalizer');
  String get equalizerSubtitle => _t(
    'Moldea el sonido dentro de PocoyiTUBE, antes de que llegue al sistema.',
    'Shapes the sound inside PocoyiTUBE, before it reaches the system.',
  );
  String get equalizerDynamic => _t('Dinámico', 'Dynamic');
  String get equalizerManual => _t('Manual', 'Manual');
  String get preset => _t('Preset', 'Preset');
  String get bands => _t('Bandas', 'Bands');
  String get resetAllBands =>
      _t('Restablecer todas las bandas', 'Reset all bands');
  String get manualBandNote => _t(
    'Al mover una banda dejas el preset y la curva pasa a ser tuya.',
    'Moving a band leaves the preset behind and the curve becomes your own.',
  );
  String get tone => _t('Tono', 'Tone');
  String get toneNote => _t(
    'Arrastra a la izquierda para un sonido más cálido y a la derecha para uno más brillante; abajo los medios se van atrás y arriba vienen al frente.',
    'Drag left for a warmer sound and right for a brighter one; down pulls the mids back, up brings them forward.',
  );
  String get broad => _t('Amplio', 'Broad');
  String get focused => _t('Enfocado', 'Focused');
  String get balance => _t('Balance', 'Balance');
  String get balanceLeft => _t('Izquierda', 'Left');
  String get balanceRight => _t('Derecha', 'Right');
  String get balanceCenter => _t('Centro', 'Center');
  String get preamp => _t('Preamplificador', 'Preamp');
  String get audioEnhancement =>
      _t('Mejora de audio por canción', 'Per-song audio enhancement');
  String get audioEnhancementSubtitle => _t(
    'Analiza los primeros instantes y ajusta nivel, graves, brillo y dinámica al momento. No convierte una canción con pérdida en lossless.',
    'Analyzes the first moments and adjusts level, bass, brightness, and dynamics right away. It does not turn a lossy song into lossless.',
  );
  String get enhancementIntensity => _t('Intensidad', 'Intensity');
  String get enhancementBadge => _t('Mejora DSP', 'DSP enhance');
  String get spatialAudio =>
      _t('Dolby Atmos / Audio espacial', 'Dolby Atmos / Spatial audio');
  String get spatialOff => _t('Apagado', 'Off');
  String get spatialApp => 'PocoyiTUBE';
  String get spatialSystem => _t('Sistema', 'System');
  String get spatialAirPods => 'AirPods';
  String get spatialAudioNoteIos => _t(
    'PocoyiTUBE: efecto espacial propio (ensanchado y cross-feed). AirPods: sin efecto propio; usa el audio espacial de tus AirPods compatibles cuando está activado en iOS. Ninguno convierte una canción normal en una mezcla Dolby Atmos.',
    'PocoyiTUBE: built-in spatial effect (widening and cross-feed). AirPods: no built-in effect; uses spatial audio from compatible AirPods when it is on in iOS. Neither turns a normal song into a Dolby Atmos mix.',
  );
  String get spatialAirPodsOn => _t(
    'Audio espacial de AirPods activo en la salida actual.',
    'AirPods spatial audio is active on the current output.',
  );
  String get spatialAirPodsMissing => _t(
    'No se detectó audio espacial de AirPods.',
    'No AirPods spatial audio detected.',
  );
  String get spatialAudioNote => _t(
    'PocoyiTUBE: efecto espacial propio (ensanchado y cross-feed) en cualquier teléfono. Sistema: sin efecto propio, suena el Dolby Atmos del celular (Samsung, Motorola u otro) si lo trae y está activado en Ajustes de sonido. Ninguno convierte una canción normal en una mezcla Dolby Atmos.',
    'PocoyiTUBE: built-in spatial effect (widening and cross-feed) on any phone. System: no built-in effect; the phone Dolby Atmos (Samsung, Motorola, or other) plays if it has it and it is on in Sound settings. Neither turns a normal song into a Dolby Atmos mix.',
  );
  String get spatialSystemDetected =>
      _t('Dolby Atmos del celular detectado.', 'Phone Dolby Atmos detected.');
  String get spatialSystemOn => _t(
    'Dolby Atmos del celular detectado y activado.',
    'Phone Dolby Atmos detected and on.',
  );
  String get spatialSystemOff => _t(
    'Dolby Atmos del celular detectado, pero parece apagado en el sistema.',
    'Phone Dolby Atmos detected, but it looks off in the system.',
  );
  String get spatialSystemMissing => _t(
    'No se detectó Dolby Atmos en este celular; usa el modo PocoyiTUBE.',
    'No Dolby Atmos detected on this phone; use PocoyiTUBE mode.',
  );
  String get openSoundSettings =>
      _t('Abrir ajustes de sonido', 'Open sound settings');
  String get castProcessingNote => _t(
    'En Cast, el receptor reproduce sin este procesamiento.',
    'On Cast, the receiver plays without this processing.',
  );
  String get warmthBrightness => _t('Calidez / brillo', 'Warmth / brightness');
  String get mids => _t('Medios', 'Mids');
  String equalizerPresetName(String id) => switch (id) {
    'flat' => _t('Plano', 'Flat'),
    'bass' => _t('Graves', 'Bass'),
    'treble' => _t('Agudos', 'Treble'),
    'vocal' => _t('Vocal', 'Vocal'),
    'pop' => 'Pop',
    'rock' => 'Rock',
    'electronic' => _t('Electrónica', 'Electronic'),
    'reggaeton' => _t('Reguetón', 'Reggaeton'),
    'regional' => _t('Regional', 'Regional'),
    'headphones' => _t('Audífonos', 'Headphones'),
    _ => _t('Personalizado', 'Custom'),
  };
  String get currentState => _t('Estado actual', 'Current state');
  String get nothingPlaying => _t('No hay nada sonando', 'Nothing is playing');
  String get stateAppearsWhenPlaying => _t(
    'El estado aparece cuando suene una canción.',
    'State appears when a song is playing.',
  );
  String get repeat => _t('Repetición', 'Repeat');
  String get repeatAll => _t('Repetir todo', 'Repeat all');
  String get repeatOne => _t('Repetir una', 'Repeat one');
  String get repeatOff => _t('Sin repetir', 'Repeat off');
  String get shuffle => _t('Aleatorio', 'Shuffle');
  String get enabled => _t('Activado', 'On');
  String get disabled => _t('Desactivado', 'Off');
  String get speed => _t('Velocidad', 'Speed');
  String get volume => _t('Volumen', 'Volume');
  String get playbackNote => _t(
    'AutoMix encendido mezcla con duración inteligente según la canción. Apagado, el fundido dura los segundos que tú pongas.',
    'AutoMix on mixes with a smart length based on the song. Off, the fade lasts the seconds you set.',
  );
  String get autoMix => _t('AutoMix', 'AutoMix');
  String get mixing => _t('Mezclando…', 'Mixing…');
  String get autoMixOn => _t('AutoMix activado', 'AutoMix on');
  String get autoMixOff => _t('AutoMix desactivado', 'AutoMix off');
  String get autoMixSubtitle => _t(
    'Mezcla tipo DJ entre canciones: iguala el ritmo y funde sin que se note el cambio',
    'DJ-style mixing between songs: matches the beat and blends the change',
  );
  String get autoMixDuration => _t('Duración de la mezcla', 'Mix length');
  String get autoMixSmart => _t('Duración inteligente', 'Smart length');
  String get autoMixSmartSubtitle => _t(
    'La mezcla dura lo que pide cada canción según su ritmo y tonalidad',
    'The mix lasts what each song needs based on its beat and key',
  );
  String get manualFade => _t('Fundido manual', 'Manual fade');
  String get manualFadeSubtitle => _t(
    'Segundos de fundido entre canciones, sin análisis. 0 = sin fundido',
    'Fade seconds between songs, no analysis. 0 = no fade',
  );
  String get autoMixHarmonic => _t('Mezcla armónica', 'Harmonic mixing');
  String get autoMixHarmonicSubtitle => _t(
    'Analiza BPM y tonalidad en tu teléfono para mezclar en el punto correcto',
    'Analyzes BPM and key on your phone to mix at the right point',
  );
  String get transitionMix => _t('Mix', 'Mix');
  String get transitionEditor => _t('Crear transición', 'Create transition');
  String get transitionCreate => _t('Crear transición', 'Create transition');
  String get transitionPresets => _t('Presets', 'Presets');
  String get transitionAuto => _t('Auto', 'Auto');
  String get transitionFade => _t('Desvanecer', 'Fade');
  String get transitionRise => _t('Ascender', 'Rise');
  String get transitionBlend => _t('Fusión', 'Blend');
  String get transitionWave => _t('Ola', 'Wave');
  String get transitionMelt => _t('Derretir', 'Melt');
  String get transitionSlam => _t('Golpe', 'Slam');
  String get transitionLoop => _t('Repetir outro', 'Loop outro');
  String get transitionLength => _t('Duración', 'Length');
  String get transitionBars => _t('compases', 'bars');
  String get transitionSeconds =>
      _t('Duración si no hay BPM', 'Length without BPM');
  String get transitionVolumeCurve => _t('Curva de volumen', 'Volume curve');
  String get transitionCurveHint => _t(
    'La línea que baja es la canción que sale; la que sube, la que entra.',
    'The falling line is the outgoing song; the rising one is incoming.',
  );
  String get transitionCurveSmooth => _t('Suave', 'Smooth');
  String get transitionCurveLinear => _t('Lineal', 'Linear');
  String get transitionCurveOverlap => _t('Solapada', 'Overlap');
  String get transitionCurveEarly => _t('Salida temprana', 'Early out');
  String get transitionCurveLate => _t('Entrada temprana', 'Early in');
  String get transitionBassSwap => _t('Intercambio de bajos', 'Bass swap');
  String get transitionBassPoint =>
      _t('Punto del intercambio de bajos', 'Bass swap point');
  String get transitionFilter => _t('Filtro / EQ', 'Filter / EQ');
  String get transitionFilterNone => _t('Ninguno', 'None');
  String get transitionFilterRise => _t('Se abre al entrar', 'Opens on entry');
  String get transitionFilterWave =>
      _t('Pasa-bajos en ambas', 'Low-pass on both');
  String get transitionFilterMelt =>
      _t('Pasa-altos, se derrite', 'High-pass melt');
  String get transitionFilterBlend => _t('Cruce por bandas', 'Band crossover');
  String get transitionBeatmatch =>
      _t('Igualar BPM (beatmatch)', 'Match BPM (beatmatch)');
  String get transitionTempo =>
      _t('Ajuste manual de tempo', 'Manual tempo adjust');
  String get transitionCue => _t('Entrada de la siguiente', 'Next song entry');
  String get transitionExit => _t('Salida de esta canción', 'This song exit');
  String get transitionLoopSeconds =>
      _t('Repetir segundos del outro', 'Repeat outro seconds');
  String get transitionLoopCount => _t('Veces que se repite', 'Repeat count');
  String get transitionPreview =>
      _t('Escuchar transición', 'Preview transition');
  String get transitionDelete => _t('Borrar transición', 'Delete transition');
  String get transitionAlternado => _t('Alternado', 'Alternating');
  String get transitionHintAlternado => _t(
    'Frase, instrumental, frase… hasta que entra completa',
    'Phrase, instrumental, phrase… until it drops in',
  );
  String get transitionAdvanced => _t('Avanzado', 'Advanced');
  String get transitionBeatmatchHint => _t(
    'Iguala el ritmo de las dos canciones',
    'Matches the tempo of both songs',
  );
  String get transitionHintAuto =>
      _t('La app elige la mezcla', 'The app picks the mix');
  String get transitionHintFade =>
      _t('Una baja y la otra sube, suave', 'One fades out, the other fades in');
  String get transitionHintRise =>
      _t('La siguiente entra subiendo', 'The next song rises in');
  String get transitionHintBlend =>
      _t('Se cruzan un buen rato', 'They overlap for a while');
  String get transitionHintWave =>
      _t('Suena ahogado al cruzar', 'Muffled while crossing');
  String get transitionHintMelt =>
      _t('Se derrite una en la otra', 'One melts into the other');
  String get transitionHintSlam =>
      _t('Corte seco, de golpe', 'Hard cut, all at once');
  String get transitionHintLoop => _t(
    'Repite el final bajando el volumen',
    'Repeats the outro while fading',
  );
  String get transitionBpmUnknown =>
      _t('BPM al reproducirla', 'BPM when played');
  String get lyricsNote => _t(
    'La letra sincronizada se busca sola para cada canción, en paralelo en estos proveedores; gana el primero que traiga tiempos por palabra. El reproductor muestra qué proveedor la dio.',
    'Synced lyrics are searched automatically for each song across these providers; the first with word timing wins. The player shows which provider supplied them.',
  );
  String get syncedLyrics => _t('Letra sincronizada', 'Synced lyrics');
  String get youtubeMusicLyrics =>
      _t('Letra de YouTube Music', 'YouTube Music lyrics');
  String get videoTranscript =>
      _t('Transcripción del video', 'Video transcript');
  String get lyricsTimingNote => _t(
    'La letra se muestra como la da el proveedor, sin acomodos de tiempo.',
    'Lyrics are shown exactly as the provider gives them, without timing adjustments.',
  );
  String get cache => _t('Caché', 'Cache');
  String get clearImageCache =>
      _t('Borrar caché de imágenes', 'Clear image cache');
  String get clearImageCacheSubtitle => _t(
    'Libera las portadas guardadas en memoria',
    'Free cover art stored in memory',
  );
  String get imageCacheCleared =>
      _t('Caché de imágenes borrada.', 'Image cache cleared.');
  String get storageNote => _t(
    'La carpeta de descargas se elige en Ajustes → Descargas.',
    'Choose the download folder in Settings → Downloads.',
  );
  String get logFiles => _t('Archivos de registro', 'Log files');
  String get shareLog => _t('Compartir registro', 'Share log');
  String get shareLogSubtitle => _t(
    'Manda action_plain.log por WhatsApp, correo…',
    'Send action_plain.log by WhatsApp, email…',
  );
  String get copyLog => _t('Copiar registro', 'Copy log');
  String get copyLogSubtitle => _t(
    'Copia el registro al portapapeles para pegarlo en el chat',
    'Copy the log to the clipboard to paste it in chat',
  );
  String couldNotShare(String reason) =>
      _t('No se pudo compartir: $reason', 'Could not share: $reason');
  String get noLogToCopy =>
      _t('Aún no hay registro para copiar', 'There is no log to copy yet');
  String get copiedPasteInChat =>
      _t('Copiado, pégalo en el chat', 'Copied — paste it in chat');
  String get logsNote => _t(
    'La app escribe estos registros en el teléfono. Si una canción se detiene, usa “Compartir registro” y envía el archivo.',
    'The app writes these logs on the phone. If a song gets stuck, use “Share log” and send the file.',
  );
  String get version => _t('Versión', 'Version');
  String get license => _t('Licencia', 'License');
  String get aboutNote => _t(
    'PocoyiTUBE Music (Flutter)\n\nEl inicio, el liquid glass y la barra inferior están adaptados de Mornye (https://github.com/mornyeapp/Mornye), Copyright 2026 zarzet, bajo GNU Lesser General Public License v3.0 only (LGPL-3.0-only).',
    'PocoyiTUBE Music (Flutter)\n\nHome, liquid glass, and the bottom bar are adapted from Mornye (https://github.com/mornyeapp/Mornye), Copyright 2026 zarzet, under the GNU Lesser General Public License v3.0 only (LGPL-3.0-only).',
  );

  // Perfil.
  String get yourName => _t('Tu nombre', 'Your name');
  String get noName => _t('Sin nombre', 'No name');
  String get noDownloadsProfile =>
      _t('Aún no hay descargas', 'No downloads yet');
  String get yourCollection => _t('Tu colección', 'Your collection');
  String get downloaded => _t('Descargadas', 'Downloaded');
  String get recentDownloads => _t('Descargas recientes', 'Recent downloads');
  String get profileNote => _t(
    'El nombre se guarda solo en este dispositivo. Conecta tu cuenta de YouTube en Conexiones para ver tu nombre y foto aquí.',
    'Your name is saved only on this device. Connect your YouTube account in Connections to see your name and photo here.',
  );

  String get profileNoteConnected => _t(
    'Nombre y foto de tu cuenta de YouTube conectada.',
    'Name and photo from your connected YouTube account.',
  );

  // Reproductor.
  String get minimize => _t('Minimizar', 'Minimize');
  String get previous => _t('Anterior', 'Previous');
  String get next => _t('Siguiente', 'Next');
  String get favorite => _t('Favorito', 'Favorite');
  String get removeFavorite =>
      _t('Quitar de favoritos', 'Remove from favorites');
  String get upNext => _t('A continuación', 'Up next');
  String get details => _t('Detalles', 'Details');
  String get shareLyrics => _t('Compartir letra', 'Share lyrics');
  String get tempo => _t('Tempo', 'Tempo');
  String get showVolume => _t('Mostrar volumen', 'Show volume');
  String get hideVolume => _t('Ocultar volumen', 'Hide volume');
  String get sleepTimer => _t('Temporizador', 'Sleep timer');
  String get timerOff => _t('Apagado', 'Off');
  String minutes(int value) => _t('$value minutos', '$value minutes');
  String timerSet(int value) =>
      _t('Temporizador activado: $value min', 'Sleep timer set: $value min');
  String get timerEndOfTrack =>
      _t('Al terminar la canción', 'At the end of the song');
  String get timerSetEndOfTrack => _t(
    'Temporizador: pausa al terminar la canción',
    'Sleep timer: pause at the end of the song',
  );
  String get timerCancelled =>
      _t('Temporizador cancelado', 'Sleep timer cancelled');
  String get timerStopped =>
      _t('Temporizador: reproducción en pausa', 'Sleep timer: playback paused');
  String get copied => _t('Copiado', 'Copied');
  String get linkCopied => _t('Enlace copiado', 'Link copied');
  String get noLyrics => _t('Sin letra', 'No lyrics');
  String get lyricsCopied => _t('Letra copiada', 'Lyrics copied');
  String get lineCopied => _t('Línea copiada', 'Line copied');
  String get copyLyrics => _t('Copiar letra', 'Copy lyrics');
  String get noLyricsToCopy => _t('Sin letra para copiar', 'No lyrics to copy');
  String get noLyricsToShare =>
      _t('Sin letra para compartir', 'No lyrics to share');
  String get noLyricsForSong =>
      _t('Sin letra para esta canción', 'No lyrics for this song');
  String get searchAgain => _t('Buscar de nuevo', 'Search again');
  String get lyricsSearchHint => _t(
    'Puedes buscarla de nuevo o seguir escuchando.',
    'You can search again or keep listening.',
  );
  String get viewMore => _t('Ver más', 'See more');
  String get viewLess => _t('Ver menos', 'See less');
  String get noTrack => _t('Sin pista', 'No track');
  String get backToPlayer => _t('Volver al reproductor', 'Back to player');
  String get keepListening => _t('Seguir escuchando', 'Keep listening');
  String searchedIn(String source) =>
      _t('Buscado en: $source', 'Searched in: $source');
  String get shuffleOn => _t('Aleatorio activado', 'Shuffle on');
  String get shuffleOff => _t('Aleatorio desactivado', 'Shuffle off');
  String get autoplayOn => _t('Autoplay activado', 'Autoplay on');
  String get autoplayHost =>
      _t('El autoplay lo maneja el host', 'Autoplay is handled by the host');
  String get autoplayLibrary =>
      _t('Autoplay desde la biblioteca', 'Autoplay from the library');
  String get startRadio => _t('Iniciar radio', 'Start radio');
  String get playNext => _t('Reproducir siguiente', 'Play next');
  String get playNextDone =>
      _t('Sonará después de la actual', 'Will play after the current song');
  String get radioInfinite => _t('Radio infinita', 'Infinite radio');
  String get exitRadio => _t('Salir de la radio', 'Exit radio');
  String radioFrom(String title) => _t('Radio de $title', '$title radio');
  String get radioLoadingMore =>
      _t('Cargando más canciones…', 'Loading more songs…');
  String get radioFailed => _t(
    'La radio no pudo cargar más canciones.',
    'Radio could not load more songs.',
  );
  String get radioStarted => _t('Radio infinita activada', 'Infinite radio on');
  String get radioOpening => _t('Abriendo el mix…', 'Opening the mix…');
  String get filterInList => _t('Filtrar en la lista', 'Filter in list');
  String get clearFilter => _t('Limpiar filtro', 'Clear filter');
  String get saveToLibrary => _t('Guardar en la biblioteca', 'Save to library');
  String get savedToLibrary =>
      _t('Guardado en la biblioteca', 'Saved to library');
  String get removedFromLibrary =>
      _t('Quitado de la biblioteca', 'Removed from library');
  String radioOpenFailed(String reason) =>
      _t('No se pudo abrir el mix. $reason', 'Could not open the mix. $reason');
  String get radio => _t('Radio', 'Radio');
  String get radioSubtitle => _t(
    'Mixes de YouTube Music según tus gustos',
    'YouTube Music mixes based on your taste',
  );
  String get radioYours => _t('Tus mixes', 'Your mixes');
  String get radioLoadFailed =>
      _t('No se pudieron cargar los mixes', 'Could not load mixes');
  String get radioEmpty => _t('Sin mixes por ahora', 'No mixes yet');
  String get radioEmptyHint => _t(
    'YouTube Music no devolvió mixes. Revisa tu conexión y reintenta.',
    'YouTube Music returned no mixes. Check your connection and retry.',
  );
  String get queueLocked => _t('Cola bloqueada', 'Queue locked');
  String get lockQueue => _t('Bloquear cola', 'Lock queue');
  String get emptyQueue => _t('La cola está vacía', 'The queue is empty');
  String get nothingAfterSong => _t(
    'Nada en cola después de esta canción',
    'Nothing queued after this song',
  );

  // Salida de audio e información.
  String get audioRoutesFailed => _t(
    'No se pudieron listar las salidas.',
    'Audio outputs could not be listed.',
  );
  String get audioRouteUnavailable => _t(
    'Esa salida ya no está disponible.',
    'That output is no longer available.',
  );
  String get phone => _t('Teléfono', 'Phone');
  String get thisDeviceAndBluetooth =>
      _t('Este dispositivo y Bluetooth', 'This device and Bluetooth');
  String get castToTv => _t('Cast a TV', 'Cast to TV');
  String get disconnect => _t('Desconectar', 'Disconnect');
  String get thisDevice => _t('Este dispositivo', 'This device');
  String get audioInfo => _t('Información de audio', 'Audio info');
  String upToNyquist(String value) =>
      _t('Hasta $value (Nyquist)', 'Up to $value (Nyquist)');
  String get playingOnPhone => _t('Sonando en el teléfono', 'Playing on phone');
  String playingOn(String device) =>
      _t('Sonando en $device', 'Playing on $device');
  String get noCastTvs => _t(
    'No hay TVs Cast cerca. Revisa que el TV y el teléfono estén en la misma Wi-Fi.',
    'No Cast TVs nearby. Make sure the TV and phone are on the same Wi-Fi.',
  );
  String get moreOutputOptions => _t('Más opciones…', 'More options…');
  String get outputNote => _t(
    'DLNA y FCast llegan después; por ahora: teléfono, Bluetooth y Cast.',
    'DLNA and FCast come later; for now: phone, Bluetooth, and Cast.',
  );
  String get sourceFile => _t('Archivo fuente', 'Source file');
  String get codec => _t('Códec', 'Codec');
  String get sampleRate => _t('Muestreo', 'Sample rate');
  String get bitrate => _t('Tasa de bits', 'Bitrate');
  String get duration => _t('Duración', 'Duration');
  String get location => _t('Ubicación', 'Location');
  String get signal => _t('Señal', 'Signal');
  String get frequencyRange => _t('Rango de frecuencia', 'Frequency range');
  String get dynamicRange =>
      _t('Rango dinámico teórico', 'Theoretical dynamic range');
  String get loudness => _t('Volumen percibido', 'Loudness');
  String get trackGain => _t('Ganancia de pista', 'Track gain');
  String get losslessQuality =>
      _t('Sin pérdida de calidad', 'Lossless quality');
  String get lossyQuality => _t('Con pérdida', 'Lossy');
  String get sharedFolder => _t('Carpeta compartida', 'Shared folder');
  String get deviceStorage =>
      _t('Almacenamiento del dispositivo', 'Device storage');

  // Álbum.
  String get noAlbum => _t('Sin álbum que mostrar.', 'No album to show.');
  String get downloadAlbum => _t('Descargar álbum', 'Download album');
  String get albumTracksUnavailable => _t(
    'Las pistas de este álbum aún no se pueden cargar: el host todavía no expone el segundo browse de YouTube Music.',
    'This album’s tracks cannot be loaded yet: the host does not expose the second YouTube Music browse yet.',
  );
  String get information => _t('Información', 'Information');
  String songCount(int count) => _t(
    count == 1 ? '1 canción' : '$count canciones',
    count == 1 ? '1 song' : '$count songs',
  );
  String get trackName => _t('Nombre de pista', 'Track name');
  String get album => _t('Álbum', 'Album');
  String get refreshSuggestions =>
      _t('Actualizar sugerencias', 'Refresh suggestions');
  String get suggested => _t('Sugerido', 'Suggested');
  String get variousArtists => _t('Varios artistas', 'Various artists');
  String downloadedAlbumCount(int count) => _t(
    count == 1 ? '1 descargado' : '$count descargados',
    count == 1 ? '1 downloaded' : '$count downloaded',
  );
  String get suggestedSongs => _t('Canciones sugeridas', 'Suggested songs');
  String get suggestedSongsHint =>
      _t('Según las canciones de arriba', 'Based on the songs above');
  String get artist => _t('Artista', 'Artist');

  // Actualizaciones.
  String get updateAvailable =>
      _t('Actualización disponible', 'Update available');
  String versionReady(String version) =>
      _t('Versión $version ya está lista.', 'Version $version is ready.');
  String get updateDownloadFailed =>
      _t('Falló la descarga.', 'Download failed.');
  String get later => _t('Ahora no', 'Not now');
  String get whatsNew => _t('Novedades', "What's new");
  String get understood => _t('Entendido', 'Got it');
  String get updateNow => _t('Actualizar', 'Update');
  String get openSettings => _t('Abrir Ajustes', 'Open Settings');
  String get unknownAppsPermission => _t(
    'Para instalar, permite “Instalar apps desconocidas” para PocoyiTUBE Music en Ajustes del sistema.',
    'To install, allow “Install unknown apps” for PocoyiTUBE Music in system Settings.',
  );
  String get forcedUpdate => _t('Actualización obligatoria', 'Required update');
  String get forcedUpdateHint => _t(
    'Tu versión ya es muy vieja. Tienes que actualizar para seguir usando PocoyiTUBE Music.',
    'Your version is too old. You need to update to keep using PocoyiTUBE Music.',
  );
  String get downloadingUpdate =>
      _t('Descargando actualización…', 'Downloading update…');
  String get installingUpdate =>
      _t('Abriendo instalador…', 'Opening installer…');
  String downloadingUpdatePercent(int percent) =>
      _t('Descargando… $percent%', 'Downloading… $percent%');
  String get updateCheckTimeout => _t(
    'Tiempo agotado al revisar la actualización (más de 30 s). Inténtalo de nuevo.',
    'Timed out checking for the update (over 30 s). Try again.',
  );
  String get updateCheckConnection => _t(
    'No se pudo conectar con GitHub para revisar la actualización. Revisa tu conexión.',
    'Could not connect to GitHub to check for the update. Check your connection.',
  );
  String updateCheckHttp(Object status) => _t(
    'GitHub respondió con un error (HTTP $status).',
    'GitHub returned an error (HTTP $status).',
  );
  String get updateCheckCancelled =>
      _t('La revisión se canceló.', 'The check was cancelled.');
  String updateCheckNetwork(String reason) => _t(
    'No se pudo revisar la actualización: $reason.',
    'The update could not be checked: $reason.',
  );
  String get networkError => _t('error de red', 'network error');
  String get updateJsonInvalid => _t(
    'La respuesta de GitHub no es un update.json válido.',
    'GitHub’s response is not a valid update.json.',
  );
  String get updateReadyCheckFailed => _t(
    'No se pudo verificar si la actualización ya está lista. Revisa tu conexión e inténtalo más tarde.',
    'Could not verify whether the update is ready. Check your connection and try again later.',
  );
  String get updateNotReady => _t(
    'La actualización aún no está lista. Inténtalo más tarde.',
    'The update is not ready yet. Try again later.',
  );
  String get installerOpenFailed => _t(
    'No se pudo abrir el instalador del sistema.',
    'The system installer could not be opened.',
  );
  String updateDownloadFailedReason(String reason) =>
      _t('Falló la descarga: $reason.', 'Download failed: $reason.');

  // Menú de tres puntos, listas propias, álbum/playlist y artista (5.5).
  String get goToAlbum => _t('Ir al álbum', 'Go to album');
  String get goToSingle => _t('Ir al single', 'Go to single');
  String get goToEp => _t('Ir al EP', 'Go to EP');
  String get addToPlaylist => _t('Añadir a la lista', 'Add to playlist');
  String get addToWishlist =>
      _t('Añadir a la lista de deseos', 'Add to wishlist');
  String get removeFromWishlist =>
      _t('Quitar de la lista de deseos', 'Remove from wishlist');
  String get copyTrackName =>
      _t('Copiar el nombre de la pista', 'Copy track name');
  String get goToArtist => _t('Ir al artista', 'Go to artist');
  String get copySongAndArtist =>
      _t('Copiar canción y artista', 'Copy song and artist');
  String get copyLink => _t('Copiar enlace', 'Copy link');
  String get trackNameCopied =>
      _t('Nombre de la pista copiado', 'Track name copied');
  String get songAndArtistCopied =>
      _t('Canción y artista copiados', 'Song and artist copied');
  String get addedToFavorites =>
      _t('Añadido a favoritos', 'Added to favorites');
  String get removedFromFavorites =>
      _t('Quitado de favoritos', 'Removed from favorites');
  String get addedToWishlist =>
      _t('Añadido a la lista de deseos', 'Added to wishlist');
  String get removedFromWishlist =>
      _t('Quitado de la lista de deseos', 'Removed from wishlist');
  String get favorites => _t('Favoritos', 'Favorites');
  String get wishlist => _t('Lista de deseos', 'Wishlist');
  String get myPlaylists => _t('Mis listas', 'My playlists');
  String get createPlaylist => _t('Crear lista', 'Create playlist');
  String get newPlaylist => _t('Nueva lista', 'New playlist');
  String get playlistName => _t('Nombre de la lista', 'Playlist name');
  String get playlistNameHint => _t('Ej. Para el camino', 'E.g. For the road');
  String get create => _t('Crear', 'Create');
  String addedToPlaylist(String name) =>
      _t('Añadida a $name', 'Added to $name');
  String alreadyInPlaylist(String name) =>
      _t('Ya está en $name', 'Already in $name');
  String get noPlaylistsYet =>
      _t('Todavía no tienes listas', 'You do not have playlists yet');
  String get noPlaylistsHint => _t(
    'Crea una lista y añade canciones desde su menú de tres puntos.',
    'Create a playlist and add songs from their three-dot menu.',
  );
  String get deletePlaylist => _t('Borrar lista', 'Delete playlist');
  String get renamePlaylist => _t('Renombrar lista', 'Rename playlist');
  String get removeFromPlaylist =>
      _t('Quitar de esta lista', 'Remove from this playlist');
  String get listen => _t('Escuchar', 'Listen');
  String get popular => _t('Populares', 'Popular');
  String get latestRelease => _t('Último lanzamiento', 'Latest release');
  String get viewAll => _t('Ver todo', 'See all');
  String get videos => _t('Videos', 'Videos');
  String get watchVideo => _t('Ver video', 'Watch video');
  String get backToSong => _t('Volver a la canción', 'Back to song');
  String get searchingOfficialVideo =>
      _t('Buscando el video oficial…', 'Finding the official video…');
  String get officialVideoNotFound => _t(
    'No se encontró el video oficial de esta canción',
    'No official video found for this song',
  );
  String get single => _t('Sencillo', 'Single');
  String get playlist => _t('Lista de reproducción', 'Playlist');
  String get monthlyListenersFallback =>
      _t('oyentes mensuales', 'monthly listeners');
  String get couldNotOpenAlbum =>
      _t('No se pudo abrir ese álbum.', 'That album could not be opened.');
  String get couldNotOpenArtist =>
      _t('No se pudo abrir ese artista.', 'That artist could not be opened.');
  String get couldNotOpenPlaylist =>
      _t('No se pudo abrir esa lista.', 'That playlist could not be opened.');
  String get noTracksHere =>
      _t('Aquí no hay canciones todavía.', 'There are no songs here yet.');
  String get loadingTracks => _t('Cargando canciones…', 'Loading songs…');
  String get loadingArtist => _t('Cargando artista…', 'Loading artist…');
  String get shareFailed => _t('No se pudo compartir.', 'Sharing failed.');
  String get aboutArtist => _t('Acerca de', 'About');
  String get deezerTimeout => _t(
    'Deezer tardó demasiado en responder. Revisa tu conexión e inténtalo de nuevo.',
    'Deezer took too long to respond. Check your connection and try again.',
  );
  String get deezerConnection => _t(
    'No se pudo conectar con Deezer. Revisa tu conexión.',
    'Could not connect to Deezer. Check your connection.',
  );
  String deezerHttp(Object status) => _t(
    'Deezer respondió con un error (HTTP $status).',
    'Deezer returned an error (HTTP $status).',
  );
  String get deezerFailed =>
      _t('No se pudo buscar en Deezer.', 'Deezer search failed.');
}

extension AppStringsContext on BuildContext {
  AppStrings get s => AppStrings.of(this);
}
