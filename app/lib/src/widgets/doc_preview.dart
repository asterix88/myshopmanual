import 'package:flutter/material.dart';

import '../platform/io.dart';
import '../platform/runtime.dart';
import '../theme.dart';
import 'app_icons.dart';

/// Page 1 of the manual in a rounded square, or its icon until the preview
/// has been fetched; the same size for every file.
class DocPreview extends StatelessWidget {
  const DocPreview({super.key, required this.path, required this.glyph, this.size = defaultSize});

  static const double defaultSize = 56;

  final String? path;
  final AppGlyph glyph;
  final double size;

  @override
  Widget build(BuildContext context) {
    final path = this.path;
    if (path == null) return DocTile(glyph, size: size);
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(size * 0.2),
        border: Border.all(color: AppColors.border),
      ),
      child: imageFile(
        File(path),
        fit: BoxFit.cover,
        cacheWidth: 192,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => DocTile(glyph, size: size),
      ),
    );
  }
}
