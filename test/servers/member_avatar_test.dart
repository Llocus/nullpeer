import 'package:nullpeer/features/servers/widgets/member_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('someone speaking gets a green ring without the avatar changing size', (tester) async {
    Future<Size> show(bool speaking) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: MemberAvatar(userId: 'u1', name: 'Ana', size: 40, speaking: speaking),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.getSize(find.byType(MemberAvatar));
    }

    final quiet = await show(false);
    expect(find.byKey(const ValueKey('member_avatar_quiet')), findsOneWidget);
    final talking = await show(true);
    expect(find.byKey(const ValueKey('member_avatar_speaking')), findsOneWidget);
    final ring = tester.widget<AnimatedContainer>(find.byKey(const ValueKey('member_avatar_speaking'))).foregroundDecoration! as BoxDecoration;
    expect((ring.border! as Border).top.color, MemberAvatar.speakingColor);
    expect(talking, quiet);
  });
}
