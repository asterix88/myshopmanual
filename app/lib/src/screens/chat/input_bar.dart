part of '../chat_screen.dart';

// The bottom of the chat: 'working' indicators and the input bar.

class _Working extends StatelessWidget {
  const _Working({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              status,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown above the input while the phone downloads the search indexes of
/// manuals that are not downloaded, in any state of the chat.
class _Preparing extends StatelessWidget {
  const _Preparing({required this.progress});

  final AiIndexProgress progress;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    final bytes = p.totalBytes == 0 ? null : (p.receivedBytes / p.totalBytes).clamp(0.0, 1.0);
    return Container(
      color: AppColors.navySoft,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Menyiapkan indeks AI: ${p.ready}/${p.total} manual'
            '${p.totalBytes == 0 ? '' : ' (${formatSize(p.receivedBytes)}/${formatSize(p.totalBytes)})'}',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.navy),
          ),
          const SizedBox(height: 2),
          Text(
            'Jawaban sementara dari manual yang sudah terindeks',
            style: TextStyle(fontSize: 11, color: AppColors.muted),
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: bytes, minHeight: 4, borderRadius: BorderRadius.circular(2)),
        ],
      ),
    );
  }
}

/// The bar while the mic listens (see [_ChatScreenState._startVoice]).
class _Listening {
  const _Listening({required this.heard, required this.level, required this.onCancel, required this.onDone});

  final ValueListenable<String> heard;
  final ValueListenable<double> level;
  final VoidCallback onCancel;
  final VoidCallback onDone;
}

class _InputBar extends StatelessWidget {
  const _InputBar({
    super.key,
    required this.controller,
    required this.enabled,
    required this.hint,
    required this.onSend,
    required this.background,
    required this.fill,
    this.dimmed = false,
    this.photos = const [],
    this.onAddPhoto,
    this.onRemovePhoto,
    this.onOpenPhoto,
    this.onMic,
    this.listening,
  });

  final TextEditingController controller;
  final bool enabled;
  final String hint;
  final VoidCallback onSend;

  /// The bar and the field, which follow the chat's mode.
  final Color background;
  final Color fill;

  /// Shown faded (today's questions are used up); the placeholder stays.
  final bool dimmed;

  /// Photos to go with the next question, shown above the field.
  final List<File> photos;

  /// The camera button; null hides it (mode belajar).
  final VoidCallback? onAddPhoto;
  final void Function(int index)? onRemovePhoto;
  final void Function(int index)? onOpenPhoto;

  /// Speaking instead of typing: shown in place of Kirim while the field
  /// is empty.
  final VoidCallback? onMic;

  /// Set while the mic listens: × Batal, what is heard, ✓ Selesai.
  final _Listening? listening;

  @override
  Widget build(BuildContext context) {
    final full = photos.length >= AiChat.maxPhotos;
    final listening = this.listening;
    return Material(
      color: background,
      child: SafeArea(
        top: false,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: dimmed ? 0.45 : 1,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 6, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (photos.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 2, 0, 10),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final (i, photo) in photos.indexed)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: _PhotoThumb(
                                photo: photo,
                                onOpen: () => onOpenPhoto?.call(i),
                                onRemove: () => onRemovePhoto?.call(i),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                if (listening != null)
                  _ListeningRow(listening: listening)
                else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (onAddPhoto != null)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Opacity(
                          opacity: full ? 0.4 : 1,
                          child: IconButton(
                            tooltip: 'Tambah foto',
                            style: IconButton.styleFrom(
                              backgroundColor: full ? AppColors.greySoft : AppColors.navySoft,
                              fixedSize: const Size(44, 44),
                            ),
                            onPressed: enabled ? onAddPhoto : null,
                            icon: const AppIcon(AppGlyph.camera, size: 22),
                          ),
                        ),
                      ),
                    Expanded(
                      child: TextField(
                        controller: controller,
                        enabled: enabled,
                        minLines: 1,
                        maxLines: 4,
                        // Enter on the keyboard starts a new line; the send button
                        // next to the field sends the question.
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        style: const TextStyle(fontSize: 13),
                        decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor: fill,
                          hintText: hint,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                    ValueListenableBuilder(
                      valueListenable: controller,
                      builder: (context, value, _) => value.text.trim().isEmpty && photos.isEmpty && onMic != null
                          ? IconButton(
                              tooltip: 'Bicara',
                              onPressed: enabled ? onMic : null,
                              icon: const AppIcon(AppGlyph.mic),
                            )
                          : IconButton(
                              tooltip: 'Kirim',
                              onPressed: enabled ? onSend : null,
                              icon: Icon(Icons.send_rounded, color: AppColors.navy),
                            ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ListeningRow extends StatelessWidget {
  const _ListeningRow({required this.listening});

  final _Listening listening;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 4),
          child: IconButton(
            tooltip: 'Batal',
            style: IconButton.styleFrom(fixedSize: const Size(44, 44)),
            onPressed: listening.onCancel,
            icon: Icon(Icons.close_rounded, color: AppColors.muted),
          ),
        ),
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.fromLTRB(14, 8, 12, 10),
            decoration: BoxDecoration(color: AppColors.navySoft, borderRadius: BorderRadius.circular(22)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: AppColors.navy, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 8),
                    Text('Mendengarkan', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    const Spacer(),
                    _LevelBars(level: listening.level),
                  ],
                ),
                ValueListenableBuilder<String>(
                  valueListenable: listening.heard,
                  builder: (context, words, _) => words.isEmpty
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(words, style: TextStyle(fontSize: 13, height: 1.5, color: AppColors.ink)),
                        ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 6),
          child: IconButton(
            tooltip: 'Selesai',
            style: IconButton.styleFrom(backgroundColor: AppColors.navyFill, fixedSize: const Size(44, 44)),
            onPressed: listening.onDone,
            icon: const Icon(Icons.check_rounded, color: Colors.white),
          ),
        ),
      ],
    );
  }
}

