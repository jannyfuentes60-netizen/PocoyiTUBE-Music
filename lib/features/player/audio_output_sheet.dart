import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/media.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/providers/providers.dart';
import '../../widgets/mornye_sheet.dart';
import '../../widgets/pocoyi_pressable.dart';
import '../../widgets/pocoyi_icon.dart';

/// Hoja de salida de audio dentro de la app (fase 4.0).
///
/// Secciones con los nombres REALES del sistema (MediaRouter):
/// - **Este dispositivo y Bluetooth**: el teléfono + los
///   dispositivos Bluetooth emparejados/disponibles, con su nombre
///   real (p. ej. el nombre del audífono). Al picar uno, la salida
///   CAMBIA de verdad (`MediaRouter.selectRoute`).
/// - **Cast a TV**: los Chromecast descubiertos en la red (mDNS).
///   Al picar uno, la rola actual se manda al TV y play/pausa/seek
///   van al receptor; al desconectar, vuelve al teléfono desde la
///   posición del TV.
///
/// Nunca se inventa texto: la ruta actual es la que dice MediaRouter
/// (Mornye nunca muestra "Playing on Phone"; aquí tampoco).
/// DLNA/FCast NO van en esta versión: quedan para después.
///
/// "Más opciones…" abre el diálogo del sistema (el de la 3.5) como
/// respaldo.
Future<void> showAudioOutputSheet(BuildContext context, WidgetRef ref) {
  return showMornyeSheet<void>(
    context,
    glassEnabled: ref.read(glassActuallyEnabledProvider),
    child: const _AudioOutputSheet(),
  );
}

class _AudioOutputSheet extends ConsumerStatefulWidget {
  const _AudioOutputSheet();

  @override
  ConsumerState<_AudioOutputSheet> createState() => _AudioOutputSheetState();
}

class _AudioOutputSheetState extends ConsumerState<_AudioOutputSheet> {
  AudioRoutes? _routes;
  bool _loading = true;
  String? _error;
  StreamSubscription<AudioRoutes?>? _subscription;

  @override
  void initState() {
    super.initState();
    _load();
    _subscription = ref.read(hostChannelProvider).audioRouteStream.listen((
      routes,
    ) {
      if (!mounted || routes == null) return;
      setState(() {
        _routes = routes;
        _loading = false;
      });
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final routes = await ref.read(hostChannelProvider).getAudioRoutes();
    if (!mounted) return;
    setState(() {
      _routes = routes;
      _loading = false;
      if (routes == null) _error = context.s.audioRoutesFailed;
    });
  }

  Future<void> _select(AudioRoute route) async {
    final ok = await ref.read(hostChannelProvider).selectAudioRoute(route.id);
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.s.audioRouteUnavailable)));
    }
  }

  Future<void> _disconnectCast() async {
    await ref.read(hostChannelProvider).castDisconnect();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final routes = _routes;
    final current = routes?.current;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
              child: Text(
                context.s.audioOutput,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            if (current != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text(
                  context.s.playingOn(current.name),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            Divider(
              height: 1,
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CupertinoActivityIndicator(radius: 13)),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _error!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              )
            else if (routes != null) ...<Widget>[
              _SectionTitle(context.s.thisDeviceAndBluetooth),
              ...routes.deviceRoutes.map(
                (route) => _RouteRow(
                  route: route,
                  isCurrent: route.isSelected || route.name == current?.name,
                  onTap: () => _select(route),
                ),
              ),
              _SectionTitle(context.s.castToTv),
              if (routes.castRoutes.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
                  child: Text(
                    context.s.noCastTvs,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                ...routes.castRoutes.map(
                  (route) => _RouteRow(
                    route: route,
                    isCurrent: route.isSelected || route.name == current?.name,
                    onTap: () => _select(route),
                  ),
                ),
              if (current?.isCast == true) ...<Widget>[
                Divider(
                  height: 0.5,
                  indent: 52,
                  endIndent: 16,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.12),
                ),
                _RouteRow(
                  route: AudioRoute(
                    id: '__disconnect__',
                    name: context.s.disconnect,
                    kind: 'CAST',
                  ),
                  isCurrent: false,
                  icon: CupertinoIcons.xmark,
                  onTap: _disconnectCast,
                ),
              ],
              Divider(
                height: 1,
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
              ),
              _RouteRow(
                route: AudioRoute(
                  id: '__system__',
                  name: context.s.moreOutputOptions,
                  kind: 'PHONE',
                ),
                isCurrent: false,
                icon: CupertinoIcons.ellipsis,
                onTap: () async {
                  Navigator.of(context).pop();
                  await ref
                      .read(hostChannelProvider)
                      .showSystemOutputSwitcher();
                },
              ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
              child: Text(
                context.s.outputNote,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
      child: Text(
        label,
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.bold),
      ),
    );
  }
}

/// Una fila de ruta: icono 22, nombre real del sistema, checkmark si
/// es la actual. El subtítulo dice qué tipo es (teléfono / Bluetooth
/// / Cast) sin inventar el nombre.
class _RouteRow extends StatelessWidget {
  const _RouteRow({
    required this.route,
    required this.isCurrent,
    required this.onTap,
    this.icon,
  });

  final AudioRoute route;
  final bool isCurrent;
  final VoidCallback onTap;
  final IconData? icon;

  IconData get _icon {
    if (icon != null) return icon!;
    return switch (route.kind) {
      'BLUETOOTH' => Icons.bluetooth,
      'CAST' => Icons.cast,
      _ => Icons.phone_android,
    };
  }

  String _subtitle(BuildContext context) {
    return switch (route.kind) {
      'BLUETOOTH' => 'Bluetooth',
      'CAST' => 'Chromecast',
      _ => context.s.thisDevice,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: Colors.transparent,
      child: PocoyiPressable(
        visualOnly: true,
        pressedScale: 0.99,
        highlightAlpha: 0.04,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: () {
            HapticFeedback.lightImpact();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 24,
                  child: PocoyiIcon(
                    _icon,
                    color: theme.colorScheme.primary,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        route.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _subtitle(context),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (isCurrent)
                  PocoyiIcon(
                    CupertinoIcons.checkmark,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
