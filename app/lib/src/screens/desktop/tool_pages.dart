import 'package:flutter/widgets.dart';

import '../../store.dart';
import '../apl_screen.dart';
import '../cetok_screen.dart';
import '../convert_screen.dart';
import '../home_menu.dart';
import '../inspection_screen.dart';
import '../manage/manage_screen.dart';
import '../quiz_hub/leaderboard_screen.dart';
import '../quiz_hub_screen.dart';
import '../shell.dart';
import 'layout.dart';
import 'web_address.dart';

/// The pages of the side menu below the tabs, each with its address.
abstract final class ToolPages {
  static const quiz = ToolPage('quiz', _quiz, width: 960);
  static const leaderboard = ToolPage('quiz/leaderboard', _leaderboard, width: 960);
  static const convert = ToolPage('konversi', _convert, width: 720);
  static const cetok = ToolPage('cetok', _cetok, width: 1280);
  static const inspection = ToolPage('dim', _inspection, width: 1280);
  static const apl = ToolPage('apl', _apl);
  static const profile = ToolPage('profil', profileScreen, width: 960);

  /// Kelola manual at a folder (/admin/kelola-manual/PC210-10M0,
  /// .../apl/TRACK/PC210) or the trash (.../sampah); the address follows
  /// the folder picked inside.
  static ToolPage manuals({String? place, bool trash = false}) => ToolPage(
    'admin/${AdminPage.manuals.slug}',
    (_) => ManageScreen(place: place, trash: trash, onPlaceChanged: _showManualsPlace),
    width: 1600,
  );

  static void _showManualsPlace(String? place, {required bool trash}) {
    final base = ['admin', AdminPage.manuals.slug];
    WebAddress.pagePlace.value = trash
        ? webPath([...base, 'sampah'])
        : place == null
            ? null
            : webPath([...base, ...place.split('/')]);
  }

  /// An admin page; null for Data Cetok Online, a dialog.
  static ToolPage? admin(AdminPage page) {
    if (page == AdminPage.manuals) return manuals();
    final screen = page.screen;
    return screen == null ? null : ToolPage('admin/${page.slug}', (_) => screen, width: 1280);
  }

  /// The page at [id] ("quiz", "admin/karyawan"), if [store]'s login may
  /// open it.
  static ToolPage? byId(String id, AppStore store) {
    for (final page in [quiz, leaderboard, convert, cetok, apl, profile]) {
      if (page.id == id) return page;
    }
    if (id == inspection.id) return store.seesInspection ? inspection : null;
    for (final page in AdminPage.forSession(store.session)) {
      if (admin(page) case final tool? when tool.id == id) return tool;
    }
    return null;
  }

  static Widget _quiz(BuildContext _) => const QuizHubScreen();
  static Widget _leaderboard(BuildContext _) => const LeaderboardScreen();
  static Widget _convert(BuildContext _) => const ConvertScreen();
  static Widget _cetok(BuildContext context) => cetokPage(StoreScope.read(context));
  static Widget _inspection(BuildContext _) => const InspectionScreen();
  static Widget _apl(BuildContext _) => const AplListScreen();
}
