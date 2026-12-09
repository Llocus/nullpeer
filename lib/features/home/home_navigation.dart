import 'package:flutter_riverpod/flutter_riverpod.dart';

class ChatNavigation extends Notifier<String?> {
  @override
  String? build() => null;

  void open(String peerId) => state = peerId;

  void consumed() => state = null;
}

final chatNavigationProvider = NotifierProvider<ChatNavigation, String?>(ChatNavigation.new);
