import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/providers/providers.dart';

/// Icono de la app: glifos iOS en vidrio, Material Symbols en
/// Material 3 Expressive. Sustituye a [Icon] en toda la app para
/// que el cambio de diseño sea real y no un recoloreado.
class PocoyiIcon extends ConsumerWidget {
  const PocoyiIcon(
    this.icon, {
    super.key,
    this.size,
    this.fill,
    this.weight,
    this.grade,
    this.opticalSize,
    this.color,
    this.shadows,
    this.semanticLabel,
    this.textDirection,
    this.applyTextScaling,
    this.blendMode,
  });

  final IconData? icon;
  final double? size;
  final double? fill;
  final double? weight;
  final double? grade;
  final double? opticalSize;
  final Color? color;
  final List<Shadow>? shadows;
  final String? semanticLabel;
  final TextDirection? textDirection;
  final bool? applyTextScaling;
  final BlendMode? blendMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final material =
        ref.watch(designStyleProvider) == DesignStyle.materialExpressive;
    return Icon(
      material ? materialIconFor(icon) : icon,
      size: size,
      fill: fill,
      weight: weight,
      grade: grade,
      opticalSize: opticalSize,
      color: color,
      shadows: shadows,
      semanticLabel: semanticLabel,
      textDirection: textDirection,
      applyTextScaling: applyTextScaling,
      blendMode: blendMode,
    );
  }
}

/// Mapa Cupertino -> Material. Lo no mapeado se queda igual.
IconData? materialIconFor(IconData? icon) {
  if (icon == null) return null;
  return _map[icon] ?? icon;
}

