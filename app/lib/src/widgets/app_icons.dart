import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:path_drawing/path_drawing.dart';

import '../models.dart';
import '../theme.dart';

/// MyManual's own icons (see docs/panduan-desain.md): drawn on a 24 x 24
/// grid as navy lines with at most one orange part, so every screen uses
/// one icon style instead of a mix of icon sets.
class AppIcon extends StatelessWidget {
  const AppIcon(this.glyph, {super.key, this.size = 24, this.color, this.accent});

  final AppGlyph glyph;
  final double size;

  /// The lines; navy when not given.
  final Color? color;

  /// The one highlighted part; orange when not given. Pass [color] to draw
  /// the whole icon in one color (white on the orange Nyel AI button).
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final main = color ?? AppColors.navy;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _GlyphPainter(glyph, main, accent ?? (color == null ? AppColors.orange : main))),
    );
  }
}

/// One drawn part of an icon.
sealed class _Part {
  const _Part({this.width = 1.8, this.accent = false, this.fill = false});

  final double width;
  final bool accent;
  final bool fill;

  Path path();
}

class _P extends _Part {
  const _P(this.d, {super.width, super.accent, super.fill});

  final String d;

  @override
  Path path() => parseSvgPathData(d);
}

class _C extends _Part {
  const _C(this.x, this.y, this.r, {super.accent, super.fill});

  final double x, y, r;

  @override
  Path path() => Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
}

class _R extends _Part {
  const _R(this.x, this.y, this.w, this.h, this.r, {this.turn = 0});

  final double x, y, w, h, r;

  /// Degrees, around the rectangle's centre.
  final double turn;

  @override
  Path path() {
    final rect = Path()..addRRect(RRect.fromLTRBR(x, y, x + w, y + h, Radius.circular(r)));
    if (turn == 0) return rect;
    final c = Offset(x + w / 2, y + h / 2);
    final m = Matrix4.identity()
      ..translateByDouble(c.dx, c.dy, 0, 1)
      ..rotateZ(turn * math.pi / 180)
      ..translateByDouble(-c.dx, -c.dy, 0, 1);
    return rect.transform(m.storage);
  }
}

/// The icons. Document types first, then menus and actions.
enum AppGlyph {
  shopManual([
    _P('M5 3.5h10.5l3.5 3.5v13.5H5z'),
    _P('M8.5 16.5l4.2-4.2M12 9.5a2.4 2.4 0 1 0 3.2 3.2l-1.6-.3-.3-1.6z', accent: true),
  ]),
  omm([
    _P('M12 6.5C10 5 7 4.5 3.5 5v13c3.5-.5 6.5 0 8.5 1.5 2-1.5 5-2 8.5-1.5V5c-3.5-.5-6.5 0-8.5 1.5zM12 6.5v13'),
    _P('M15 9.5h3M15 12.5h3', accent: true),
  ]),
  partsbook([
    _R(3.5, 3.5, 7, 7, 1.5),
    _R(13.5, 3.5, 7, 7, 1.5),
    _R(3.5, 13.5, 7, 7, 1.5),
    _C(17, 17, 3.5, accent: true),
  ]),
  systemOperation([
    _C(6, 6.5, 2.5),
    _C(18, 12, 2.5),
    _C(6, 17.5, 2.5),
    _P('M8.5 6.5h3.5a3 3 0 0 1 3 3M8.5 17.5h3.5a3 3 0 0 0 3-3', accent: true),
  ]),
  testing([
    _P('M4.5 16.5a7.5 7.5 0 1 1 15 0'),
    _P('M12 16.5l3.6-5', width: 2, accent: true),
    _C(12, 16.5, 1.6, fill: true),
    _P('M4 20h16'),
  ]),
  disassembly([
    _R(3.5, 9, 8, 10, 1.5),
    _R(13, 4.5, 7.5, 9, 1.5, turn: 12),
    _P('M13.5 17.5h6M17.5 15.5l2 2-2 2', accent: true),
  ]),
  troubleshooting([
    _P('M12 3.5l9 16H3z'),
    _P('M10 11.2a2 2 0 1 1 2.9 1.8c-.6.3-.9.8-.9 1.4', accent: true),
    _C(12, 17, 1.1, accent: true, fill: true),
  ]),
  diagram([
    _P('M3.5 7h3.2M8.5 8.8V17h5.2M15.5 15.2V7h5'),
    _C(8.5, 7, 1.8, accent: true),
    _C(15.5, 17, 1.8, accent: true),
  ]),
  engine([
    _P('M7 8.5h7l2 2h2.5v6H16l-2 2H8.5L6 16H3.5v-5H6z'),
    _P('M9 5.5h5M11.5 5.5v3M18.5 12h2v2.5h-2'),
    _P('M11.8 10.5l-1.6 3h2.6l-1.6 3', width: 1.7, accent: true),
  ]),
  general([
    _P('M5 3.5h9.5L19 8v12.5H5z'),
    _P('M14.5 3.5V8H19'),
    _C(12, 14.5, 2.2, accent: true),
    _P('M12 10.3v1.4M12 17.3v1.4M7.8 14.5h1.4M14.8 14.5h1.4M9 11.5l1 1M14 16.5l1 1M9 17.5l1-1M14 12.5l1-1',
        width: 1.6, accent: true),
  ]),

