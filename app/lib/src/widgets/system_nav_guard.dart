import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Keeps every page above the phone's three-button navigation bar.
///
/// Android 15 draws apps edge to edge, so lists and buttons slid under the
/// translucent system bar. When the bar is tall (buttons, not the thin
/// gesture handle) the app is laid out above it and the bar sits on a solid
/// strip. Gesture navigation and full-screen reading are left as they are.
class SystemNavGuard extends StatelessWidget {
  const SystemNavGuard({super.key, required this.child});

  final Widget child;

  /// Gesture handles reserve about 16-24 dp; button bars 40-48 dp.
  static const buttonBarMin = 32.0;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bar = media.viewPadding.bottom;
    if (bar < buttonBarMin) return child;
    final inner = media.copyWith(
      padding: media.padding.copyWith(bottom: 0),
      viewPadding: media.viewPadding.copyWith(bottom: 0),
      viewInsets: media.viewInsets.copyWith(bottom: math.max(0, media.viewInsets.bottom - bar)),
    );
    return Column(
      children: [
        Expanded(child: MediaQuery(data: inner, child: child)),
        Container(
          height: bar,
          decoration: BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.line)),
          ),
        ),
      ],
    );
  }
}
