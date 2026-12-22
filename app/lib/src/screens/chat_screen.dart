/// Nyel AI chat. This file holds the chat page and its logic (sending a
/// question, history, quota, mode belajar); the pieces it draws are part
/// files under `chat/`:
///
/// - `intro.dart`      intro and the attached page
/// - `bubble.dart`     one bubble: answer text, page pictures, rating
/// - `input_bar.dart`  "working" indicators and the input bar
/// - `learning.dart`   mode belajar: switch, colors, logo, tutor bubbles
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide KeepAlive;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../ai.dart';
import '../diagnostics.dart';
import '../keep_alive.dart';
import '../models.dart';
import '../page_image.dart';
import '../platform/io.dart';
import '../platform/runtime.dart';
import '../store.dart';
import '../theme.dart';
import '../update_notifications.dart' show showAiAnswerReady;
import '../voice.dart';
import '../widgets/app_icons.dart';
import '../widgets/common.dart';
import '../widgets/logo_mark.dart';
import 'desktop/layout.dart';
import 'desktop/top_bar.dart';
import 'shell.dart';
import 'viewer_screen.dart';

part 'chat/bubble.dart';
part 'chat/input_bar.dart';
part 'chat/intro.dart';
part 'chat/learning.dart';

/// Nyel AI: answers from the manuals, citing the pages it used. Needs
/// internet; the search itself runs on the phone. In mode belajar it
/// answers as a Socratic tutor (see [AiChat.learning]).
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    this.client,
    this.file,
    this.page,
    this.livePage,
    this.question,
    this.photos = const [],
    this.voice,
  });

  /// For tests; the app uses a plain [http.Client].
  final http.Client? client;

  /// The manual page open in the viewer when Nyel AI was opened from it: the
  /// next question is about that page. The chat then opens over the viewer,
  /// so going back returns to the page.
  final ManualFile? file;
  final int? page;

  /// Set when the chat is a panel beside the viewer (web on a wide screen):
  /// the page shown now. Each page change attaches that page again.
  final ValueListenable<int>? livePage;

  /// Put in the input box to edit or send, when opened over another page
  /// (a quiz question): going back returns there.
  final String? question;

  /// Photos already attached (for screenshots; the app picks them with the
  /// camera button).
  final List<File> photos;

  /// For tests; the app uses the phone's speech recognizer.
  final VoiceInput? voice;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late final http.Client _client = widget.client ?? http.Client();
  late final AiChat _chat = AiChat(store: StoreScope.read(context), client: _client);
  final List<ChatEntry> _entries = [];

  /// The page the next question is about, until it is sent or taken off.
  late ManualFile? _file = widget.file;
  int? get _page => widget.livePage?.value ?? widget.page;

  static const _pageSuggestions = ['Terjemahkan halaman ini', 'Jelaskan halaman ini', 'Ringkas langkah kerjanya'];

  /// Messages sent or answered while the chat is open: they pop in, like in
  /// WhatsApp. Earlier ones loaded from the phone just appear.
  final _fresh = <ChatEntry>{};

  /// Answers written out word by word ([_TypeIn]): those that came while
  /// the chat was on screen.
  final _typing = <ChatEntry>{};
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    // The conversation is kept on the phone, so it carries on after a restart.
    _chat.load().then((entries) {
      _chat.cleanPhotos(entries).ignore();
      if (!mounted || entries.isEmpty || _entries.isNotEmpty) return;
      setState(() => _entries.addAll(entries));
      _scrollToEnd();
    });
    _recoverPhoto();
  }

  final _input = TextEditingController();

  /// Photos to go with the next question.
  late final List<File> _photos = List.of(widget.photos);
  final _scroll = ScrollController();
  String? _status;

  /// What Nyel AI is doing: here, or on the other chat screen (the tab, or
  /// one opened from a manual page and closed while the AI was working).
  String? get _shownStatus => _status ?? StoreScope.read(context).aiStatus;

  // Search in the conversation: the bubbles holding the words, and the one
  // shown now (counted from the newest, like a chat app).
  bool _searching = false;
  final _searchInput = TextEditingController();
  List<int> _hits = const [];
  int _hit = 0;
  final _bubbleKeys = <GlobalKey>[];

  static const _examples = [
    'Lampu hydraulic oil filter clogging menyala, apa yang harus dilakukan?',
    'Berapa tekanan relief main valve PC210?',
    'Interval penggantian oli engine D85?',
  ];

  // The daily count starts again at midnight: redraw then, in case the
  // chat stays open across it.
  Timer? _midnight;

  @override
  void initState() {
    super.initState();
    final question = widget.question;
    if (question != null) {
      _input.value = TextEditingValue(text: question, selection: TextSelection.collapsed(offset: question.length));
    }
    _scheduleMidnight();
    widget.livePage?.addListener(_pageMoved);
  }

  void _scheduleMidnight() {
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(next.difference(now) + const Duration(seconds: 1), () {
      if (!mounted) return;
      setState(() {});
      _scheduleMidnight();
    });
  }

  @override
  void dispose() {
    widget.livePage?.removeListener(_pageMoved);
    if (_listening) _voice.cancel().ignore();
    _heard.dispose();
    _level.dispose();
    _midnight?.cancel();
    if (widget.client == null) _client.close();
    _input.dispose();
    _searchInput.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // Asking by voice: what was heard shows in the bar while listening, then
  // goes into the field to check and send (a misheard word would otherwise
  // use up one of today's questions).
  late final VoiceInput _voice = widget.voice ?? PhoneVoiceInput();
  bool _listening = false;
  final _heard = ValueNotifier('');
  final _level = ValueNotifier(0.0);

  Future<void> _startVoice() async {
    if (_listening || _shownStatus != null) return;
    FocusScope.of(context).unfocus();
    _heard.value = '';
    _level.value = 0;
    setState(() => _listening = true);
    final error = await _voice.start(
      onWords: (words) => _heard.value = words,
      onLevel: (level) => _level.value = level,
      onEnd: _voiceEnded,
    );
    if (error != null) _voiceEnded(error);
  }

  void _voiceEnded(String? error) {
    if (!mounted || !_listening) return;
    final words = _heard.value.trim();
    setState(() => _listening = false);
    if (words.isNotEmpty) {
      final before = _input.text.trimRight();
      final text = before.isEmpty ? words : '$before $words';
      _input.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
      return;
    }
    _notice(
      error ?? 'Suara tidak terdengar',
      duration: const Duration(seconds: 3),
      action: SnackBarAction(label: 'Coba lagi', onPressed: _startVoice),
    );
  }

  final _barKey = GlobalKey();

  /// A short notice just above the input bar (and its photos), not over it.
  void _notice(String text, {Duration duration = const Duration(seconds: 2), SnackBarAction? action}) {
    final bar = _barKey.currentContext?.size?.height ?? 64;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        action: action,
        // Goes by itself, or swiped sideways (as AppSnackBar).
        persist: false,
        dismissDirection: DismissDirection.horizontal,
        duration: duration,
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(12, 0, 12, bar + 8),
      ));
  }

  void _cancelVoice() {
    if (!_listening) return;
    _voice.cancel().ignore();
    setState(() => _listening = false);
  }

  Future<void> _send([String? text]) async {
    final question = (text ?? _input.text).trim();
    final photos = text == null ? List.of(_photos) : <File>[];
    final typed = _input.text;
    if ((question.isEmpty && photos.isEmpty) || _shownStatus != null) return;
    if (_chat.questionsLeft == 0) return;
    final store = StoreScope.read(context);
    final file = _file;
    final page = _page;
    _input.clear();
    setState(() {
      _file = null;
      if (photos.isNotEmpty) _photos.clear();
    });
    final entry = ChatEntry.user(
      question,
      photos: [for (final p in photos) p.path],
      page: file == null || page == null
          ? null
          : AiSource(id: 0, file: file, unitName: store.unitNameOf(file), page: page),
    );
    final failed = await _run(
      entry,
      (onStatus) async {
        final jpegs = [for (final p in photos) await p.readAsBytes()];
        return _chat.ask(question, file: file, page: page, photos: jpegs, onStatus: onStatus);
      },
      status: photos.isEmpty ? null : 'Membaca foto…',
    );
    // Not sent (no connection, server busy): the photos and words go back
    // into the input, so nothing has to be taken again.
    if (failed && photos.isNotEmpty && mounted) {
      setState(() {
        _photos.insertAll(0, photos.where((p) => !_photos.contains(p)));
        if (_input.text.isEmpty) _input.text = typed;
      });
    }
  }

  /// Android may close the app while the camera is open (phones that save
  /// memory hard do); the photo then comes back here on the next start.
  /// The marker file says the camera was opened by Nyel AI, not Daily Check.
  Future<void> _recoverPhoto() async {
    if (!Platform.isAndroid) return;
    final dir = StoreScope.read(context).chatPhotosDir;
    final marker = File('$dir/.kamera');
    if (!await marker.exists()) return;
    try {
      final lost = await ImagePicker().retrieveLostData();
      await marker.delete();
      if (lost.isEmpty || lost.files == null) return;
      final saved = await _savePhotos(lost.files!, dir, AiChat.maxPhotos - _photos.length);
      if (mounted) setState(() => _photos.addAll(saved));
    } on Exception catch (e) {
      Diagnostics.log('photo recovery failed: $e');
    }
  }

  Future<List<File>> _savePhotos(List<XFile> picked, String dir, int left) async {
    await Directory(dir).create(recursive: true);
    final saved = <File>[];
    for (final (i, f) in picked.take(left).indexed) {
      // Bytes, not a file copy: on the web a picked photo is not a file.
      final target = File('$dir/${DateTime.now().millisecondsSinceEpoch}-$i.jpg');
      saved.add(await target.writeAsBytes(await f.readAsBytes()));
    }
    return saved;
  }

  /// The camera button: Kamera or Galeri, up to [AiChat.maxPhotos] photos.
  /// The picker shrinks each photo to 1280 px, small enough to send on a
  /// weak connection and still sharp enough to read a monitor.
  Future<void> _addPhoto() async {
    final left = AiChat.maxPhotos - _photos.length;
    if (left <= 0) {
      // Short, like the mode belajar limit notice.
      _notice('Batas ${AiChat.maxPhotos} foto tercapai');
      return;
    }
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Tambah foto', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            ),
            ListTile(
              leading: const AppIcon(AppGlyph.camera),
              title: const Text('Kamera', style: TextStyle(fontSize: 13)),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const AppIcon(AppGlyph.gallery),
              title: const Text('Galeri', style: TextStyle(fontSize: 13)),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    final photosDir = StoreScope.read(context).chatPhotosDir;
    final picker = ImagePicker();
    final marker = File('$photosDir/.kamera');
    List<XFile> picked;
    try {
      await Directory(photosDir).create(recursive: true);
      await marker.writeAsString('');
      picked = source == ImageSource.camera
          ? [?await picker.pickImage(source: source, maxWidth: 1280, maxHeight: 1280, imageQuality: 80)]
          : left == 1
          ? [?await picker.pickImage(source: source, maxWidth: 1280, maxHeight: 1280, imageQuality: 80)]
          : await picker.pickMultiImage(maxWidth: 1280, maxHeight: 1280, imageQuality: 80, limit: left);
    } on Exception catch (e) {
      Diagnostics.log('photo pick failed: $e');
      return;
    } finally {
      if (await marker.exists()) await marker.delete();
    }
    if (picked.isEmpty) return;
    final saved = await _savePhotos(picked, photosDir, left);
    if (mounted) setState(() => _photos.addAll(saved));
  }

  /// Takes a photo out before sending; its file goes too.
  void _removePhoto(int index) {
    final photo = _photos.removeAt(index);
    setState(() {});
    photo.delete().ignore();
  }

  /// Petunjuk: a hint for the tutor's last question, with no bubble of the
  /// mechanic's own.
  Future<void> _hint() => _run(null, (onStatus) => _chat.hint(onStatus: onStatus));

  /// "Ya, jelaskan" on the tutor's offer.
  Future<void> _explain(ChatEntry offer) {
    setState(() => offer.answered = true);
    return _run(ChatEntry.user('Ya, jelaskan.'), (onStatus) => _chat.explain(onStatus: onStatus));
  }

  /// "Coba lagi" on the tutor's offer: the mechanic keeps thinking.
  void _tryAgain(ChatEntry offer) {
    setState(() => offer.answered = true);
    _chat.resetProgress();
    _save();
  }

  /// Shows [shown] (the mechanic's message, if any), waits for [request]
  /// and shows its answer, then what follows from it: the offer of the full
  /// answer, or the end of today's allowance.
  /// Returns true when the request failed (no answer came back).
  Future<bool> _run(
    ChatEntry? shown,
    Future<ChatEntry> Function(void Function(String) onStatus) request, {
    String? status,
  }) async {
    if (_shownStatus != null) return false;
    setState(() {
      if (shown != null) _add(shown);
      _status = status ?? 'Memahami pertanyaan…';
    });
    final store = StoreScope.read(context);
    store.setAiStatus(_status);
    // The question is kept at once: closing this screen (back to the manual)
    // while the AI works must not lose it. The answer follows.
    await _save();
    var failed = false;
    _scrollToEnd();
    // Keeps the app and its connection alive while the mechanic switches to
    // another app; Android would otherwise cut the request off.
    unawaited(KeepAlive.hold(KeepAliveReason.ai));
    ChatEntry answer;
    try {
      answer = await request((s) {
        store.setAiStatus(s);
        if (mounted) setState(() => _status = s);
      });
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        unawaited(showAiAnswerReady());
      }
    } on AiException catch (e) {
      failed = true;
      answer = ChatEntry.assistant(e.message, failed: true);
    } catch (e, stack) {
      failed = true;
      // Never leave the chat stuck on its status line.
      debugPrint('Nyel AI failed: $e\n$stack');
      answer = ChatEntry.assistant('Gagal mencari jawaban. Coba lagi', failed: true);
    } finally {
      unawaited(KeepAlive.release(KeepAliveReason.ai));
    }
    if (!mounted) {
      // Closed meanwhile: the answer is still saved, and an open chat
      // screen shows it.
      _entries.add(answer);
      if (_chat.offerDue) {
        _entries.add(ChatEntry.offer());
        _chat.resetProgress();
      }
      await _save();
      store.setAiStatus(null);
      return failed;
    }
    setState(() {
      _add(answer);
      if (!failed && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) _typing.add(answer);
      _status = null;
      if (_chat.offerDue) {
        _add(ChatEntry.offer());
        _chat.resetProgress();
      }
    });
    if (_chat.questionsLeft == 0) _limitReached();
    _scrollToEnd();
    await _save();
    store.setAiStatus(null);
    return failed;
  }

  /// Today's allowance of the current mode is used up: a short notice, and
  /// mode belajar goes back to the normal mode (which has its own).
  void _limitReached() {
    final learning = _chat.learning;
    _showLimit(learning: learning);
    if (learning) _setLearning(false);
  }

  void _showLimit({required bool learning}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        AppSnackBar(
          content: Text(learning ? AiChat.learningLimitMessage : AiChat.limitMessage),
        ),
      );
  }

  /// The switch of mode belajar. Turning it on starts with the tutor's
  /// opening question; with today's learning allowance used up it only
  /// shows the notice, and the input stays off.
  void _setLearning(bool on) {
    if (_shownStatus != null || on == _chat.learning) return;
    _chat.setLearning(on);
    final usedUp = on && _chat.questionsLeft == 0;
    setState(() {
      if (on && !usedUp) {
        _add(ChatEntry.learning(on: true, at: DateTime.now()));
        _add(ChatEntry.opening());
      } else if (!on && _learningShown) {
        _add(ChatEntry.learning(on: false, at: DateTime.now()));
      }
    });
    if (usedUp) _showLimit(learning: true);
    _scrollToEnd();
    _save();
  }

  /// Whether the chat's last mode line says the tutor is on.
  bool get _learningShown {
    for (final e in _entries.reversed) {
      if (e.isDivider) return e.kind == EntryKind.learningOn;
    }
    return false;
  }

  void _add(ChatEntry entry) {
    _fresh.add(entry);
    _entries.add(entry);
  }

  Future<void> _save() async {
    try {
      await _chat.save(_entries);
    } on Object catch (e) {
      debugPrint('saving the chat failed: $e');
    }
  }

  /// 👍 sends the rating straight away; 👎 "Jawaban salah" first asks what is
  /// wrong. Both go to the admins with the question and the answer.
  Future<void> _rate(int index, {required bool good}) async {
    final entry = _entries[index];
    final asked = _entries.take(index).lastWhere((e) => e.fromUser, orElse: () => ChatEntry.user(''));
    // Photos stay on the phone; the admins see that there were some.
    final question = asked.photos.isEmpty ? asked.text : '[${asked.photos.length} foto] ${asked.text}'.trim();
    var text = '';
    if (!good) {
      final note = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 24),
          title: const Text('Jawaban salah?'),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Jawaban terkirim'),
                const SizedBox(height: 12),
                TextField(
                  controller: note,
                  maxLines: 3,
                  minLines: 2,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'Apa yang salah? (opsional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.navyFill),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Kirim'),
            ),
          ],
        ),
      );
      text = note.text.trim();
      note.dispose();
      if (ok != true || !mounted) return;
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _chat.report(question: question, answer: entry, rating: good ? 'good' : 'bad', note: text);
      if (!mounted) return;
      setState(() => entry.rating = good ? 'good' : 'bad');
      messenger.showSnackBar(AppSnackBar(
        content: Text(good ? 'Penilaian terkirim' : 'Laporan terkirim'),
      ));
      await _chat.save(_entries);
    } on AiException catch (e) {
      messenger.showSnackBar(AppSnackBar(content: Text(e.message)));
    } on Object catch (e) {
      debugPrint('rating failed: $e');
      messenger.showSnackBar(const AppSnackBar(content: Text('Penilaian gagal terkirim. Coba lagi')));
    }
  }

  /// Percakapan baru: forgets the conversation, the learning summary too. In
  /// mode belajar the tutor starts again with its opening question.
  Future<void> _newChat() async {
    setState(() {
      _entries.clear();
      _fresh.clear();
      _typing.clear();
      if (_chat.learning && _chat.questionsLeft != 0) {
        _entries
          ..add(ChatEntry.learning(on: true, at: DateTime.now()))
          ..add(ChatEntry.opening());
      }
    });
    _closeSearch();
    await _chat.clear();
    if (_entries.isNotEmpty) await _save();
  }

  String get _query => _searchInput.text.trim();

  void _closeSearch() {
    _searchInput.clear();
    setState(() {
      _searching = false;
      _hits = const [];
    });
  }

  void _findHits() {
    final query = _query.toLowerCase();
    setState(() {
      _hits = query.isEmpty
          ? const []
          : [
              for (final (i, e) in _entries.indexed)
                if (e.text.toLowerCase().contains(query)) i,
            ];
      _hit = _hits.length - 1;
    });
    _showHit();
  }

  void _moveHit(int step) {
    if (_hits.isEmpty) return;
    setState(() => _hit = (_hit + step).clamp(0, _hits.length - 1));
    _showHit();
  }

  void _showHit() {
    if (_hits.isEmpty) return;
    final index = _hits[_hit];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = index < _bubbleKeys.length ? _bubbleKeys[index].currentContext : null;
      if (target != null && target.mounted) {
        Scrollable.ensureVisible(target, alignment: 0.1, duration: const Duration(milliseconds: 250));
      }
    });
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        // The list is anchored at the bottom (reverse), so 0 is the newest.
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  GlobalKey _bubbleKey(int i) {
    while (_bubbleKeys.length <= i) {
      _bubbleKeys.add(GlobalKey());
    }
    return _bubbleKeys[i];
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    if (store.pendingAiQuestion != null) {
      // "Tanya Nyel AI" on a page: put the question in the box to edit or send.
      final question = store.takeAiQuestion()!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _input.value = TextEditingValue(
          text: question,
          selection: TextSelection.collapsed(offset: question.length),
        );
      });
    }
    // The other chat screen (the tab, or one opened from a manual page)
    // changed the conversation: show it as saved.
    if (_chat.revision >= 0 && _chat.revision != store.chatRevision && _status == null) {
      _chat.load().then((entries) {
        if (!mounted) return;
        setState(() {
          _entries
            ..clear()
            ..addAll(entries);
          _fresh.clear();
      _typing.clear();
        });
        _scrollToEnd();
      });
    }
    final offline = store.online == false;
    final aboutPage = _file != null && _page != null;
    final hasManuals = store.catalog.files.isNotEmpty || store.local.isNotEmpty;
    final learning = _chat.learning;
    final usedUp = _chat.questionsLeft == 0;
    final last = _entries.lastOrNull;
    // Petunjuk is there after each tutor question, once.
    final hintFor = learning &&
        last != null &&
        (last.kind == EntryKind.opening || last.kind == EntryKind.hint || (last.tutor && last.kind == EntryKind.message && !last.failed));
    return TweenAnimationBuilder<double>(
      tween: Tween(end: learning ? 1 : 0),
      duration: const Duration(milliseconds: 350),
      builder: (context, t, _) {
        final colors = _ChatPalette.lerp(t);
        // The Nyel AI tab on the web on a PC: the site's bar, the chat lined
        // up with every other page. Beside the viewer it keeps its own bar.
        final webTab = isDesktop(context) && widget.livePage == null;
        return Scaffold(
          backgroundColor: colors.background,
          appBar: webTab && !_searching ? _webBar(learning: learning) : _appBar(colors, learning: learning),
          body: PageWidth(
            maxWidth: 908,
            child: Column(
              children: [
                Expanded(
                  child: _entries.isEmpty && aboutPage
                      ? const _PageIntro()
                      : _entries.isEmpty
                      ? _Intro(examples: _examples, hasManuals: hasManuals, onExample: offline ? null : _send)
                      // Every bubble is built (the chat keeps at most 60), so a
                      // search hit far up can be scrolled to.
                      // Reversed like WhatsApp: the view stays at the newest
                      // message, so a new one grows in at the bottom and pushes the
                      // rest up instead of appearing below the screen.
                      : SingleChildScrollView(
                          controller: _scroll,
                          reverse: true,
                          padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final (i, entry) in _entries.indexed) _entry(i, entry, colors),
                              if (_shownStatus != null) _Working(status: _shownStatus!),
                            ],
                          ),
                        ),
                ),
                if (store.aiIndexProgress case final p?) _Preparing(progress: p),
                if (aboutPage)
                  _AttachedPage(
                    file: _file!,
                    page: _page!,
                    suggestions: _pageSuggestions,
                    onSuggestion: offline || _shownStatus != null || usedUp ? null : _send,
                    onRemove: () => setState(() => _file = null),
                  ),
                if (hintFor)
                  Container(
                    color: colors.surface,
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: _HintButton(
                      used: last.kind == EntryKind.hint,
                      onPressed: offline || _shownStatus != null ? null : _hint,
                    ),
                  ),
                _InputBar(
                  key: _barKey,
                  controller: _input,
                  enabled: !offline && _shownStatus == null && !usedUp,
                  // Used up: the field stays as it is, only dimmed; the notice
                  // said why.
                  dimmed: usedUp,
                  background: colors.surface,
                  fill: colors.field,
                  hint: offline
                      ? 'Perlu koneksi internet'
                      : learning
                      ? 'Tulis jawabanmu…'
                      : 'Tulis pertanyaan…',
                  onSend: _send,
                  photos: _photos,
                  onAddPhoto: _addPhoto,
                  onRemovePhoto: _removePhoto,
                  onMic: _startVoice,
                  listening: _listening
                      ? _Listening(heard: _heard, level: _level, onCancel: _cancelVoice, onDone: () => _voice.stop().ignore())
                      : null,
                  onOpenPhoto: (i) => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => _PhotoViewer(photos: List.of(_photos), initial: i),
                  )),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The viewer beside the panel moved to another page: ask about that one.
  void _pageMoved() {
    if (mounted) setState(() => _file = widget.file);
  }

  /// The web's top bar with mode belajar, search and Percakapan baru as
  /// buttons (the bar's ⋮ is the site's menu).
  PreferredSizeWidget _webBar({required bool learning}) {
    final idle = _shownStatus == null;
    return DesktopTopBar(
      title: learning ? 'Nyel AI · Mode belajar' : 'Nyel AI',
      actions: [
        _LearningSwitch(value: learning, onChanged: idle ? _setLearning : null),
        IconButton(
          tooltip: 'Cari di obrolan',
          onPressed: _entries.isEmpty ? null : () => setState(() => _searching = true),
          icon: AppIcon(AppGlyph.search, size: 22, color: AppColors.ink),
        ),
        IconButton(
          tooltip: 'Percakapan baru',
          onPressed: _entries.isEmpty || !idle ? null : _newChat,
          icon: AppIcon(AppGlyph.pencil, size: 20, color: AppColors.ink),
        ),
      ],
    );
  }

  PreferredSizeWidget _appBar(_ChatPalette colors, {required bool learning}) {
    return AppBar(
      // As a panel beside the viewer, back would close the viewer.
      automaticallyImplyLeading: widget.livePage == null,
      toolbarHeight: 64,
      titleSpacing: 14,
      backgroundColor: colors.bar,
      foregroundColor: colors.barIcon,
      iconTheme: IconThemeData(color: colors.barIcon),
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: colors.bar,
        statusBarIconBrightness: learning || AppColors.dark ? Brightness.light : Brightness.dark,
      ),
      shape: Border(bottom: BorderSide(color: learning ? colors.bar : AppColors.line)),
      title: _searching
          ? TextField(
              controller: _searchInput,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: (_) => _findHits(),
              style: TextStyle(fontSize: 15, color: colors.title),
              decoration: InputDecoration(
                hintText: 'Cari di obrolan…',
                hintStyle: TextStyle(color: colors.subtitle),
                border: InputBorder.none,
                isDense: true,
              ),
            )
          : Row(
              children: [
                _SpinningLogo(learning: learning),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Nyel AI',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.title),
                      ),
                      Text(
                        learning ? 'Mode belajar' : 'Teman diskusi masalah teknismu :)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: colors.subtitle, fontWeight: FontWeight.w400),
                      ),
                    ],
                  ),
                ),
              ],
            ),
      actions: [
        if (_searching) ...[
          if (_query.isNotEmpty)
            Center(
              child: Text(
                _hits.isEmpty ? '0' : '${_hits.length - _hit}/${_hits.length}',
                style: TextStyle(fontSize: 13, color: colors.subtitle),
              ),
            ),
          IconButton(
            tooltip: 'Lebih lama',
            onPressed: _hits.isNotEmpty && _hit > 0 ? () => _moveHit(-1) : null,
            icon: const Icon(Icons.keyboard_arrow_up),
          ),
          IconButton(
            tooltip: 'Lebih baru',
            onPressed: _hits.isNotEmpty && _hit < _hits.length - 1 ? () => _moveHit(1) : null,
            icon: const Icon(Icons.keyboard_arrow_down),
          ),
          IconButton(tooltip: 'Tutup pencarian', onPressed: _closeSearch, icon: const Icon(Icons.close)),
        ] else ...[
          _LearningSwitch(value: learning, onChanged: _shownStatus == null ? _setLearning : null),
          // Search and Percakapan baru sit in a menu, so the subtitle has room.
          PopupMenuButton<String>(
            tooltip: 'Lainnya',
            enabled: _entries.isNotEmpty,
            icon: Icon(Icons.more_vert, color: colors.barIcon),
            onSelected: (value) => switch (value) {
              'search' => setState(() => _searching = true),
              _ => _shownStatus == null ? _newChat() : null,
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'search', child: Text('Cari di obrolan')),
              PopupMenuItem(value: 'new', child: Text('Percakapan baru')),
            ],
          ),
        ],
      ],
    );
  }

  Widget _entry(int i, ChatEntry entry, _ChatPalette colors) {
    if (entry.isDivider) return _LearningDivider(key: _bubbleKey(i), entry: entry);
    return _Bubble(
      key: _bubbleKey(i),
      entry: entry,
      popIn: _fresh.contains(entry),
      typeIn: _typing.contains(entry),
      highlight: _searching ? _query : '',
      current: _searching && _hits.isNotEmpty && _hits[_hit] == i,
      card: colors.surface,
      userBubble: colors.userBubble,
      onRate: entry.fromUser || entry.failed || entry.kind != EntryKind.message || _shownStatus != null
          ? null
          : (good) => _rate(i, good: good),
      onExplain: entry.kind == EntryKind.offer && !entry.answered && _shownStatus == null ? () => _explain(entry) : null,
      onTryAgain: entry.kind == EntryKind.offer && !entry.answered && _shownStatus == null ? () => _tryAgain(entry) : null,
    );
  }
}
