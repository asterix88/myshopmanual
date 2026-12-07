part of '../inspection_screen.dart';

// One finding's detail sheet, where Action is filled in to close it.

/// White sheet with rounded top and a grab handle. With [onDragDown] the
/// whole sheet follows the finger downwards; dragged far or fast enough it
/// asks to close (which may say no, e.g. unsaved Action), else it slides back.
class _SheetFrame extends StatefulWidget {
  const _SheetFrame({required this.child, this.onDragDown});

  final Widget child;
  final Future<void> Function()? onDragDown;

  @override
  State<_SheetFrame> createState() => _SheetFrameState();
}

class _SheetFrameState extends State<_SheetFrame> with SingleTickerProviderStateMixin {
  late final AnimationController _back = AnimationController(vsync: this, duration: const Duration(milliseconds: 180))
    ..addListener(() => setState(() => _dy = _from * (1 - Curves.easeOut.transform(_back.value))));
  double _dy = 0;
  double _from = 0;

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  void _drag(DragUpdateDetails d) {
    _back.stop();
    setState(() => _dy = (_dy + d.delta.dy).clamp(0.0, double.infinity));
  }

  Future<void> _release(DragEndDetails d) async {
    final height = context.size?.height ?? 400;
    if (_dy > height * 0.25 || (d.primaryVelocity ?? 0) > 700) {
      await widget.onDragDown!();
    }
    if (!mounted || _dy == 0) return;
    _from = _dy;
    _back.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final handle = Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
      child: Center(
        child: Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2))),
      ),
    );
    final sheet = Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [handle, widget.child],
      ),
    );
    if (widget.onDragDown == null) return sheet;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: _drag,
      onVerticalDragEnd: _release,
      child: Transform.translate(offset: Offset(0, _dy), child: sheet),
    );
  }
}

class _Saved {
  const _Saved(this.action, this.sent, {this.problem});

  final String action;
  final bool sent;

  /// The new PROBLEM text when the finding was edited (not closed).
  final String? problem;
}

/// A finding's details and its ACTION; saving it makes the finding CLOSE.
class _FindingSheet extends StatefulWidget {
  const _FindingSheet({required this.row, required this.inspection});

  final InspectionRow row;
  final Inspection inspection;

  @override
  State<_FindingSheet> createState() => _FindingSheetState();
}

class _FindingSheetState extends State<_FindingSheet> {
  late final _action = TextEditingController(text: widget.row.action);
  late final _problem = TextEditingController(text: widget.row.problem);
  bool _saving = false;

  /// Editing PROBLEM (Mekanik daily, admins) instead of filling in Action.
  bool _editing = false;

  @override
  void dispose() {
    _action.dispose();
    _problem.dispose();
    super.dispose();
  }

  bool get _problemDirty => _problem.text.trim().toUpperCase() != widget.row.problem.trim().toUpperCase();
  bool get _dirty => _editing ? _problemDirty : _action.text.trim() != widget.row.action.trim();

  /// Edit only for OPEN findings that are on the sheet already.
  bool get _canEdit => widget.inspection.canEdit && !widget.row.closed && widget.row.localId == null;