  home([_P('M4 10.5L12 4l8 6.5V20h-5.5v-5.5h-5V20H4z')]),
  search([_C(10.5, 10.5, 6), _P('M15 15l5 5', width: 2)]),
  // Nyel AI: the hex nut of the MyManual logo inside a speech bubble.
  nyel([
    _P('M4 6.5a3 3 0 0 1 3-3h10a3 3 0 0 1 3 3v7a3 3 0 0 1-3 3h-6l-4.5 4v-4H7a3 3 0 0 1-3-3z', width: 1.9),
    _P('M12 6.6l2.7 1.55v3.1L12 12.8l-2.7-1.55v-3.1z', width: 1.7),
  ]),
  standar([
    _P('M4.5 16.5a7.5 7.5 0 1 1 15 0'),
    _P('M12 16.5l3.6-5', width: 2),
    _C(12, 16.5, 1.6, fill: true),
    _P('M4 20h16'),
  ]),
  servis([
    _R(3.5, 5, 17, 15, 2),
    _P('M3.5 9.5h17M8 3v4M16 3v4'),
    _P('M8.5 14.5l2.3 2.3 4.7-4.6'),
  ]),
  torque([
    _P('M5 19l8.5-8.5', width: 2),
    _P('M13 5.5a4 4 0 0 0 5.5 5.5l-2.3-.5-.6-2.4-2.4-.6z'),
  ]),
  oil([_P('M12 3.5c3 3.8 5.5 6.8 5.5 10a5.5 5.5 0 0 1-11 0c0-3.2 2.5-6.2 5.5-10z')]),
  gauge([
    _P('M4.5 16.5a7.5 7.5 0 1 1 15 0'),
    _P('M12 16.5l3.6-5', width: 2, accent: true),
    _C(12, 16.5, 1.6, fill: true),
  ]),
  bookmark([_P('M7 3.5h10v17l-5-3.8-5 3.8z')]),
  bookmarkOn([_P('M7 3.5h10v17l-5-3.8-5 3.8z', accent: true, fill: true)]),
  contents([
    _P('M9 6.5h11M9 12h11M9 17.5h11'),
    _C(4.8, 6.5, 1.3, fill: true),
    _C(4.8, 12, 1.3, fill: true),
    _C(4.8, 17.5, 1.3, fill: true),
  ]),
  bell([_P('M6 16.5V11a6 6 0 0 1 12 0v5.5l1.5 2H4.5z'), _P('M10 20.5h4')]),
  // Petunjuk (a hint) in mode belajar: a light bulb.
  hint([
    _P('M9 17.5h6M10 20.5h4'),
    _P('M12 3.5a6 6 0 0 0-3.6 10.8c.6.5 1 1.2 1 2v.2h5.2v-.2c0-.8.4-1.5 1-2A6 6 0 0 0 12 3.5z', accent: true),
  ]),
  trash([_P('M4.5 7h15M9.5 7V4.5h5V7M6.5 7l1 13h9l1-13M10 11v5.5M14 11v5.5')]),
  clock([_C(12, 12, 8.5), _P('M12 7.5V12l3 2')]),
  info([_C(12, 12, 8.5), _P('M12 11v5.5'), _C(12, 7.8, 1.1, fill: true)]),
  thumbUp([
    _P('M7.5 10.5V20H4.5v-9.5zM7.5 11l3.6-6.5c1.4 0 2.4 1 2.1 2.6l-.7 3.4h5.6a1.8 1.8 0 0 1 1.8 2.1l-1.2 6.3a1.8 1.8 0 0 1-1.8 1.6H7.5',
        width: 1.7),
  ]),
  thumbDown([
    _P('M16.5 13.5V4h3v9.5zM16.5 13l-3.6 6.5c-1.4 0-2.4-1-2.1-2.6l.7-3.4H5.9a1.8 1.8 0 0 1-1.8-2.1l1.2-6.3A1.8 1.8 0 0 1 7.1 3.5h9.4',
        width: 1.7),
  ]),
  send([_P('M4.5 12L20 4.5 16 20l-4-6.5z'), _P('M12 13.5l8-9')]),
  chevronDown([_P('M7 10l5 5 5-5')]),
  /// Bars of a chart: Statistik pages.
  stats([_P('M4 20V10M10 20V4M16 20v-7'), _P('M21 20H3', accent: true)]),
  chevronRight([_P('M10 7l5 5-5 5')]),
  /// Web desktop: show or hide the side menu.
  menu([_P('M4 7h16M4 12h16M4 17h16')]),
  /// Web desktop: the Monitoring group of the side menu.
  monitoring([_R(4, 4, 7, 7, 2), _R(13, 4, 7, 7, 2), _R(4, 13, 7, 7, 2), _P('M13 15a2 2 0 0 1 2-2h3a2 2 0 0 1 2 2v3a2 2 0 0 1-2 2h-3a2 2 0 0 1-2-2z', accent: true)]),
  calendar([_R(4, 5.5, 16, 14, 2), _P('M4 10h16M8.5 3.5v4M15.5 3.5v4')]),
  // Grouped rows: Daily Inspection's per-model view.
  stack([_R(4, 5, 16, 5, 1.5), _R(4, 14, 16, 5, 1.5)]),
  // Up and down arrows: flip a sort order.
  sort([_P('M8 4v16M8 20l-3-3M8 20l3-3M16 20V4M16 4l-3 3M16 4l3 3')]),
  check([_P('M5 12.5l4.5 4.5L19 7.5', width: 2)]),
  // A section: stacked layers, the lower one in the accent.
  section([_P('M12 4l8.5 4.7L12 13.4 3.5 8.7z'), _P('M3.5 13.3L12 18l8.5-4.7', accent: true)]),
  // Quiz (from the approved Quiz mockup v20).
  quiz([
    _R(4, 3.5, 16, 17, 2.5),
    _P('M9.6 9.2a2.4 2.4 0 1 1 3.4 2.2c-.6.3-1 .8-1 1.5v.6', accent: true),
    _C(12, 16.3, 1.1, accent: true, fill: true),
  ]),
  // Question types on "Buat soal quiz".
  typePg([_C(6, 7, 2), _C(6, 17, 2, accent: true, fill: true), _P('M11 7h9M11 17h9')]),
  typeBs([_P('M4 12.5l3.5 3.5L14 9', width: 2), _P('M15 15l5 5M20 15l-5 5', accent: true)]),
  typeGambar([_R(3, 5, 18, 14, 2), _C(9, 10, 1.6, accent: true), _P('M21 16l-5-5-8 8')]),
  typeKartu([_R(4, 6.5, 12.5, 14, 2), _P('M8 3.5h10a2 2 0 0 1 2 2V17', accent: true)]),
  typeCampur([_R(4, 4, 7, 7, 1.5), _R(13, 4, 7, 7, 1.5), _R(4, 13, 7, 7, 1.5), _C(16.5, 16.5, 3.5, accent: true)]),
  /// Turn a kartu over.
  flip([_P('M4 12a8 8 0 0 1 13.7-5.6L20 9M20 4v5h-5'), _P('M20 12a8 8 0 0 1-13.7 5.6L4 15M4 20v-5h5')]),
  flame([_P('M12 3c1 3.5 5 5.5 5 10a5 5 0 0 1-10 0c0-2.5 1.5-4 2.5-5 .3 1.6 1 2.5 2 3 .5-3 .5-5.5.5-8z')]),
  trophy([_P('M8 4h8v5a4 4 0 0 1-8 0z'), _P('M8 6H5a3 3 0 0 0 3 4M16 6h3a3 3 0 0 1-3 4M12 13v4M8 20h8')]),
  unit([_P('M3 17h13l3-4h2'), _C(6, 18, 2), _C(14, 18, 2), _P('M5 13V8h6l2 5')]),
  list([_P('M9 6h11M9 12h11M9 18h11'), _P('M4 6h.01M4 12h.01M4 18h.01', width: 2.4)]),
  flag([_P('M5 21V4h11l-1.5 4L16 12H5')]),
  book([_P('M5 4h10a3 3 0 0 1 3 3v13H8a3 3 0 0 1-3-3z'), _P('M5 17a3 3 0 0 1 3-3h10')]),
  refresh([_P('M20 12a8 8 0 1 1-2.3-5.7'), _P('M20 4v5h-5')]),
  close([_P('M6 6l12 12M18 6L6 18', width: 2)]),
  cross([_P('M7 7l10 10M17 7L7 17', width: 2.4)]),
  cloudOff([_P('M7 18h10a4 4 0 0 0 .8-7.9A6 6 0 0 0 7.2 8.4'), _P('M4.5 10.5A4 4 0 0 0 7 18'), _P('M3 3l18 18')]),
  pencil([_P('M4 20h4L19 9l-4-4L4 16z')]),
  sparkle([_P('M12 4l1.8 4.6L18.5 10l-4.7 1.6L12 16l-1.8-4.4L5.5 10l4.7-1.4z'), _P('M18 16l.7 1.8 1.8.7-1.8.7-.7 1.8-.7-1.8-1.8-.7 1.8-.7z', accent: true)]),
  heart([_P('M12 19.5s-7.5-4.4-7.5-9.7A4.1 4.1 0 0 1 12 7.6a4.1 4.1 0 0 1 7.5 2.2c0 5.3-7.5 9.7-7.5 9.7z', accent: true)]),
  external([_P('M18.5 13.5v6h-14v-14h6'), _P('M14 4.5h5.5V10M19.5 4.5l-8 8', accent: true)]),
  logout([_P('M10 4.5H5v15h5'), _P('M14.5 8l4 4-4 4M18.5 12H9.5', accent: true)]),
  person([_C(12, 8.5, 3.8), _P('M4.5 20c.8-3.8 3.7-6 7.5-6s6.7 2.2 7.5 6', accent: true)]),
  // Nyel AI's photo button: a camera with the lens in the accent.
  camera([_P('M3 8h4l2-3h6l2 3h4v11H3z'), _C(12, 13, 3.5, accent: true)]),
  gallery([_R(3, 4, 18, 16, 2), _C(8.5, 9.5, 1.6, accent: true), _P('M3 16l5-5 5 5 3-3 5 5')]),
  mic([_R(9, 3, 6, 11, 3), _P('M5 11a7 7 0 0 0 14 0M12 18v3', accent: true)]),
  upload([_P('M12 15V4M7 9l5-5 5 5', accent: true), _P('M4 15v5h16v-5')]),
  folder([_P('M3.5 6.5A1.5 1.5 0 0 1 5 5h4.5l2 2.5H19a1.5 1.5 0 0 1 1.5 1.5v8.5A1.5 1.5 0 0 1 19 19H5a1.5 1.5 0 0 1-1.5-1.5z')]),
  document([_P('M7 3h7l4 4v14H7z'), _P('M14 3v4h4')]),
  /// A manual locked with a password by its author.
  lock([_R(5, 11, 14, 10, 2), _P('M8 11V7.5a4 4 0 0 1 8 0V11')]),
  plus([_P('M12 5v14M5 12h14', width: 2)]);

