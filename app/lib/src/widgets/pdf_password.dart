import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';
import 'app_icons.dart';

/// For the PDF viewer of a locked manual (ManualFile.locked): tries the
/// password the reader gave before, then asks for it. PDFium calls it again
/// after a wrong one, and gives up when it returns null (Batal), which
/// closes the viewer.
PdfPasswordProvider? askPdfPassword(BuildContext context, AppStore store, ManualFile file) {
  if (!file.locked) return null;
  var tries = 0;
  return () async {
    tries++;
    final known = store.pdfPassword(file.key);
    if (tries == 1 && known != null) return known;
    store.forgetPdfPassword(file.key);
    if (!context.mounted) return null;
    final answer = await showDialog<(String, bool)>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PasswordDialog(title: file.title, wrong: tries > 1),
    );
    if (answer == null) {
      if (context.mounted) Navigator.of(context).maybePop();
      return null;
    }
    store.setPdfPassword(file.key, answer.$1, remember: answer.$2);
    return answer.$1;
  };
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.title, required this.wrong});

  final String title;
  final bool wrong;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();
  var _remember = true;

  @override
  void initState() {
    super.initState();
    _password.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _open() {
    if (_password.text.isNotEmpty) Navigator.pop(context, (_password.text, _remember));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          AppIcon(AppGlyph.lock, size: 22, color: AppColors.orangeText),
          const SizedBox(width: 10),
          const Text('Dokumen terkunci', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.title, style: TextStyle(fontSize: 13, color: AppColors.muted)),
          const SizedBox(height: 14),
          TextField(
            key: const Key('pdf-password'),
            controller: _password,
            obscureText: true,
            autofocus: true,
            onSubmitted: (_) => _open(),
            decoration: InputDecoration(
              labelText: 'Password',
              errorText: widget.wrong ? 'Password salah' : null,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 4),
          CheckboxListTile(
            value: _remember,
            onChanged: (v) => setState(() => _remember = v ?? false),
            title: const Text(kIsWeb ? 'Ingat di browser ini' : 'Ingat di HP ini', style: TextStyle(fontSize: 13)),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
        FilledButton(
          key: const Key('pdf-password-open'),
          onPressed: _password.text.isEmpty ? null : _open,
          child: const Text('Buka'),
        ),
      ],
    );
  }
}