final Map<IconData, IconData> _map = <IconData, IconData>{
  CupertinoIcons.add: Icons.add,
  CupertinoIcons.add_circled: Icons.add_circle_outline,
  CupertinoIcons.add_circled_solid: Icons.add_circle,
  CupertinoIcons.antenna_radiowaves_left_right: Icons.radio,
  CupertinoIcons.archivebox: Icons.archive_outlined,
  CupertinoIcons.arrow_2_circlepath: Icons.sync,
  CupertinoIcons.arrow_clockwise: Icons.refresh,
  CupertinoIcons.arrow_counterclockwise: Icons.replay,
  CupertinoIcons.arrow_down_circle: Icons.download_outlined,
  CupertinoIcons.arrow_down_circle_fill: Icons.download,
  CupertinoIcons.arrow_right: Icons.arrow_forward,
  CupertinoIcons.arrow_up_left: Icons.north_west,
  CupertinoIcons.back: Icons.arrow_back,
  CupertinoIcons.backward_fill: Icons.skip_previous,
  CupertinoIcons.bell: Icons.notifications_outlined,
  CupertinoIcons.chart_bar: Icons.bar_chart,
  CupertinoIcons.check_mark: Icons.check,
  CupertinoIcons.checkmark_circle_fill: Icons.check_circle,
  CupertinoIcons.chevron_back: Icons.chevron_left,
  CupertinoIcons.chevron_down: Icons.keyboard_arrow_down,
  CupertinoIcons.chevron_forward: Icons.chevron_right,
  CupertinoIcons.chevron_left: Icons.chevron_left,
  CupertinoIcons.chevron_right: Icons.chevron_right,
  CupertinoIcons.clear_circled_solid: Icons.cancel,
  CupertinoIcons.doc_on_clipboard: Icons.content_paste,
  CupertinoIcons.doc_on_doc: Icons.content_copy,
  CupertinoIcons.doc_text: Icons.description_outlined,
  CupertinoIcons.ellipsis: Icons.more_vert,
  CupertinoIcons.exclamationmark_circle: Icons.error_outline,
  CupertinoIcons.exclamationmark_triangle: Icons.warning_amber,
  CupertinoIcons.folder: Icons.folder_outlined,
  CupertinoIcons.folder_open: Icons.folder_open,
  CupertinoIcons.forward: Icons.fast_forward,
  CupertinoIcons.forward_fill: Icons.skip_next,
  CupertinoIcons.gauge: Icons.speed,
  CupertinoIcons.gear: Icons.settings_outlined,
  CupertinoIcons.globe: Icons.language,
  CupertinoIcons.heart: Icons.favorite_border,
  CupertinoIcons.heart_fill: Icons.favorite,
  CupertinoIcons.hourglass: Icons.hourglass_empty,
  CupertinoIcons.house: Icons.home_outlined,
  CupertinoIcons.house_fill: Icons.home,
  CupertinoIcons.infinite: Icons.all_inclusive,
  CupertinoIcons.info: Icons.info_outline,
  CupertinoIcons.line_horizontal_3_decrease: Icons.filter_list,
  CupertinoIcons.link: Icons.link,
  CupertinoIcons.list_bullet: Icons.format_list_bulleted,
  CupertinoIcons.lock_fill: Icons.lock,
  CupertinoIcons.lock_open: Icons.lock_open,
  CupertinoIcons.lock_shield: Icons.shield_outlined,
  CupertinoIcons.mic: Icons.mic_none,
  CupertinoIcons.minus_circle: Icons.remove_circle_outline,
  CupertinoIcons.moon_zzz: Icons.bedtime_outlined,
  CupertinoIcons.music_note: Icons.music_note,
  CupertinoIcons.music_note_2: Icons.library_music_outlined,
  CupertinoIcons.music_note_list: Icons.queue_music,
  CupertinoIcons.paintbrush: Icons.palette_outlined,
  CupertinoIcons.pause_circle_fill: Icons.pause_circle_filled,
  CupertinoIcons.pause_fill: Icons.pause,
  CupertinoIcons.pencil: Icons.edit_outlined,
  CupertinoIcons.person: Icons.person_outline,
  CupertinoIcons.person_crop_circle_badge_exclam: Icons.person_off_outlined,
  CupertinoIcons.person_crop_circle_badge_plus: Icons.person_add_outlined,
  CupertinoIcons.person_crop_circle_fill: Icons.account_circle,
  CupertinoIcons.play_circle: Icons.play_circle_outline,
  CupertinoIcons.play_circle_fill: Icons.play_circle_filled,
  CupertinoIcons.play_fill: Icons.play_arrow,
  CupertinoIcons.quote_bubble: Icons.format_quote,
  CupertinoIcons.repeat: Icons.repeat,
  CupertinoIcons.repeat_1: Icons.repeat_one,
  CupertinoIcons.search: Icons.search,
  CupertinoIcons.share: Icons.share_outlined,
  CupertinoIcons.share_solid: Icons.share,
  CupertinoIcons.shuffle: Icons.shuffle,
  CupertinoIcons.slider_horizontal_3: Icons.tune,
  CupertinoIcons.sparkles: Icons.auto_awesome,
  CupertinoIcons.speaker_2: Icons.volume_down_outlined,
  CupertinoIcons.speaker_2_fill: Icons.volume_down,
  CupertinoIcons.speaker_3_fill: Icons.volume_up,
  CupertinoIcons.speaker_fill: Icons.volume_up,
  CupertinoIcons.speaker_slash: Icons.volume_off_outlined,
  CupertinoIcons.speaker_slash_fill: Icons.volume_off,
  CupertinoIcons.square_stack: Icons.library_music_outlined,
  CupertinoIcons.star: Icons.star_border,
  CupertinoIcons.star_fill: Icons.star,
  CupertinoIcons.stop_fill: Icons.stop,
  CupertinoIcons.text_insert: Icons.text_fields,
  CupertinoIcons.text_quote: Icons.lyrics_outlined,
  CupertinoIcons.timer: Icons.timer_outlined,
  CupertinoIcons.trash: Icons.delete_outline,
  CupertinoIcons.waveform: Icons.graphic_eq,
  CupertinoIcons.waveform_path: Icons.equalizer,
  CupertinoIcons.xmark: Icons.close,
  CupertinoIcons.xmark_circle: Icons.cancel_outlined,
};
