import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Colors taken from the Track Section logo (navy + orange); the layout
/// follows the company app the mechanics already use. Each color has a
/// light and a dark version; [dark] picks which (set before the app is
/// built, see [buildTheme]).
abstract final class AppColors {
  static bool dark = false;

  /// Navy of headers (Home, Konversi, Cetok, login): the same in light and
  /// dark mode, so it can be used in const widgets.
  static const header = Color(0xFF1E3A64);

  /// Secondary text and icons on [header].
  static const headerMuted = Color(0xFFC9D3E3);

  /// Selected text in fields on [header]: orange, so the selection stands
  /// out from the navy around it.
  static const selectionOnHeader = TextSelectionThemeData(
    cursorColor: Colors.white,
    selectionColor: Color(0x99F08A1C),
    selectionHandleColor: Color(0xFFF08A1C),
  );

  static Color _pick(int light, int night) => Color(dark ? night : light);

  /// Buttons, active tab, links.
  static Color get navy => _pick(0xFF1E3A64, 0xFF4A78BD);
  static Color get navyDark => _pick(0xFF142A4A, 0xFF0E1A2C);
  /// Large navy areas (cards, buttons, chips, chat bubbles). In dark mode
  /// it stays the deep header navy; [navy] turns light blue there and is
  /// only for text and icons.
  static Color get navyFill => _pick(0xFF1E3A64, 0xFF1E3A64);
  static Color get navySoft => _pick(0xFFE8EDF5, 0xFF1F2A3A);
  /// Text on [navySoft], such as the highlighted bookmark.
  static Color get navySoftInk => _pick(0xFF142A4A, 0xFFE6E8EB);
  static Color get orange => _pick(0xFFF08A1C, 0xFFF08A1C);
  static Color get orangeText => _pick(0xFFA0520A, 0xFFF5B26B);
  static Color get orangeSoft => _pick(0xFFFEF1E3, 0xFF3A2A18);
  static Color get background => _pick(0xFFF1F2F4, 0xFF111316);
  static Color get surface => _pick(0xFFFFFFFF, 0xFF1C1F24);
  static Color get ink => _pick(0xFF1F2328, 0xFFE6E8EB);
  /// Body text a step lighter than [ink].
  static Color get inkSoft => _pick(0xFF3A3F45, 0xFFC9CDD2);
  static Color get muted => _pick(0xFF6B7178, 0xFF9AA0A6);
  /// Chevrons and disabled text.
  static Color get faint => _pick(0xFF9AA0A6, 0xFF6B7178);
  static Color get tabInactive => _pick(0xFF8A9097, 0xFF8A9097);
  static Color get divider => _pick(0xFFEEF0F2, 0xFF2A2E35);
  /// Borders under bars and around pictures.
  static Color get line => _pick(0xFFE6E8EB, 0xFF2A2E35);
  static Color get border => _pick(0xFFDADDE1, 0xFF3A3F47);
  /// Background of text fields.
  static Color get field => _pick(0xFFF4F5F7, 0xFF262A30);
  static Color get greySoft => _pick(0xFFECEEF1, 0xFF2A2E35);
  /// Around the pages in the PDF viewer.
  static Color get viewerBackground => _pick(0xFFE4E6EA, 0xFF0B0C0E);
  static Color get green => _pick(0xFF1E7A46, 0xFF5CC98A);
  static Color get greenSoft => _pick(0xFFE8F6EE, 0xFF16301F);
  static Color get blue => _pick(0xFF1B5FB8, 0xFF7FB0F0);
  static Color get blueSoft => _pick(0xFFEAF2FD, 0xFF172A44);
  /// Text saying a manual has an update.
  static Color get update => _pick(0xFFC2410C, 0xFFFF8A50);
  static Color get danger => _pick(0xFFC62828, 0xFFEF5350);
  /// Warnings: offline, searches that found nothing.
  static Color get amber => _pick(0xFFB7791F, 0xFFE0A955);
  static Color get amberSoft => _pick(0xFFFDF3E1, 0xFF33280F);
  /// Behind matching words in search results.
  static Color get highlight => _pick(0xFFFFE066, 0xFF7A6400);

