import 'package:flutter/material.dart';

import '../../manage_api.dart';
import '../../theme.dart';
import '../../widgets/app_icons.dart';
import '../../widgets/common.dart';
import '../desktop/layout.dart' show clockTime, shortDate;
import 'manage_controller.dart';

/// The right column: the folder's last build step by step, for a unit
/// Sembunyikan dari Standar (spek-hapus.txt), and Riwayat.
class ServerProcess extends StatelessWidget {
  const ServerProcess({super.key, required this.controller});

  final ManageController controller;

  @override
  Widget build(BuildContext context) {
    final folder = controller.folder!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BuildCard(folder: folder, status: controller.latestOf(folder), controller: controller),
        if (!folder.apl) ...[const SizedBox(height: 12), _SpekHapusCard(controller: controller)],
        const SizedBox(height: 12),
        _HistoryCard(history: controller.historyOf(folder)),
      ],
    );
  }
}

String _when(DateTime? d) => d == null ? '' : '${shortDate(d)} ${clockTime(d)}';

const _cardPadding = EdgeInsets.fromLTRB(20, 18, 20, 18);
const _titleStyle = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);

enum _Mark { done, now, fail, todo }

class _BuildCard extends StatelessWidget {
  const _BuildCard({required this.folder, required this.status, required this.controller});

  final ServerFolder folder;
  final BuildStatus? status;
  final ManageController controller;

  _Mark _markOf(BuildStep step) {
    final b = status;
    if (b == null) return _Mark.todo;
    final current = b.current;
    if (current == null || step.index < current.index) return _Mark.done;
    if (step != current) return _Mark.todo;
    return b.failed ? _Mark.fail : _Mark.now;
  }

  @override
  Widget build(BuildContext context) {
    final b = status;
    final (chip, chipBg, chipFg) = switch (b) {
      null => ('Kosong', AppColors.greySoft, AppColors.inkSoft),
      _ when b.failed => ('Gagal', AppColors.danger.withValues(alpha: .1), AppColors.danger),
      _ when b.running => ('Berjalan', AppColors.amberSoft, AppColors.amber),
      _ => ('Selesai', AppColors.greenSoft, AppColors.green),
    };
    final sub = '${folder.label} · ${b == null ? 'belum pernah diproses' : _when(b.updatedAt)}';
    return AppCard(
      padding: _cardPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Proses server', style: _titleStyle)),
              Pill(chip, background: chipBg, foreground: chipFg),
            ],
          ),
          Text(sub, style: TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 14),
          for (final step in BuildStep.values)
            _StepRow(
              label: step.label(apl: folder.apl),
              mark: _markOf(step),
              message: b?.message ?? '',
              last: step == BuildStep.values.last,
            ),
          const SizedBox(height: 6),
          if (b?.failed ?? false)
            FilledButton.icon(
              key: const Key('manage-retry'),
              onPressed: controller.sending ? null : controller.retry,
              icon: const AppIcon(AppGlyph.refresh, size: 16, color: Colors.white),
              label: const Text('Coba lagi'),
            )
          else if (!folder.apl)
            OutlinedButton.icon(
              key: const Key('manage-rebuild'),
              onPressed: (b?.running ?? false) || controller.sending ? null : controller.rebuild,
              icon: const AppIcon(AppGlyph.refresh, size: 16),
              label: const Text('Bangun ulang unit'),
            ),
        ],
      ),
    );
  }
}

/// One step of the timeline: a mark, and a line down to the next step.
class _StepRow extends StatelessWidget {
  const _StepRow({required this.label, required this.mark, required this.message, required this.last});

  final String label;
  final _Mark mark;
  final String message;
  final bool last;

  Widget _icon() => switch (mark) {
    _Mark.done => _circle(AppColors.green, const AppIcon(AppGlyph.check, size: 12, color: Colors.white)),
    _Mark.fail => _circle(AppColors.danger, const AppIcon(AppGlyph.close, size: 10, color: Colors.white)),
    _Mark.now => Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.orange, width: 2),
      ),
      child: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: AppColors.orange, shape: BoxShape.circle),
      ),
    ),
    _Mark.todo => Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.border, width: 2),
      ),
    ),
  };

  static Widget _circle(Color color, Widget child) => Container(
    width: 20,
    height: 20,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final strong = mark == _Mark.now || mark == _Mark.fail;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 20,
            child: Column(
              children: [
                _icon(),
                if (!last)
                  Expanded(child: Container(width: 2, color: mark == _Mark.done ? AppColors.green : AppColors.line)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 1, bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
                      color: mark == _Mark.todo ? AppColors.muted : AppColors.ink,
                    ),
                  ),
                  if (mark == _Mark.fail && message.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(message, style: TextStyle(fontSize: 12, color: AppColors.danger)),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SpekHapusCard extends StatefulWidget {
  const _SpekHapusCard({required this.controller});

  final ManageController controller;

  @override
  State<_SpekHapusCard> createState() => _SpekHapusCardState();
}

class _SpekHapusCardState extends State<_SpekHapusCard> {
  TextEditingController? _text;

  @override
  void dispose() {
    _text?.dispose();
    super.dispose();
  }

  Future<void> _save() => widget.controller.saveSpekHapus(_text!.text);

  @override
  Widget build(BuildContext context) {
    final saved = widget.controller.spekHapus;
    // Filled once, when the unit's file has arrived.
    if (saved != null) _text ??= TextEditingController(text: saved);
    return AppCard(
      padding: _cardPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Sembunyikan dari Standar', style: _titleStyle),
          Text('Satu judul per baris', style: TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 10),
          TextField(
            key: const Key('manage-spek-hapus'),
            controller: _text,
            enabled: _text != null,
            minLines: 4,
            maxLines: 10,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            decoration: InputDecoration(
              hintText: 'Contoh: Removal of cab*',
              filled: true,
              fillColor: AppColors.field,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.border),
              ),
            ),
          ),
          const SizedBox(height: 10),
          ListenableBuilder(
            listenable: _text ?? const AlwaysStoppedAnimation(0),
            builder: (context, _) => FilledButton(
              key: const Key('manage-spek-save'),
              onPressed: _text == null || widget.controller.sending || _text!.text == saved ? null : _save,
              child: const Text('Simpan'),
            ),
          ),
        ],
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.history});

  final List<BuildStatus> history;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: _cardPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Riwayat', style: _titleStyle),
          const SizedBox(height: 6),
          if (history.isEmpty) Text('Belum ada perubahan', style: TextStyle(fontSize: 12, color: AppColors.muted)),
          for (final b in history)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.divider)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(
                            style: TextStyle(fontSize: 12, color: AppColors.inkSoft),
                            children: [
                              TextSpan(
                                text: b.by,
                                style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.ink),
                              ),
                              TextSpan(text: ' · ${b.summary}'),
                              if (b.failed)
                                TextSpan(
                                  text: ' · gagal',
                                  style: TextStyle(color: AppColors.danger),
                                ),
                            ],
                          ),
                        ),
                        // Why it failed, once a newer build has the Proses server card.
                        if (b.failed && b.message.isNotEmpty && b != history.first)
                          Text(b.message, style: TextStyle(fontSize: 12, color: AppColors.danger)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(_when(b.updatedAt), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
