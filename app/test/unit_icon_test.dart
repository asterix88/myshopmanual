import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mymanual/src/widgets/unit_icon.dart';

void main() {
  test('Wheel unit names pick their picture', () {
    expect(UnitIcon.modelCode('SV 700TF'), 'SV700');
    expect(UnitIcon.modelCode('AROCS 48X45K'), 'AROCS48');
    expect(UnitIcon.modelCode('AROCS 40X42K'), 'AROCS40');
    expect(UnitIcon.modelCode('GD825A-2'), 'GD825');
    expect(UnitIcon.modelCode('GD705-5'), 'GD705');
    expect(UnitIcon.modelCode('HD 785-7'), 'HD785');
    expect(UnitIcon.modelCode('CAT 777E'), 'CAT777');
  });

  test('every listed picture exists', () {
    for (final model in UnitIcon.pictures) {
      expect(File('assets/units/${model.toLowerCase()}.png').existsSync(), isTrue, reason: model);
    }
  });
}
