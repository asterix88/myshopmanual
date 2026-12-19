import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymanual/src/models.dart';
import 'package:mymanual/src/screens/search_filters.dart';
import 'package:mymanual/src/theme.dart';

void main() {
  const models = ['PC2000', 'PC210', 'D375', 'D155'];

  test('the Unit pill names at most two picked units, in list order', () {
    expect(unitFilterLabel(models, {}), 'Unit');
    expect(unitFilterLabel(models, {'D155'}), 'D155');
    expect(unitFilterLabel(models, {'D155', 'D375'}), 'D375, D155');
    expect(unitFilterLabel(models, {'D155', 'D375', 'PC210'}), 'PC210, D375 +1');
    expect(unitFilterLabel(models, {'PC500'}), 'PC500');
  });

  testWidgets('units and types toggle, several at once', (tester) async {
    var pickedModels = <String>{};
    var pickedTypes = <DocType>{};
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(dark: false),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SearchFilters(
              models: models,
              pickedModels: pickedModels,
              onModels: (m) => setState(() => pickedModels = m),
              pickedTypes: pickedTypes,
              onTypes: (t) => setState(() => pickedTypes = t),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Semua'), findsNothing);
    await tester.tap(find.text('OMM'));
    await tester.pump();
    await tester.tap(find.text('Partsbook'));
    await tester.pump();
    expect(pickedTypes, {DocType.omm, DocType.partsbook});
    await tester.tap(find.text('OMM'));
    await tester.pump();
    expect(pickedTypes, {DocType.partsbook});

    // The pop-up stays open while units are ticked.
    await tester.tap(find.byKey(const Key('search-unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('search-unit-D375')).first);
    await tester.pump();
    await tester.tap(find.byKey(const Key('search-unit-D155')).first);
    await tester.pump();
    expect(pickedModels, {'D375', 'D155'});
    await tester.pump();
    expect(find.text('D375, D155'), findsOneWidget);

    await tester.tap(find.byKey(const Key('search-unit-D375')).first);
    await tester.pump();
    expect(pickedModels, {'D155'});
  });
}
