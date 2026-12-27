import 'package:flutter/widgets.dart';

/// EcoBot's icons: the ones it uses from Lucide, as one small font.
///
/// - Change together: `assets/fonts/EcoIcons.ttf` holds only these glyphs, cut
///   from `lucide.ttf` 4.0.5 of `lucide_icons_flutter` with
///   `fontTools.subset --unicodes=<these code points>`. A new icon needs both.
/// - Why not the package: it ships seven weights, about 6 MB.
abstract final class EcoIcons {
  /// Lucide `message-square`.
  static const ask = IconData(0xe117, fontFamily: 'EcoIcons');

  /// Lucide `book-open`.
  static const guides = IconData(0xe05f, fontFamily: 'EcoIcons');

  /// Lucide `map-pin`.
  static const place = IconData(0xe111, fontFamily: 'EcoIcons');

  /// Lucide `history`.
  static const history = IconData(0xe1f5, fontFamily: 'EcoIcons');

  /// Lucide `settings-2`.
  static const settings = IconData(0xe245, fontFamily: 'EcoIcons');

  /// Lucide `activity`.
  static const engine = IconData(0xe038, fontFamily: 'EcoIcons');

  /// Lucide `arrow-up`.
  static const send = IconData(0xe04a, fontFamily: 'EcoIcons');

  /// Lucide `camera`.
  static const camera = IconData(0xe064, fontFamily: 'EcoIcons');

  /// Lucide `leaf`.
  static const wet = IconData(0xe2de, fontFamily: 'EcoIcons');

  /// Lucide `recycle`.
  static const dry = IconData(0xe2e9, fontFamily: 'EcoIcons');

  /// Lucide `triangle-alert`.
  static const danger = IconData(0xe193, fontFamily: 'EcoIcons');

  /// Lucide `plug`.
  static const eWaste = IconData(0xe37f, fontFamily: 'EcoIcons');

  /// Lucide `bandage`.
  static const sanitary = IconData(0xe61d, fontFamily: 'EcoIcons');

  /// Lucide `brick-wall`.
  static const building = IconData(0xe581, fontFamily: 'EcoIcons');

  /// Lucide `trash-2`.
  static const reject = IconData(0xe18e, fontFamily: 'EcoIcons');

  /// Lucide `circle-help`.
  static const unknown = IconData(0xe082, fontFamily: 'EcoIcons');

  /// Lucide `search`.
  static const search = IconData(0xe151, fontFamily: 'EcoIcons');

  /// Lucide `navigation`.
  static const directions = IconData(0xe123, fontFamily: 'EcoIcons');

  /// Lucide `refresh-cw`.
  static const refresh = IconData(0xe145, fontFamily: 'EcoIcons');

  /// Lucide `download`.
  static const download = IconData(0xe0b2, fontFamily: 'EcoIcons');

  /// Lucide `file-text`.
  static const document = IconData(0xe0cc, fontFamily: 'EcoIcons');

  /// Lucide `external-link`.
  static const openLink = IconData(0xe0b9, fontFamily: 'EcoIcons');

  /// Lucide `pencil`.
  static const edit = IconData(0xe1f9, fontFamily: 'EcoIcons');

  /// Lucide `map`.
  static const map = IconData(0xe110, fontFamily: 'EcoIcons');

  /// Lucide `list`.
  static const list = IconData(0xe106, fontFamily: 'EcoIcons');

  /// Lucide `locate-fixed`.
  static const locate = IconData(0xe1db, fontFamily: 'EcoIcons');

  /// Lucide `x`.
  static const close = IconData(0xe1b2, fontFamily: 'EcoIcons');

  /// Lucide `check`.
  static const check = IconData(0xe06c, fontFamily: 'EcoIcons');

  /// Lucide `chevron-right`.
  static const next = IconData(0xe06f, fontFamily: 'EcoIcons');

  /// Lucide `chevron-down`.
  static const expand = IconData(0xe06d, fontFamily: 'EcoIcons');

  /// Lucide `eye`.
  static const show = IconData(0xe0ba, fontFamily: 'EcoIcons');

  /// Lucide `eye-off`.
  static const hide = IconData(0xe0bb, fontFamily: 'EcoIcons');

  /// Lucide `play`.
  static const play = IconData(0xe13c, fontFamily: 'EcoIcons');

  /// Lucide `copy`.
  static const copy = IconData(0xe09e, fontFamily: 'EcoIcons');

  /// Lucide `share-2`.
  static const share = IconData(0xe156, fontFamily: 'EcoIcons');

  /// Lucide `save`.
  static const save = IconData(0xe14d, fontFamily: 'EcoIcons');

  /// Lucide `folder-open`.
  static const folder = IconData(0xe247, fontFamily: 'EcoIcons');

  /// Lucide `image`.
  static const photo = IconData(0xe0f6, fontFamily: 'EcoIcons');

  /// Lucide `phone`.
  static const call = IconData(0xe133, fontFamily: 'EcoIcons');

  /// Lucide `gauge`.
  static const speed = IconData(0xe1bf, fontFamily: 'EcoIcons');

  /// Lucide `cpu`.
  static const chip = IconData(0xe0a9, fontFamily: 'EcoIcons');

  /// Lucide `shield-check`.
  static const safe = IconData(0xe1ff, fontFamily: 'EcoIcons');

  /// Lucide `trash-2`.
  static const trash = IconData(0xe18e, fontFamily: 'EcoIcons');

  /// Lucide `rotate-ccw`.
  static const reset = IconData(0xe148, fontFamily: 'EcoIcons');

  /// Lucide `eraser`.
  static const clearAll = IconData(0xe28f, fontFamily: 'EcoIcons');

  /// Lucide `cloud`.
  static const cloud = IconData(0xe088, fontFamily: 'EcoIcons');

  /// Lucide `contrast`.
  static const theme = IconData(0xe09d, fontFamily: 'EcoIcons');

  /// Lucide `target`.
  static const target = IconData(0xe180, fontFamily: 'EcoIcons');
}