  // Mode belajar in Nyel AI: a navy app bar over a light navy chat, so the
  // mode is clear at a glance without leaving the navy + orange palette.
  static Color get learningBar => _pick(0xFF1E3A64, 0xFF1E3A64);

  /// Text under the title on [learningBar].
  static Color get learningBarMuted => _pick(0xFFC5D0E0, 0xFFC5D0E0);
  static Color get learningBackground => _pick(0xFFE4EAF3, 0xFF0E1A2C);

  /// Answer cards and the input bar.
  static Color get learningSurface => _pick(0xFFFFFFFF, 0xFF16233A);

  /// The input field and the tutor's question box.
  static Color get learningField => _pick(0xFFEDF1F7, 0xFF1F2E46);
  static Color get learningUserBubble => _pick(0xFF142A4A, 0xFF2D5490);

  /// The line of the "tutor aktif" divider.
  static Color get learningLine => _pick(0xFFB9C6D9, 0xFF2A3B56);

  /// The tutor's question and the divider text.
  static Color get learningInk => _pick(0xFF1E3A64, 0xFFC9D6EA);
}

ThemeData buildTheme({required bool dark}) {
  AppColors.dark = dark;
  final base = ThemeData(
    useMaterial3: true,
    brightness: dark ? Brightness.dark : Brightness.light,
    fontFamily: 'Poppins',
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.navy,
      brightness: dark ? Brightness.dark : Brightness.light,
      primary: AppColors.navy,
      secondary: AppColors.orange,
      surface: AppColors.surface,
      error: AppColors.danger,
    ),
    scaffoldBackgroundColor: AppColors.background,
  );
  return base.copyWith(
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.surface,
      foregroundColor: AppColors.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: AppColors.surface,
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      ),
      titleTextStyle: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: AppColors.ink,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(backgroundColor: AppColors.navyFill, foregroundColor: Colors.white),
    ),
    dividerTheme: DividerThemeData(color: AppColors.divider, thickness: 1, space: 1),
    // Dark grey in both themes: Material's dark default is a light bar that
    // glares against the dark screens.
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Color(dark ? 0xFF2E333A : 0xFF1F2328),
      contentTextStyle: const TextStyle(fontFamily: 'Poppins', fontSize: 13, color: Colors.white),
      actionTextColor: AppColors.orange,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    // Dialogs in the same Poppins sizes as the ⋮ menu, not Material's large
    // thin headline.
    dialogTheme: DialogThemeData(
      titleTextStyle: TextStyle(fontFamily: 'Poppins', fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.ink),
      contentTextStyle: TextStyle(fontFamily: 'Poppins', fontSize: 13, height: 1.45, color: AppColors.inkSoft),
    ),
    // Folders and manuals slide in from the side (as in Coursera).
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: SidePageTransitionsBuilder()},
    ),
    textTheme: base.textTheme.apply(bodyColor: AppColors.ink, displayColor: AppColors.ink),
  );
}

/// A new page slides in from the right while the page under it moves a
/// little to the left; going back plays it the other way.
class SidePageTransitionsBuilder extends PageTransitionsBuilder {
  const SidePageTransitionsBuilder();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 320);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final incoming = Tween(begin: const Offset(1, 0), end: Offset.zero).animate(
      CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic),
    );
    final outgoing = Tween(begin: Offset.zero, end: const Offset(-0.3, 0)).animate(
      CurvedAnimation(parent: secondaryAnimation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic),
    );
    return SlideTransition(
      position: outgoing,
      child: SlideTransition(
        position: incoming,
        child: DecoratedBox(
          // Without a background the page under it shows through the gaps.
          decoration: BoxDecoration(
            color: AppColors.background,
            boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 12)],
          ),
          child: child,
        ),
      ),
    );
  }
}
