import 'package:flutter/material.dart';

import '../theme.dart';

/// The round 44 px button on the right of a manual card (download, save).
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({super.key, required this.tooltip, required this.onPressed, required this.child});

  final String tooltip;
  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      style: IconButton.styleFrom(
        fixedSize: const Size(44, 44),
        minimumSize: const Size(44, 44),
        shape: CircleBorder(side: BorderSide(color: AppColors.border, width: 1.5)),
      ),
      icon: child,
      onPressed: onPressed,
    );
  }
}

/// A download in progress: a ring that fills up; tapping it pauses.
class DownloadProgressButton extends StatelessWidget {
  const DownloadProgressButton({super.key, required this.fraction, required this.onPressed});

  final double fraction;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Jeda',
      style: IconButton.styleFrom(fixedSize: const Size(44, 44), minimumSize: const Size(44, 44)),
      onPressed: onPressed,
      icon: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox.square(
            dimension: 40,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: fraction),
              duration: const Duration(milliseconds: 250),
              builder: (context, value, _) => CircularProgressIndicator(
                value: value,
                strokeWidth: 3,
                color: AppColors.navy,
                backgroundColor: AppColors.divider,
              ),
            ),
          ),
          Icon(Icons.pause_rounded, size: 18, color: AppColors.navy),
        ],
      ),
    );
  }
}
