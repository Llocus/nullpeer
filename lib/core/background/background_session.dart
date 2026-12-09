import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/calls/providers/call_providers.dart';
import '../../features/calls/providers/group_call_providers.dart';
import '../../features/chat/providers/chat_providers.dart';

final backgroundSessionProvider = Provider<void>((ref) {
  ref.watch(chatControllerProvider.select((chat) => chat.connected));
  ref.watch(callControllerProvider.select((call) => call?.id));
  ref.watch(groupCallControllerProvider.select((call) => call?.id));
});
