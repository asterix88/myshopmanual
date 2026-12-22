import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The web version's page addresses: app.mymanual.my.id/cari, /quiz, ...
/// The address follows the page in view, so a refresh (F5) or a bookmark
/// opens the same page again.
abstract final class WebAddress {
  static Uri? _start;

  /// Keeps the address the browser opened with, before the app's first page
  /// replaces it; the website layout opens that page after login.
  static void keepStart() {
    if (kIsWeb) _start = Uri.base;
  }

  /// The address kept by [keepStart], once.
  static Uri? takeStart() {
    final start = _start;
    _start = null;
    return start;
  }

  /// The address of a page shown over the whole website layout (the
  /// manual viewer), while it is open.
  static final cover = ValueNotifier<String?>(null);

  /// Where a side menu page is inside itself, when its address says more
  /// than the page: /admin/kelola-manual/PC210-10M0. Cleared for each page.
  static final pagePlace = ValueNotifier<String?>(null);

  /// The text searched on the Cari tab, for /cari?q=.
  static final searchQuery = ValueNotifier<String>('');

  static String? _shown;

  /// Puts [address] in the browser's address bar without a new history entry.
  static void show(String address) {
    if (!kIsWeb || address == _shown) return;
    _shown = address;
    SystemNavigator.routeInformationUpdated(uri: Uri.parse(address), replace: true);
  }
}

/// An address from path parts, each encoded: webPath(['unit', 'PC210-10M0']).
String webPath(List<String> parts) => '/${parts.map(Uri.encodeComponent).join('/')}';

/// Follows a navigator's pages and names the address of the top one: the
/// last page pushed with a route name (RouteSettings.name). Pages without
/// one, such as dialogs and sub-pages, keep the address of the page below.
class AddressObserver extends NavigatorObserver {
  AddressObserver(this.onChange);

  final VoidCallback onChange;
  final _routes = <Route<dynamic>>[];

  String? get address => _routes.reversed.map((r) => r.settings.name).nonNulls.firstOrNull;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.add(route);
    onChange();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    onChange();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    onChange();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final i = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (i >= 0 && newRoute != null) _routes[i] = newRoute;
    onChange();
  }
}
