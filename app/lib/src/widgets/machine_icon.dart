import 'package:flutter/material.dart';

import '../models.dart';
import 'unit_icon.dart';

/// The folder picture for a machine kind, one of the unit pictures in
/// assets/units; the plain drawn machine for a kind without one.
class MachineIcon extends StatelessWidget {
  const MachineIcon(this.machine, {super.key, this.width = 96});

  final Machine machine;
  final double width;

  static const _pictures = {
    'EXCAVATOR': 'assets/units/pc2000.png',
    'BULLDOZER': 'assets/units/d375.png',
    'HD': 'assets/units/hd785.png',
    'DT': 'assets/units/arocs48.png',
    'GRADER': 'assets/units/gd825.png',
    'COMPACTOR': 'assets/units/sv700.png',
    'COMPRESSOR': 'assets/units/xahs38.png',
    'TELEHANDLER': 'assets/units/samson75.png',
  };

  @override
  Widget build(BuildContext context) {
    final picture = _pictures[machine.label];
    return SizedBox(
      width: width,
      height: width * 2 / 3,
      child: picture != null
          ? Image.asset(picture, fit: BoxFit.contain)
          : Padding(
              padding: EdgeInsets.all(width * .08),
              child: Image.asset(UnitIcon.defaultPictureFor(machine.label), fit: BoxFit.contain),
            ),
    );
  }
}
