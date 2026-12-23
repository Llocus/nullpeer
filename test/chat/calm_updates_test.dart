import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/chat/models/contact.dart';
import 'package:nullpeer/features/chat/models/friend.dart';
import 'package:nullpeer/features/chat/models/presence.dart';
import 'package:nullpeer/features/chat/widgets/live_stickers.dart';
import 'package:nullpeer/features/chat/widgets/sticker_beat.dart';
import 'package:nullpeer/features/profile/profile.dart';

void main() {
  test('a contact only differs when something shown about it changed', () {
    const friend = Friend(id: 'a', handle: 'ana');
    const profile = Profile(displayName: 'Ana');
    Contact contact(PresenceStatus presence) => Contact(friend: friend, profile: profile, presence: presence);
    expect(contact(PresenceStatus.online), contact(PresenceStatus.online));
    expect(contact(PresenceStatus.online).hashCode, contact(PresenceStatus.online).hashCode);
    expect(contact(PresenceStatus.online), isNot(contact(PresenceStatus.offline)));
  });

  testWidgets('stickers share one calm beat that stops off screen and in the background', (tester) async {
    Widget page({required bool visible}) => MaterialApp(
      home: TickerMode(
        enabled: visible,
        child: const Row(
          children: [
            LiveStickerArt(look: LiveLook(), caption: 'oi', size: 80),
            LiveStickerArt(look: LiveLook(), caption: 'tchau', size: 80),
          ],
        ),
      ),
    );
    await tester.pumpWidget(page(visible: true));
    final beat = StickerBeat.shared;
    var beats = 0;
    void count() => beats++;
    expect(beat.running, isTrue);
    beat.addListener(count);
    await tester.pump(const Duration(seconds: 1));
    beat.removeListener(count);
    expect(beats, inInclusiveRange(29, 31));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(beat.running, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(beat.running, isTrue);

    await tester.pumpWidget(page(visible: false));
    expect(beat.running, isFalse);
    await tester.pumpWidget(page(visible: true));
    expect(beat.running, isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(beat.running, isFalse);
  });
}
