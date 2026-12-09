import 'dart:io';

import 'package:flutter/foundation.dart';

const int maxSharedItems = 30;
const int maxSharedChars = 8000;

class SharedItem {
  final String? text;
  final String? path;
  final String name;

  const SharedItem.text(String this.text) : path = null, name = '';
  const SharedItem.file(String this.path, this.name) : text = null;

  bool get isFile => path != null;
}

List<SharedItem> filterShared({String? text, Iterable<({String path, String? name})> files = const [], bool Function(String path)? exists}) {
  final check = exists ?? (c) => File(c).existsSync();
  final items = <SharedItem>[];
  var t = (text ?? '').trim();
  final slots = maxSharedItems - (t.isNotEmpty ? 1 : 0);
  for (final f in files) {
    if (items.length >= slots) break;
    final p = f.path.startsWith('file://') ? Uri.parse(f.path).toFilePath() : f.path;
    if (p.isEmpty || !check(p)) continue;
    final raw = (f.name ?? '').trim();
    final n = raw.isNotEmpty ? raw : p.split(RegExp(r'[\\/]')).last;
    items.add(SharedItem.file(p, _safeName(n)));
  }
  if (t.isNotEmpty) {
    if (t.length > maxSharedChars) t = t.substring(0, maxSharedChars);
    items.insert(0, SharedItem.text(t));
  }
  return items;
}

String _safeName(String name) {
  final s = name.replaceAll(RegExp(r'[\\/\u0000-\u001f]'), '_').trim();
  if (s.isEmpty || s == '.' || s == '..') return 'file';
  return s.length > 120 ? s.substring(s.length - 120) : s;
}

class PendingShare {
  PendingShare._();
  static final PendingShare instance = PendingShare._();

  final ValueNotifier<List<SharedItem>> waiting = ValueNotifier(const []);
  final ValueNotifier<int> deliveries = ValueNotifier(0);

  String? _chat;
  List<SharedItem> _forChat = const [];

  void receive(List<SharedItem> items) {
    if (items.isEmpty) return;
    waiting.value = List.unmodifiable(items);
  }

  void pickChat(String chatId) {
    _chat = chatId;
    _forChat = waiting.value;
    waiting.value = const [];
    deliveries.value++;
  }

  List<SharedItem> consumeFor(String chatId) {
    if (_chat != chatId) return const [];
    final r = _forChat;
    _chat = null;
    _forChat = const [];
    return r;
  }

  void discard() {
    waiting.value = const [];
    _chat = null;
    _forChat = const [];
  }

  @visibleForTesting
  bool get hasPickedChat => _chat != null;
}