  const AppGlyph(this._parts);

  final List<_Part> _parts;
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.glyph, this.color, this.accent);

  final AppGlyph glyph;
  final Color color;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    for (final part in glyph._parts) {
      final paint = Paint()
        ..color = part.accent ? accent : color
        ..style = part.fill ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = part.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(part.path(), paint);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) => old.glyph != glyph || old.color != color || old.accent != accent;
}

/// The icon of a manual, from its title first (CAT's SIS books and diagrams
/// have no type of their own), then from its type.
/// A locked manual shows its lock (orange on [DocTile]).
AppGlyph docGlyph(ManualFile file) => file.locked ? AppGlyph.lock : glyphForTitle(file.title) ?? switch (file.type) {
      DocType.shopManual => AppGlyph.shopManual,
      DocType.omm => AppGlyph.omm,
      DocType.partsbook => AppGlyph.partsbook,
      DocType.other => AppGlyph.general,
    };

AppGlyph? glyphForTitle(String title) {
  final t = title.toLowerCase();
  if (t.contains('troubleshoot')) return AppGlyph.troubleshooting;
  if (t.contains('testing') || t.contains('adjusting')) return AppGlyph.testing;
  if (t.contains('disassembly') || t.contains('assembly')) return AppGlyph.disassembly;
  if (t.contains('system operation')) return AppGlyph.systemOperation;
  if (t.contains('schematic') || t.contains('diagram') || t.contains('wiring')) return AppGlyph.diagram;
  if (t.contains('part') && (t.contains('book') || t.contains('catalog'))) return AppGlyph.partsbook;
  if (t.contains('operation') && t.contains('maintenance')) return AppGlyph.omm;
  if (t.contains('engine')) return AppGlyph.engine;
  if (t.contains('shop manual')) return AppGlyph.shopManual;
  return null;
}

/// A document icon on its light navy tile, as on the unit page.
class DocTile extends StatelessWidget {
  const DocTile(this.glyph, {super.key, this.size = 44, this.muted = false});

  final AppGlyph glyph;
  final double size;

  /// Grey, for a document that is not on the server yet.
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final locked = glyph == AppGlyph.lock && !muted;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: muted ? AppColors.greySoft : locked ? AppColors.orangeSoft : AppColors.navySoft,
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      child: AppIcon(
        glyph,
        size: size * (locked ? 0.45 : 0.55),
        color: muted ? AppColors.faint : locked ? AppColors.orangeText : null,
        accent: muted ? AppColors.border : null,
      ),
    );
  }
}
