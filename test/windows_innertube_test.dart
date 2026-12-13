import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/core/windows/innertube_client.dart';

// Fixtures mínimos con la forma real de los renderers de youtubei
// (WEB_REMIX), recortados a los campos que el parser lee.

Map<String, dynamic> browseRun(String text, String browseId, String pageType) =>
    <String, dynamic>{
      'text': text,
      'navigationEndpoint': <String, dynamic>{
        'browseEndpoint': <String, dynamic>{
          'browseId': browseId,
          'browseEndpointContextSupportedConfigs': <String, dynamic>{
            'browseEndpointContextMusicConfig': <String, dynamic>{
              'pageType': pageType,
            },
          },
        },
      },
    };

Map<String, dynamic> textRun(String text) => <String, dynamic>{'text': text};

Map<String, dynamic> thumbnails(String url) => <String, dynamic>{
  'musicThumbnailRenderer': <String, dynamic>{
    'thumbnail': <String, dynamic>{
      'thumbnails': <dynamic>[
        <String, dynamic>{'url': url, 'width': 120, 'height': 120},
        <String, dynamic>{
          'url': url.replaceAll('w120', 'w544'),
          'width': 544,
          'height': 544,
        },
      ],
    },
  },
};

Map<String, dynamic> songListItem({
  String videoId = 'dQw4w9WgXcQ',
  String title = 'Rola explícita',
  bool explicit = true,
}) => <String, dynamic>{
  'musicResponsiveListItemRenderer': <String, dynamic>{
    'flexColumns': <dynamic>[
      <String, dynamic>{
        'musicResponsiveListItemFlexColumnRenderer': <String, dynamic>{
          'text': <String, dynamic>{
            'runs': <dynamic>[textRun(title)],
          },
        },
      },
      <String, dynamic>{
        'musicResponsiveListItemFlexColumnRenderer': <String, dynamic>{
          'text': <String, dynamic>{
            'runs': <dynamic>[
              textRun('Canción • '),
              browseRun('Artista Uno', 'UCartist1', 'MUSIC_PAGE_TYPE_ARTIST'),
              textRun(' • '),
              browseRun('Álbum Uno', 'MPREb_album1', 'MUSIC_PAGE_TYPE_ALBUM'),
              textRun(' • 3:33'),
            ],
          },
        },
      },
    ],
    'navigationEndpoint': <String, dynamic>{
      'watchEndpoint': <String, dynamic>{'videoId': videoId},
    },
    'thumbnail': thumbnails(
      'https://lh3.googleusercontent.com/abc=w120-h120-l90-rj',
    ),
    if (explicit)
      'badges': <dynamic>[
        <String, dynamic>{
          'musicInlineBadgeRenderer': <String, dynamic>{
            'icon': <String, dynamic>{'iconType': 'MUSIC_EXPLICIT_BADGE'},
          },
        },
      ],
  },
};

Map<String, dynamic> browseListItem({
  required String title,
  required String browseId,
  required String pageType,
  required List<dynamic> subtitleRuns,
}) => <String, dynamic>{
  'musicResponsiveListItemRenderer': <String, dynamic>{
    'flexColumns': <dynamic>[
      <String, dynamic>{
        'musicResponsiveListItemFlexColumnRenderer': <String, dynamic>{
          'text': <String, dynamic>{
            'runs': <dynamic>[textRun(title)],
          },
        },
      },
      <String, dynamic>{
        'musicResponsiveListItemFlexColumnRenderer': <String, dynamic>{
          'text': <String, dynamic>{'runs': subtitleRuns},
        },
      },
    ],
    'navigationEndpoint': <String, dynamic>{
      'browseEndpoint': <String, dynamic>{
        'browseId': browseId,
        'params': 'params-$browseId',
        'browseEndpointContextSupportedConfigs': <String, dynamic>{
          'browseEndpointContextMusicConfig': <String, dynamic>{
            'pageType': pageType,
          },
        },
      },
    },
    'thumbnail': thumbnails('https://lh3.googleusercontent.com/x=w120-h120'),
  },
};

