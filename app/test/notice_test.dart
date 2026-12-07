import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymanual/src/widgets/common.dart';

void main() {
  Future<ScaffoldMessengerState> app(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
    return tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger));
  }

  testWidgets('a notice goes after 1.5 seconds, also with a button', (tester) async {
    final messenger = await app(tester);
    messenger.showSnackBar(AppSnackBar(
      content: const Text('Tersimpan'),
      action: SnackBarAction(label: 'Buka', onPressed: () {}),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Tersimpan'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();
    expect(find.text('Tersimpan'), findsNothing);
  });

  testWidgets('a sideways swipe hides a notice', (tester) async {
    final messenger = await app(tester);
    messenger.showSnackBar(const AppSnackBar(content: Text('Tersimpan'), duration: Duration(seconds: 3)));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Tersimpan'), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(find.text('Tersimpan'), findsNothing);
  });
}
