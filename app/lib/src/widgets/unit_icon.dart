import 'package:flutter/material.dart';

import '../screens/shell.dart';
import '../theme.dart';

/// A picture of the machine when the app has one for this model code,
/// otherwise a plain drawn machine.
class UnitIcon extends StatelessWidget {
  const UnitIcon({super.key, required this.unitId, this.kelompok, this.width = 82, this.height = 56});

  /// The unit folder name, like PC500LC-10.
  final String unitId;

  /// The unit's Home folder (CRANE TRUCK, LUBE TRUCK...), which picks the
  /// default picture; looked up in the catalog when not given.
  final String? kelompok;
  final double width;
  final double height;

  /// Letters and the first number of the unit id, which picks the picture:
  /// PC500-10 and PC500LC-10 are both a PC500.
  static String modelCode(String unitId) =>
      RegExp(r'^[A-Z]+[-_ ]?\d+').firstMatch(unitId.toUpperCase())?[0]?.replaceAll(RegExp(r'[-_ ]'), '') ?? '';

  /// Shown for units without a picture of their own and of no kind below.
  static const defaultPicture = 'assets/images/unit-default/umum.png';

  /// Default pictures by kind, matched on the folder and unit name.
  static final _defaults = {
    RegExp(r'CRANE'): 'crane',
    RegExp(r'LUBE|\bLUB\b|PELUMAS'): 'lube',
    RegExp(r'TOWER|LAMP|LIGHT|LAMPU'): 'tower',
    RegExp(r'WELD|\bLAS\b'): 'welding',
  };

  /// The default picture for a unit in folder [kelompok] named [unitId].
  static String defaultPictureFor(String kelompok, [String unitId = '']) {
    final text = '$kelompok $unitId'.toUpperCase();
    for (final e in _defaults.entries) {
      if (e.key.hasMatch(text)) return 'assets/images/unit-default/${e.value}.png';
    }
    return defaultPicture;
  }

  /// Model codes with a picture in `assets/units/<model>.png`.
  static const pictures = {
    // Section Track
    'PC2000', 'PC1250', 'PC500', 'PC210', 'CAT395', 'D375', 'D155', 'D85',
    // Section Wheel
    'HD785', 'CAT777', 'GD825', 'GD705', 'AROCS48', 'AROCS40', 'SV700',
    // Section Support
    'XAHS38', 'SAMSON75',
  };

  /// Unit names that do not start with their model code, by the start of
  /// the name in capitals without spaces or signs: DIECI SAMSON 75.10.
  static const _byName = {'DIECISAMSON75': 'SAMSON75'};

  /// The picture of [unitId], or null when the app has none.
  static String? pictureOf(String unitId) {
    var model = modelCode(unitId);
    if (!pictures.contains(model)) {
      final name = unitId.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
      model = _byName.entries.where((e) => name.startsWith(e.key)).firstOrNull?.value ?? '';
    }
    return pictures.contains(model) ? 'assets/units/${model.toLowerCase()}.png' : null;
  }

  String _kelompokOf(BuildContext context) {
    final store = context.getInheritedWidgetOfExactType<StoreScope>()?.notifier;
    return store?.catalog.units.where((u) => u.id == unitId).firstOrNull?.kelompok ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final picture = pictureOf(unitId);
    if (picture != null) {
      return SizedBox(width: width, height: height, child: Image.asset(picture, fit: BoxFit.contain));
    }
    return SizedBox(
      width: width,
      height: height,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: width * .08, vertical: height * .1),
        child: Image.asset(defaultPictureFor(kelompok ?? _kelompokOf(context), unitId), fit: BoxFit.contain),
      ),
    );
  }
}

/// A machine picture standing on a light grey tile with a soft shadow under
/// its tracks, so pictures of different sizes look alike in lists.
class PictureStage extends StatelessWidget {
  const PictureStage({super.key, required this.child, this.width = 112, this.height = 76});

  final Widget child;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(color: AppColors.field, borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Positioned(
            left: width * 0.16,
            right: width * 0.16,
            bottom: height * 0.09,
            child: Container(
              height: 8,
              decoration: const BoxDecoration(
                borderRadius: BorderRadius.all(Radius.elliptical(60, 4)),
                boxShadow: [BoxShadow(color: Color(0x29101828), blurRadius: 5)],
              ),
            ),
          ),
          Padding(padding: EdgeInsets.only(bottom: height * 0.1), child: child),
        ],
      ),
    );
  }
}
