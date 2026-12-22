import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymanual/src/screens/desktop/side_menu.dart';
import 'package:mymanual/src/screens/desktop/web_address.dart';

void main() {
  test('webPath encodes each part', () {
    expect(webPath(['unit', 'PC210-10M0']), '/unit/PC210-10M0');
    expect(webPath(['apl', 'E5138 APL']), '/apl/E5138%20APL');
  });

  test('a page group is found from its address', () {
    expect(MenuGroup.of('quiz/leaderboard'), MenuGroup.quiz);
    expect(MenuGroup.of('konversi'), MenuGroup.tools);
    expect(MenuGroup.of('dim'), MenuGroup.monitoring);
    expect(MenuGroup.of('admin/karyawan'), MenuGroup.admin);
    expect(MenuGroup.of('profil'), isNull);
  });

  testWidgets('the address is the top page with a name', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    var changes = 0;
    final observer = AddressObserver(() => changes++);
    await tester.pumpWidget(MaterialApp(navigatorKey: navigator, navigatorObservers: [observer], home: const SizedBox()));
    expect(observer.address, '/');

    navigator.currentState!.push(
      MaterialPageRoute<void>(settings: const RouteSettings(name: '/unit/PC210'), builder: (_) => const SizedBox()),
    );
    await tester.pumpAndSettle();
    expect(observer.address, '/unit/PC210');

    // A page without a name (a folder, a dialog) keeps the address below.
    navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const SizedBox()));
    await tester.pumpAndSettle();
    expect(observer.address, '/unit/PC210');

    navigator.currentState!.pop();
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(observer.address, '/');
    expect(changes, greaterThanOrEqualTo(5));
  });
}