void main() {
  group('parseYtmusicItem', () {
    test('canción de lista: E solo con badge, artista/álbum de runs, '
        'duración y portada a 1080', () {
      final item = InnerTubeParser.parseYtmusicItem(songListItem())!;
      expect(item.id, 'dQw4w9WgXcQ');
      expect(item.kind, 'song');
      expect(item.explicit, isTrue);
      expect(item.channel, 'Artista Uno');
      expect(item.artistBrowseId, 'UCartist1');
      expect(item.albumBrowseId, 'MPREb_album1');
      expect(item.albumTitle, 'Álbum Uno');
      expect(item.durationMs, 213000);
      expect(item.thumbnailUrl, contains('=w1080-h1080-l90-rj'));
      expect(item.browseId, isNull);
    });

    test('sin badge no hay E, aunque el título diga explícita', () {
      final item = InnerTubeParser.parseYtmusicItem(
        songListItem(explicit: false),
      )!;
      expect(item.explicit, isFalse);
    });

    test('single por pageType de álbum y primer segmento', () {
      final item = InnerTubeParser.parseYtmusicItem(
        browseListItem(
          title: 'Sencillo Uno',
          browseId: 'MPREb_single1',
          pageType: 'MUSIC_PAGE_TYPE_ALBUM',
          subtitleRuns: <dynamic>[
            textRun('Single • '),
            browseRun('Artista Uno', 'UCartist1', 'MUSIC_PAGE_TYPE_ARTIST'),
            textRun(' • 2026'),
          ],
        ),
      )!;
      expect(item.kind, 'single');
      expect(item.browseId, 'MPREb_single1');
      expect(item.browseParams, 'params-MPREb_single1');
      expect(item.year, 2026);
      expect(item.albumBrowseId, 'MPREb_single1');
    });

    test('renderer desconocido o vacío devuelve null, no truena', () {
      expect(
        InnerTubeParser.parseYtmusicItem(<String, dynamic>{
          'musicTastebuilderShelfRenderer': <String, dynamic>{},
        }),
        isNull,
      );
      expect(
        InnerTubeParser.parseYtmusicItem(<String, dynamic>{
          'musicTwoRowItemRenderer': 'no-es-mapa',
        }),
        isNull,
      );
    });
  });

  group('búsqueda por categoría', () {
    Map<String, dynamic> searchRoot(List<dynamic> items) => <String, dynamic>{
      'contents': <String, dynamic>{
        'tabbedSearchResultsRenderer': <String, dynamic>{
          'tabs': <dynamic>[
            <String, dynamic>{
              'tabRenderer': <String, dynamic>{
                'content': <String, dynamic>{
                  'sectionListRenderer': <String, dynamic>{
                    'contents': <dynamic>[
                      for (final item in items)
                        <String, dynamic>{
                          'itemSectionRenderer': <String, dynamic>{
                            'contents': <dynamic>[item],
                          },
                        },
                      <String, dynamic>{
                        'continuationItemRenderer': <String, dynamic>{
                          'continuationEndpoint': <String, dynamic>{
                            'continuationCommand': <String, dynamic>{
                              'token': 'token-pagina-2',
                            },
                          },
                        },
                      },
                    ],
                  },
                },
              },
            },
          ],
        },
      },
    };

    test('artistas: solo MUSIC_PAGE_TYPE_ARTIST, perfil fuera', () {
      final root = searchRoot(<dynamic>[
        browseListItem(
          title: 'Artista Uno',
          browseId: 'UCartist1',
          pageType: 'MUSIC_PAGE_TYPE_ARTIST',
          subtitleRuns: <dynamic>[textRun('Artista • 1 M oyentes mensuales')],
        ),
        browseListItem(
          title: 'Canal cualquiera',
          browseId: 'UCcanal9',
          pageType: 'MUSIC_PAGE_TYPE_USER_CHANNEL',
          subtitleRuns: <dynamic>[textRun('Perfil')],
        ),
      ]);
      final page = InnerTubeParser.parseSearchPage(root, forcedKind: 'artist');
      expect(page.items, hasLength(1));
      expect(page.items.single.title, 'Artista Uno');
      expect(page.items.single.kind, 'artist');
      expect(page.continuation, 'token-pagina-2');
    });

    test('canciones: un browse no entra como canción', () {
      final root = searchRoot(<dynamic>[
        songListItem(),
        browseListItem(
          title: 'Álbum Uno',
          browseId: 'MPREb_album1',
          pageType: 'MUSIC_PAGE_TYPE_ALBUM',
          subtitleRuns: <dynamic>[textRun('Álbum • Artista Uno • 2026')],
        ),
      ]);
      final page = InnerTubeParser.parseSearchPage(root, forcedKind: 'song');
      expect(page.items, hasLength(1));
      expect(page.items.single.kind, 'song');
    });
  });

  group('home sections', () {
    test('carrusel y lista, Recents como lista, source y kind', () {
      final root = <String, dynamic>{
        'contents': <String, dynamic>{
          'singleColumnBrowseResultsRenderer': <String, dynamic>{
            'tabs': <dynamic>[
              <String, dynamic>{
                'tabRenderer': <String, dynamic>{
                  'content': <String, dynamic>{
                    'sectionListRenderer': <String, dynamic>{
                      'contents': <dynamic>[
                        <String, dynamic>{
                          'musicShelfRenderer': <String, dynamic>{
                            'title': <String, dynamic>{
                              'runs': <dynamic>[textRun('Recents')],
                            },
                            'contents': <dynamic>[songListItem()],
                          },
                        },
                        <String, dynamic>{
                          'musicCarouselShelfRenderer': <String, dynamic>{
                            'header': <String, dynamic>{
                              'musicCarouselShelfBasicHeaderRenderer':
                                  <String, dynamic>{
                                    'title': <String, dynamic>{
                                      'runs': <dynamic>[
                                        textRun('Mixes para ti'),
                                      ],
                                    },
                                  },
                            },
                            'contents': <dynamic>[
                              <String, dynamic>{
                                'musicTwoRowItemRenderer': <String, dynamic>{
                                  'title': <String, dynamic>{
                                    'runs': <dynamic>[textRun('Mix diario')],
                                  },
                                  'subtitle': <String, dynamic>{
                                    'runs': <dynamic>[
                                      textRun('Lista de reproducción'),
                                    ],
                                  },
                                  'navigationEndpoint': <String, dynamic>{
                                    'browseEndpoint': <String, dynamic>{
                                      'browseId': 'VLPLmix1',
                                    },
                                  },
                                  'thumbnailRenderer': thumbnails(
                                    'https://lh3.googleusercontent.com/m=w120-h120',
                                  ),
                                },
                              },
                            ],
                          },
                        },
                        <String, dynamic>{
                          'musicTastebuilderShelfRenderer': <String, dynamic>{},
                        },
                      ],
                    },
                  },
                },
              },
            ],
          },
        },
      };
      final sections = InnerTubeParser.parseHomeSections(
        root,
        source: 'FEmusic_home',
      );
      expect(sections, hasLength(2));
      expect(sections[0].title, 'Recents');
      expect(sections[0].isList, isTrue);
      expect(sections[0].kind, 'ytmList');
      expect(sections[0].source, 'FEmusic_home');
      expect(sections[1].title, 'Mixes para ti');
      expect(sections[1].isList, isFalse);
      expect(sections[1].items.single.kind, 'playlist');
      expect(sections[1].items.single.browseId, 'VLPLmix1');
    });
  });

  group('colección', () {
    test('encabezado de álbum, pistas con duplicados y continuación; '
        'la E del encabezado no se copia a las pistas', () {
      final root = <String, dynamic>{
        'header': <String, dynamic>{
          'musicResponsiveHeaderRenderer': <String, dynamic>{
            'title': <String, dynamic>{
              'runs': <dynamic>[textRun('Álbum Uno')],
            },
            'subtitle': <String, dynamic>{
              'runs': <dynamic>[textRun('Álbum • 2026')],
            },
            'straplineTextOne': <String, dynamic>{
              'runs': <dynamic>[
                browseRun('Artista Uno', 'UCartist1', 'MUSIC_PAGE_TYPE_ARTIST'),
              ],
            },
            'subtitleBadge': <dynamic>[
              <String, dynamic>{
                'musicInlineBadgeRenderer': <String, dynamic>{
                  'icon': <String, dynamic>{'iconType': 'MUSIC_EXPLICIT_BADGE'},
                },
              },
            ],
            'thumbnail': thumbnails(
              'https://lh3.googleusercontent.com/a=w120-h120',
            ),
          },
        },
        'contents': <String, dynamic>{
          'twoColumnBrowseResultsRenderer': <String, dynamic>{
            'secondaryContents': <String, dynamic>{
              'sectionListRenderer': <String, dynamic>{
                'contents': <dynamic>[
                  <String, dynamic>{
                    'musicPlaylistShelfRenderer': <String, dynamic>{
                      'contents': <dynamic>[
                        songListItem(explicit: false),
                        songListItem(explicit: false),
                        <String, dynamic>{
                          'continuationItemRenderer': <String, dynamic>{
                            'continuationEndpoint': <String, dynamic>{
                              'continuationCommand': <String, dynamic>{
                                'token': 'token-tracks-2',
                              },
                            },
                          },
                        },
                      ],
                    },
                  },
                ],
              },
            },
          },
        },
      };
      const seed = MediaItem(
        id: 'MPREb_album1',
        title: 'seed',
        channel: '',
        browseId: 'MPREb_album1',
        kind: 'album',
      );
      final page = InnerTubeParser.parseCollectionPage(
        root,
        seed,
        'MPREb_album1',
      );
      expect(page.item.title, 'Álbum Uno');
      expect(page.item.channel, 'Artista Uno');
      expect(page.item.artistBrowseId, 'UCartist1');
      expect(page.item.year, 2026);
      expect(page.item.explicit, isTrue);
      expect(page.item.subtitle, 'Álbum • Artista Uno • 2026');
      expect(page.tracks, hasLength(2));
      expect(page.continuation, 'token-tracks-2');
      final filled = InnerTubeParser.fillCollectionTracks(
        page.tracks,
        page.item,
      );
      expect(filled.first.explicit, isFalse);
      expect(filled.first.albumBrowseId, 'MPREb_album1');
      expect(filled.first.albumTitle, 'Álbum Uno');
    });
  });

  group('artista', () {
    test('oyentes, topSongs separadas, secciones y último lanzamiento', () {
      Map<String, dynamic> shelf(
        String title,
        List<dynamic> items, {
        bool list = false,
      }) => <String, dynamic>{
        if (list)
          'musicShelfRenderer': <String, dynamic>{
            'title': <String, dynamic>{
              'runs': <dynamic>[textRun(title)],
            },
            'contents': items,
          }
        else
          'musicCarouselShelfRenderer': <String, dynamic>{
            'header': <String, dynamic>{
              'musicCarouselShelfBasicHeaderRenderer': <String, dynamic>{
                'title': <String, dynamic>{
                  'runs': <dynamic>[textRun(title)],
                },
              },
            },
            'contents': items,
          },
      };
      final root = <String, dynamic>{
        'header': <String, dynamic>{
          'musicImmersiveHeaderRenderer': <String, dynamic>{
            'title': <String, dynamic>{
              'runs': <dynamic>[textRun('Artista Uno')],
            },
            'monthlyListenerCount': <String, dynamic>{
              'runs': <dynamic>[textRun('1,2 M oyentes mensuales')],
            },
            'description': <String, dynamic>{
              'runs': <dynamic>[textRun('Bio del artista')],
            },
          },
        },
        'contents': <String, dynamic>{
          'singleColumnBrowseResultsRenderer': <String, dynamic>{
            'tabs': <dynamic>[
              <String, dynamic>{
                'tabRenderer': <String, dynamic>{
                  'content': <String, dynamic>{
                    'sectionListRenderer': <String, dynamic>{
                      'contents': <dynamic>[
                        shelf('Canciones más escuchadas', <dynamic>[
                          songListItem(),
                        ], list: true),
                        shelf('Álbumes', <dynamic>[
                          browseListItem(
                            title: 'Álbum Uno',
                            browseId: 'MPREb_album1',
                            pageType: 'MUSIC_PAGE_TYPE_ALBUM',
                            subtitleRuns: <dynamic>[textRun('Álbum • 2026')],
                          ),
                        ]),
                      ],
                    },
                  },
                },
              },
            ],
          },
        },
      };
      final page = InnerTubeParser.parseArtistPage(root, 'UCartist1');
      expect(page.item.title, 'Artista Uno');
      expect(page.item.kind, 'artist');
      expect(page.item.pageType, 'MUSIC_PAGE_TYPE_ARTIST');
      expect(page.monthlyListeners, '1,2 M oyentes mensuales');
      expect(page.description, 'Bio del artista');
      expect(page.topSongs, hasLength(1));
      expect(page.sections, hasLength(1));
      expect(page.sections.single.title, 'Álbumes');
      expect(page.latestRelease?.browseId, 'MPREb_album1');
    });
  });

  group('autoplay', () {
    Map<String, dynamic> nextRoot(List<dynamic> panel) => <String, dynamic>{
      'contents': <String, dynamic>{
        'singleColumnMusicWatchNextResultsRenderer': <String, dynamic>{
          'tabbedRenderer': <String, dynamic>{
            'watchNextTabbedResultsRenderer': <String, dynamic>{
              'tabs': <dynamic>[
                <String, dynamic>{
                  'tabRenderer': <String, dynamic>{
                    'title': 'A continuación',
                    'content': <String, dynamic>{
                      'musicQueueRenderer': <String, dynamic>{
                        'content': <String, dynamic>{
                          'playlistPanelRenderer': <String, dynamic>{
                            'contents': panel,
                          },
                        },
                      },
                    },
                  },
                },
              ],
            },
          },
        },
      },
    };

    Map<String, dynamic> panelVideo(String id, String title) =>
        <String, dynamic>{
          'playlistPanelVideoRenderer': <String, dynamic>{
            'videoId': id,
            'title': <String, dynamic>{
              'runs': <dynamic>[textRun(title)],
            },
            'longBylineText': <String, dynamic>{
              'runs': <dynamic>[
                textRun('Artista Uno'),
                textRun(' • 1 M de visualizaciones'),
              ],
            },
            'lengthText': <String, dynamic>{
              'runs': <dynamic>[textRun('3:33')],
            },
            'thumbnail': <String, dynamic>{
              'thumbnails': <dynamic>[
                <String, dynamic>{
                  'url': 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
                  'width': 480,
                },
              ],
            },
          },
        };

    test('panel: fuera la actual y duplicados, orden del servidor', () {
      final root = nextRoot(<dynamic>[
        panelVideo('actual12345', 'La que suena'),
        panelVideo('siguiente01', 'Siguiente'),
        panelVideo('siguiente01', 'Siguiente repetida'),
        panelVideo('otra1234567', 'Otra'),
      ]);
      final panel = InnerTubeParser.upNextPanel(root)!;
      final items = InnerTubeParser.parsePlaylistPanelItems(
        panel,
        videoId: 'actual12345',
        limit: 15,
      );
      expect(items.map((item) => item.id), <String>[
        'siguiente01',
        'otra1234567',
      ]);
      expect(items.first.channel, 'Artista Uno');
      expect(items.first.durationMs, 213000);
    });

    test('preview del automix trae playlistId y params', () {
      final root = nextRoot(<dynamic>[
        panelVideo('actual12345', 'La que suena'),
        <String, dynamic>{
          'automixPreviewVideoRenderer': <String, dynamic>{
            'content': <String, dynamic>{
              'automixPlaylistVideoRenderer': <String, dynamic>{
                'navigationEndpoint': <String, dynamic>{
                  'watchPlaylistEndpoint': <String, dynamic>{
                    'playlistId': 'RDAMVMactual12345',
                    'params': 'params-automix',
                  },
                },
              },
            },
          },
        },
      ]);
      final automix = InnerTubeParser.findAutomixEndpoint(
        InnerTubeParser.upNextPanel(root)!,
      )!;
      expect(automix.playlistId, 'RDAMVMactual12345');
      expect(automix.params, 'params-automix');
    });
  });

  group('player / resolve', () {
    Map<String, dynamic> playerRoot(List<dynamic> formats) => <String, dynamic>{
      'playabilityStatus': <String, dynamic>{'status': 'OK'},
      'streamingData': <String, dynamic>{'adaptiveFormats': formats},
    };

    Map<String, dynamic> audioFormat(
      int itag,
      int bitrate, {
      bool url = true,
    }) => <String, dynamic>{
      'itag': itag,
      'mimeType': 'audio/webm; codecs="opus"',
      'bitrate': bitrate,
      if (url) 'url': 'https://rr.googlevideo.com/videoplayback?itag=$itag',
      if (!url) 'signatureCipher': 's=abc&sp=sig&url=https://x',
    };

    test('tier 0 prefiere 251; sin URL (cipher) no cuenta', () {
      final outcome = InnerTubeParser.parsePlayerResponse(
        playerRoot(<dynamic>[
          audioFormat(140, 128000),
          audioFormat(251, 160000, url: false),
          audioFormat(250, 70000),
        ]),
        isVideo: false,
      );
      expect(outcome, isA<PlayerUrl>());
      expect((outcome as PlayerUrl).url, contains('itag=250'));
    });

    test('tiers de red lenta: 1 prefiere 140, 2 prefiere 139', () {
      final root = playerRoot(<dynamic>[
        audioFormat(251, 160000),
        audioFormat(140, 128000),
        audioFormat(139, 48000),
      ]);
      final tier1 = InnerTubeParser.parsePlayerResponse(
        root,
        isVideo: false,
        bitrateTier: 1,
      ) as PlayerUrl;
      final tier2 = InnerTubeParser.parsePlayerResponse(
        root,
        isVideo: false,
        bitrateTier: 2,
      ) as PlayerUrl;
      expect(tier1.url, contains('itag=140'));
      expect(tier2.url, contains('itag=139'));
    });

    test('LOGIN_REQUIRED no es permanente; edad sí', () {
      final login = InnerTubeParser.parsePlayerResponse(<String, dynamic>{
        'playabilityStatus': <String, dynamic>{
          'status': 'LOGIN_REQUIRED',
          'reason': 'Sign in to confirm you are not a bot',
        },
      }, isVideo: false);
      expect(login, isA<PlayerNoUrl>());
      final age = InnerTubeParser.parsePlayerResponse(<String, dynamic>{
        'playabilityStatus': <String, dynamic>{
          'status': 'LOGIN_REQUIRED',
          'reason': 'This video is age-restricted',
        },
      }, isVideo: false);
      expect(age, isA<PlayerNotPlayable>());
    });

    test('video progresivo con mp4a y respaldo manifest', () {
      final progressive = InnerTubeParser.parsePlayerResponse(
        playerRoot(<dynamic>[
          <String, dynamic>{
            'itag': 18,
            'mimeType': 'video/mp4; codecs="avc1.42001E, mp4a.40.2"',
            'width': 640,
            'url': 'https://rr.googlevideo.com/videoplayback?itag=18',
          },
          <String, dynamic>{
            'itag': 137,
            'mimeType': 'video/mp4; codecs="avc1.640028"',
            'width': 1920,
            'url': 'https://rr.googlevideo.com/videoplayback?itag=137',
          },
        ]),
        isVideo: true,
      ) as PlayerUrl;
      expect(progressive.url, contains('itag=18'));

      final manifest = InnerTubeParser.parsePlayerResponse(<String, dynamic>{
        'playabilityStatus': <String, dynamic>{'status': 'OK'},
        'streamingData': <String, dynamic>{
          'adaptiveFormats': <dynamic>[],
          'hlsManifestUrl': 'https://manifest.googlevideo.com/hls.m3u8',
        },
      }, isVideo: true) as PlayerUrl;
      expect(manifest.url, contains('hls.m3u8'));
    });

    test('headers según el cliente creador de la URL', () {
      final vr = streamClientHeaders(
        'https://rr.googlevideo.com/videoplayback?c=ANDROID_VR&itag=251',
      );
      expect(vr['X-YouTube-Client-Name'], '28');
      expect(vr['User-Agent'], contains('youtube.vr.oculus'));
      final vision = streamClientHeaders(
        'https://rr.googlevideo.com/videoplayback?c=VISIONOS',
      );
      expect(vision['Origin'], 'https://www.youtube.com');
      final unknown = streamClientHeaders('https://example.com/audio');
      expect(unknown['User-Agent'], visionOsUserAgent);
    });
  });

  group('artista exacto', () {
    test('acentos, caja y nombre pegado VEVO', () {
      expect(
        InnerTubeParser.isExactArtistMatch(
          'Los Tucanes de Tijuana',
          'los tucanes de tijuana',
        ),
        isTrue,
      );
      expect(
        InnerTubeParser.isExactArtistMatch('José José', 'jose jose'),
        isTrue,
      );
      expect(
        InnerTubeParser.isExactArtistMatch('TaylorSwift', 'Taylor Swift'),
        isTrue,
      );
      expect(
        InnerTubeParser.isExactArtistMatch('Artista Uno', 'Artista Dos'),
        isFalse,
      );
      expect(InnerTubeParser.isExactArtistMatch('Artista Uno', ''), isFalse);
    });
  });

  group('cliente con Dio falso (sin red)', () {
    InnerTubeClient clientWith(
      Map<String, dynamic> Function(RequestOptions options) handler,
    ) {
      final dio = Dio(BaseOptions(validateStatus: (_) => true));
      dio.httpClientAdapter = _FakeAdapter(handler);
      return InnerTubeClient(dio: dio);
    }

    test(
      'búsqueda categorizada pide las 5 categorías con sus params',
      () async {
        final seenParams = <String>{};
        final client = clientWith((options) {
          final data = options.data as Map<String, dynamic>;
          final params = data['params'] as String;
          seenParams.add(params);
          final items = switch (params) {
            ytmusicSongsSearchParams => <dynamic>[songListItem()],
            ytmusicArtistSearchParams => <dynamic>[
              browseListItem(
                title: 'Artista Uno',
                browseId: 'UCartist1',
                pageType: 'MUSIC_PAGE_TYPE_ARTIST',
                subtitleRuns: <dynamic>[textRun('Artista')],
              ),
              browseListItem(
                title: 'Canal cualquiera',
                browseId: 'UCcanal9',
                pageType: 'MUSIC_PAGE_TYPE_USER_CHANNEL',
                subtitleRuns: <dynamic>[textRun('Perfil')],
              ),
            ],
            _ => <dynamic>[],
          };
          return <String, dynamic>{
            'contents': <String, dynamic>{
              'sectionListRenderer': <String, dynamic>{
                'contents': <dynamic>[
                  for (final item in items)
                    <String, dynamic>{
                      'itemSectionRenderer': <String, dynamic>{
                        'contents': <dynamic>[item],
                      },
                    },
                ],
              },
            },
          };
        });
        final results = await client.searchYtmusicCategorized('rola');
        expect(seenParams, <String>{
          ytmusicSongsSearchParams,
          ytmusicVideosSearchParams,
          ytmusicAlbumsSearchParams,
          ytmusicPlaylistsSearchParams,
          ytmusicArtistSearchParams,
        });
        expect(results.songs, hasLength(1));
        expect(results.artists, hasLength(1));
        expect(results.artists.single.browseId, 'UCartist1');
      },
    );

    test('resolve: VISIONOS sin URL cae a ANDROID_VR', () async {
      final seenClients = <String>{};
      final client = clientWith((options) {
        final data = options.data as Map<String, dynamic>;
        final clientName =
            ((data['context'] as Map)['client'] as Map)['clientName'] as String;
        seenClients.add(clientName);
        if (clientName == 'VISIONOS') {
          return <String, dynamic>{
            'playabilityStatus': <String, dynamic>{
              'status': 'LOGIN_REQUIRED',
              'reason': 'Sign in to confirm you are not a bot',
            },
          };
        }
        return <String, dynamic>{
          'playabilityStatus': <String, dynamic>{'status': 'OK'},
          'streamingData': <String, dynamic>{
            'adaptiveFormats': <dynamic>[
              <String, dynamic>{
                'itag': 251,
                'mimeType': 'audio/webm; codecs="opus"',
                'bitrate': 160000,
                'url': 'https://rr.googlevideo.com/videoplayback?c=ANDROID_VR&itag=251',
              },
            ],
          },
        };
      });
      const media = MediaItem(
        id: 'dQw4w9WgXcQ',
        title: 'Rola',
        channel: 'Artista Uno',
      );
      final url = await client.resolveStreamUrl(media, probe: false);
      expect(url, contains('c=ANDROID_VR'));
      expect(seenClients, containsAll(<String>['VISIONOS', 'ANDROID_VR']));
      // Segunda vez sale de la caché de 10 min, sin pedir de nuevo.
      seenClients.clear();
      expect(await client.resolveStreamUrl(media, probe: false), url);
      expect(seenClients, isEmpty);
    });

    test('resolve de un archivo local lanza, no pide nada', () async {
      final client = clientWith((_) => throw StateError('no debe pedir red'));
      const media = MediaItem(
        id: 'local:42',
        title: 'Local',
        channel: '',
        webpageUrl: '/storage/emulated/0/Music/rola.mp3',
        isLocal: true,
      );
      expect(
        () => client.resolveStreamUrl(media),
        throwsA(isA<InnerTubeException>()),
      );
    });
  });
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final Map<String, dynamic> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = jsonEncode(handler(options));
    return ResponseBody.fromString(
      body,
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
