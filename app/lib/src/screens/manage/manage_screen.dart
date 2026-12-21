import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../admin_api.dart';
import '../../manage_api.dart';
import '../../platform/pdf_picker.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../desktop/layout.dart' show desktopMinWidth;
import '../shell.dart';
import 'manage_controller.dart';
import 'server_process.dart';
import 'server_tree.dart';
import 'trash_view.dart';
import 'unit_files.dart';

/// Kelola manual (admins, web on a computer): upload, replace and delete a
/// unit's PDFs and follow the server build. Three columns: the server's
/// units, the picked unit's files, and its build.
class ManageScreen extends StatefulWidget {
  const ManageScreen({super.key, this.api, this.unitId, this.trash = false, this.onPlaceChanged});

  /// Tests pass their own server.
  final ManageApi? api;

  /// Where to open, from the web address; see [ManageController.start].
  final String? unitId;
  final bool trash;

  /// See [ManageController.onPlaceChanged].
  final void Function(String? unitId, {required bool trash})? onPlaceChanged;

  @override
  State<ManageScreen> createState() => _ManageScreenState();
}

class _ManageScreenState extends State<ManageScreen> {
  final _client = http.Client();
  late final ManageController _c;
  late final VoidCallback _stopDrops;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    final store = StoreScope.read(context);
    _c = ManageController(store, widget.api ?? ManageApi(AdminApi(store, _client)))
      ..onMessage = _notify
      ..onPlaceChanged = widget.onPlaceChanged
      ..start(unitId: widget.unitId, trash: widget.trash);
    _stopDrops = watchPdfDrops(
      onDragging: (on) => setState(() => _dragging = on && _takesDrops),
      onDrop: (files) {
        if (_takesDrops) _c.addFiles(files);
      },
    );
  }

  /// Files dropped anywhere on the browser window come here, so only while
  /// this page is the one on screen: the web side menu keeps it alive under
  /// other tabs and pages (TickerMode off, or another route on top). Set in
  /// build, which runs again when either changes.
  bool _onScreen = true;

  bool get _takesDrops => mounted && _onScreen && _c.unit != null && !_c.showTrash;

  void _notify(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(AppSnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _stopDrops();
    _c.dispose();
    _client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _onScreen = TickerMode.valuesOf(context).enabled && (ModalRoute.of(context)?.isCurrent ?? true);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Kelola manual'),
        shape: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      body: MediaQuery.sizeOf(context).width < desktopMinWidth
          ? const EmptyState(
              icon: Icons.computer,
              title: 'Buka di komputer',
              message: 'Kelola manual butuh layar lebar. Silakan buka di laptop atau PC',
            )
          : ListenableBuilder(
              listenable: _c,
              builder: (context, _) => Stack(
                children: [
                  SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: 220, child: ServerTree(controller: _c)),
                        const SizedBox(width: 16),
                        ..._content(),
                      ],
                    ),
                  ),
                  if (_dragging) _DropOverlay(unit: _c.unit!.id),
                ],
              ),
            ),
    );
  }

  List<Widget> _content() {
    if (_c.showTrash) return [Expanded(child: TrashView(controller: _c))];
    if (_c.unit == null) {
      return const [
        Expanded(
          child: EmptyState(icon: Icons.folder_open, title: 'Belum ada unit', message: 'Silakan buat unit baru'),
        ),
      ];
    }
    return [
      Expanded(child: UnitFiles(controller: _c)),
      const SizedBox(width: 16),
      SizedBox(
        width: 300,
        child: ServerProcess(key: ValueKey(_c.unit!.id), controller: _c),
      ),
    ];
  }
}

/// Shown while PDFs are dragged over the page: dropping anywhere uploads.
class _DropOverlay extends StatelessWidget {
  const _DropOverlay({required this.unit});

  final String unit;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: Container(
          color: AppColors.navy.withValues(alpha: .08),
          alignment: Alignment.center,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.navy, width: 2),
            ),
            child: Text(
              'Lepas untuk upload ke $unit',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ),
    );
  }
}
