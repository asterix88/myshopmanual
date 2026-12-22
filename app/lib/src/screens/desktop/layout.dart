import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// The web page on a PC or laptop gets a website layout (side menu, tables,
/// panels beside the manual); narrower windows and phones keep the app's.
const desktopMinWidth = 900.0;

bool isDesktop(BuildContext context) =>
    (debugDesktopLayout ?? kIsWeb) && MediaQuery.sizeOf(context).width >= desktopMinWidth;

/// Lets a screenshot test draw the web layout (tests do not run as web).
bool? debugDesktopLayout;

/// Tabs of the side menu, in the order of the phone's bottom bar.
enum DesktopTab { home, search, chat, specs, service }

/// A page from Fitur lainnya, Admin or the profile in the side menu. It takes
/// the place of the tab's page, with its own page stack, until a tab is
/// picked again.
class ToolPage {
  const ToolPage(this.id, this.build, {this.width = 1040});

  /// Names the page, for the side menu's highlight and the address.
  final String id;
  final WidgetBuilder build;

  /// The page is centred at most this wide, so phone layouts don't stretch.
  final double width;

  /// The page's web address: app.mymanual.my.id/quiz.
  String get address => '/$id';
}

/// Lets pages inside the website layout switch the side menu's tab.
class DesktopNav extends InheritedWidget {
  const DesktopNav({super.key, required this.select, required this.current, required super.child});

  final void Function(DesktopTab tab) select;
  final DesktopTab current;

  static DesktopNav? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<DesktopNav>();

  @override
  bool updateShouldNotify(DesktopNav oldWidget) => current != oldWidget.current;
}

/// Short Indonesian date: 2 Des 2026.
String shortDate(DateTime d) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

/// 21.57
String clockTime(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}.${d.minute.toString().padLeft(2, '0')}';
