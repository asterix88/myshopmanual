import 'package:flutter/material.dart';

import '../screens/shell.dart';
import '../theme.dart';

/// White rounded card used for every grouped list, like the company app.
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding, this.onTap, this.color, this.selected = false});

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;
  final Color? color;

  /// Outlined in navy, e.g. the search result shown in the preview beside it.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final content = Padding(padding: padding ?? EdgeInsets.zero, child: child);
    // One radius and one thin shadow for every card (docs/panduan-desain.md).
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: cardShadow,
      ),
      child: Material(
        color: color ?? AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: selected ? BorderSide(color: AppColors.navy, width: 1.5) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: onTap == null ? content : InkWell(onTap: onTap, child: content),
      ),
    );
  }
}

/// The thin shadow under cards.
const cardShadow = [BoxShadow(color: Color(0x14101828), blurRadius: 4, offset: Offset(0, 1))];

class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, required this.background, required this.foreground});

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(12)),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: foreground),
      ),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Text with the search matches (wrapped in \u0001…\u0002) highlighted.
class HighlightedSnippet extends StatelessWidget {
  const HighlightedSnippet(this.snippet, {super.key, this.maxLines = 3});

  final String snippet;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final spans = <TextSpan>[];
    final parts = snippet.split('\u0001');
    for (var i = 0; i < parts.length; i++) {
      final part = parts[i];
      if (i == 0) {
        spans.add(TextSpan(text: part));
        continue;
      }
      final end = part.indexOf('\u0002');
      if (end < 0) {
        spans.add(TextSpan(text: part));
        continue;
      }
      spans.add(TextSpan(
        text: part.substring(0, end),
        style: TextStyle(backgroundColor: AppColors.highlight, fontWeight: FontWeight.w600),
      ));
      spans.add(TextSpan(text: part.substring(end + 1)));
    }
    return Text.rich(
      TextSpan(children: spans),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 13, height: 1.5, color: AppColors.inkSoft),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message, this.action});

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    // Full width so the text is centred on the screen, not under the icon.
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: AppColors.border),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          if (message != null) ...[
            const SizedBox(height: 6),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ],
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}

/// The message of [error] without its "Exception:" / "FooException:" prefix.
String errorText(Object error) => switch (error) {
      final Exception e => e.toString().replaceFirst(RegExp(r'^\w*Exception:?\s*'), ''),
      _ => '$error',
    };

void showError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(AppSnackBar(content: Text('Gagal: ${errorText(error)}')));
}

/// "Coba lagi" under an empty state that waits for the manual list: fetches
/// the catalog again (search indexes follow) and says so when still offline.
class RetryButton extends StatefulWidget {
  const RetryButton({super.key});

  @override
  State<RetryButton> createState() => _RetryButtonState();
}

class _RetryButtonState extends State<RetryButton> {
  bool _busy = false;

  Future<void> _retry() async {
    final store = StoreScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    await store.refresh();
    if (!mounted) return;
    setState(() => _busy = false);
    if (store.online != true) {
      messenger.showSnackBar(const AppSnackBar(content: Text('Belum tersambung ke internet')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return TextButton(onPressed: _busy ? null : _retry, child: Text(_busy ? 'Memuat…' : 'Coba lagi'));
  }
}

/// Every notice in the app: gone after 1.5 seconds, also when it has a
/// button (Flutter keeps those until closed), and a sideways swipe hides it
/// sooner.
class AppSnackBar extends SnackBar {
  const AppSnackBar({
    super.key,
    required super.content,
    super.action,
    super.duration = const Duration(milliseconds: 1500),
    super.persist = false,
    super.dismissDirection = DismissDirection.horizontal,
  });
}