  Future<bool> _dropEdit() async {
    if (!_problemDirty) return true;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Buang perubahan problem?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Lanjut edit')),
              TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Buang')),
            ],
          ),
        ) ==
        true;
  }

  Future<void> _cancelEdit() async {
    if (!await _dropEdit() || !mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _editing = false;
      _problem.text = widget.row.problem;
    });
  }

  Future<void> _saveProblem() async {
    final text = _problem.text.trim().replaceAll(RegExp(r'\s+'), ' ').toUpperCase();
    setState(() => _saving = true);
    try {
      final sent = await widget.inspection.setProblem(widget.row, text);
      if (mounted) Navigator.of(context).pop(_Saved(widget.row.action, sent, problem: text));
    } on InspectionException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showError(context, e);
    }
  }

  Future<void> _close() async {
    if (_editing) {
      if (await _dropEdit() && mounted) Navigator.of(context).pop();
      return;
    }
    if (_dirty) {
      final drop = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Buang isian Action?'),
          content: const Text('Tulisan yang belum disimpan akan hilang'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Lanjut isi')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Buang')),
          ],
        ),
      );
      if (drop != true || !mounted) return;
    }
    Navigator.of(context).pop();
  }

  Future<void> _save() async {
    final text = _action.text.trim().toUpperCase();
    setState(() => _saving = true);
    try {
      final sent = await widget.inspection.setAction(widget.row, text);
      if (mounted) Navigator.of(context).pop(_Saved(text, sent));
    } on InspectionException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.row;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final age = r.ageOn(DateTime.now());
    final found = [r.date, if (r.hm.isNotEmpty) 'HM ${r.hm}', if (age != null) '$age hari'].join(' · ');
    final canSave = !_saving && _dirty && (r.closed || _action.text.trim().isNotEmpty);
    Widget info(String label, String value, {bool first = false}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(border: first ? null : Border(top: BorderSide(color: AppColors.divider))),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 84, child: Text(label, style: TextStyle(fontSize: 13, color: AppColors.muted))),
              Expanded(child: Text(value, style: TextStyle(fontSize: 13, color: AppColors.ink))),
            ],
          ),
        );
    final infoBox = AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  alignment: Alignment.topCenter,
                  child: keyboard > 0
                      ? Text(
                          '${_who(r)} / ${r.leader} · ${r.date}',
                          style: TextStyle(fontSize: 12, color: AppColors.muted),
                        )
                      : Container(
                          decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(12)),
                          child: Column(
                            children: [
                              info('Inspector', r.inspector, first: true),
                              info('Leader', r.leader),
                              info('Ditemukan', found),
                            ],
                          ),
                        ),
                );
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: _SheetFrame(
          onDragDown: _close,
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + (keyboard > 0 ? 0 : MediaQuery.paddingOf(context).bottom)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${r.unit} · ${r.model}',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted),
                      ),
                    ),
                    StatusPill(closed: r.closed),
                  ],
                ),
                const SizedBox(height: 4),
                if (_editing) ...[
                  const SizedBox(height: 4),
                  _caps('PROBLEM'),
                  const SizedBox(height: 6),
                  TextField(
                    key: const Key('inspection-problem'),
                    controller: _problem,
                    autofocus: true,
                    minLines: 2,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.characters,
                    inputFormatters: [_Upper()],
                    onChanged: (_) => setState(() {}),
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                  ),
                  const SizedBox(height: 6),
                  Text('Tulisan lama tersimpan di catatan sheet', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  const SizedBox(height: 12),
                  infoBox,
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 50,
                          child: OutlinedButton(
                            key: const Key('inspection-edit-cancel'),
                            onPressed: _saving ? null : _cancelEdit,
                            style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                            child: const Text('Batal', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: SizedBox(
                          height: 50,
                          child: FilledButton(
                            key: const Key('inspection-save-problem'),
                            onPressed: !_saving && _problemDirty && _problem.text.trim().isNotEmpty ? _saveProblem : null,
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.navyFill,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            child: _saving
                                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                                : const Text('Simpan temuan', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(r.problem, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, height: 1.35, color: AppColors.ink)),
                    ),
                    if (_canEdit) ...[
                      const SizedBox(width: 12),
                      _EditButton(onTap: () => setState(() => _editing = true)),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                infoBox,
                const SizedBox(height: 14),
                _caps('ACTION'),
                const SizedBox(height: 6),
                TextField(
                  key: const Key('inspection-action'),
                  controller: _action,
                  minLines: 2,
                  maxLines: 4,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [_Upper()],
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Cth: done, replace saat service',
                    hintStyle: TextStyle(color: AppColors.faint, fontSize: 13),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 50,
                  child: FilledButton(
                    key: const Key('inspection-save-action'),
                    onPressed: canSave ? _save : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.navyFill,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: _saving
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                        : Text(r.closed ? 'Simpan perubahan' : 'Simpan', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  ),
                ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Widget _caps(String text) =>
    Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.5, color: AppColors.muted));

/// "Edit" beside the problem: thin outline, navy pencil (Mekanik daily).
class _EditButton extends StatelessWidget {
  const _EditButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: AppColors.border)),
      child: InkWell(
        key: const Key('inspection-edit'),
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const AppIcon(AppGlyph.pencil, size: 16),
              const SizedBox(width: 6),
              Text('Edit', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.navy)),
            ],
          ),
        ),
      ),
    );
  }
}
