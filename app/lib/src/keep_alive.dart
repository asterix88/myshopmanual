import 'package:flutter/services.dart';

import 'diagnostics.dart';

/// What keeps the app alive in the background.
enum KeepAliveReason {
  /// Manuals downloading.
  download('Mengunduh manual', 'downloads'),

  /// Nyel AI working on an answer.
  ai('Nyel AI sedang menjawab', 'chat');

  const KeepAliveReason(this.text, this.open);

  /// The notification's text.
  final String text;

  /// What a tap on the notification opens (see MainActivity).
  final String open;
}

/// A foreground service with a notification while manuals download or Nyel
/// AI answers: Android stops (or cuts the network of) apps in the background
/// after a few seconds on many phones, which broke downloads and questions
/// when the user switched to WhatsApp.
class KeepAlive {
  static const _channel = MethodChannel('mymanual/keepalive');

  /// The reasons holding the service now, oldest first.
  static final _held = <KeepAliveReason>[];

  /// Starts the service for [reason] (or keeps it running).
  static Future<void> hold(KeepAliveReason reason) async {
    if (_held.contains(reason)) return;
    _held.add(reason);
    await _call(_held.length == 1 ? 'start' : 'text', _held.last);
  }

  /// Ends [reason]; the service stops once nothing holds it.
  static Future<void> release(KeepAliveReason reason) async {
    if (!_held.remove(reason)) return;
    if (_held.isEmpty) {
      await _call('stop', reason);
    } else {
      await _call('text', _held.last);
    }
  }

  static Future<void> _call(String method, KeepAliveReason reason) async {
    try {
      await _channel.invokeMethod<void>(method, {'text': reason.text, 'open': reason.open});
    } on MissingPluginException {
      // Tests and platforms without the service.
    } catch (e) {
      Diagnostics.log('keepalive $method: $e');
    }
  }

  /// Calls [onOpen] with what to open ('downloads' or 'chat') when the user
  /// taps the notification, also when that tap started the app.
  static Future<void> listen(void Function(String open) onOpen) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'open') onOpen(call.arguments as String? ?? 'downloads');
    });
    try {
      final open = await _channel.invokeMethod<String>('takeOpen');
      if (open != null) onOpen(open);
    } on MissingPluginException {
      // Tests and platforms without the service.
    } catch (e) {
      Diagnostics.log('keepalive takeOpen: $e');
    }
  }
}