/// How loud the mechanic speaks: bars that move with the voice.
class _LevelBars extends StatelessWidget {
  const _LevelBars({required this.level});

  final ValueListenable<double> level;

  // Each bar's share of the level, so they don't move as one block.
  static const _shape = [0.3, 0.55, 0.85, 1.0, 0.6, 0.9, 0.4, 0.75, 0.95, 0.5, 0.3, 0.65, 0.85, 0.45, 0.25];

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: level,
      builder: (context, value, _) => SizedBox(
        height: 24,
        child: Row(
          children: [
            for (final share in _shape)
              AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                margin: const EdgeInsets.only(left: 3),
                width: 3,
                height: 4 + 20 * share * value,
                decoration: BoxDecoration(
                  color: AppColors.navy.withValues(alpha: 0.45 + 0.55 * share),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A photo waiting to be sent, with × to take it out.
class _PhotoThumb extends StatelessWidget {
  const _PhotoThumb({required this.photo, required this.onOpen, required this.onRemove});

  final File photo;
  final VoidCallback onOpen;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 72,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: GestureDetector(
                onTap: onOpen,
                child: Image.file(photo, fit: BoxFit.cover, cacheWidth: 216),
              ),
            ),
          ),
          Positioned(
            top: 4,
            right: 4,
            child: Semantics(
              button: true,
              label: 'Hapus foto',
              child: GestureDetector(
                onTap: onRemove,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: const BoxDecoration(color: Color(0xB3101828), shape: BoxShape.circle),
                  child: const Icon(Icons.close, size: 14, color: Colors.white),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A sent or waiting photo, full screen, with two-finger zoom.
class _PhotoViewer extends StatelessWidget {
  const _PhotoViewer({required this.photos, this.initial = 0});

  final List<File> photos;
  final int initial;

  @override
  Widget build(BuildContext context) {
    final page = ValueNotifier(initial);
    return Scaffold(
      backgroundColor: const Color(0xFF0B0C0E),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0C0E),
        foregroundColor: Colors.white,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        leading: IconButton(
          tooltip: 'Tutup',
          onPressed: () => Navigator.pop(context),
          icon: const AppIcon(AppGlyph.close, color: Colors.white),
        ),
        title: photos.length < 2
            ? null
            : ValueListenableBuilder(
                valueListenable: page,
                builder: (context, i, _) => Text('${i + 1} / ${photos.length}',
                    style: const TextStyle(fontSize: 13, color: Color(0xFFC9CDD2))),
              ),
      ),
      body: PageView(
        controller: PageController(initialPage: initial),
        onPageChanged: (i) => page.value = i,
        children: [
          for (final photo in photos)
            InteractiveViewer(maxScale: 5, child: Center(child: Image.file(photo))),
        ],
      ),
    );
  }
}
