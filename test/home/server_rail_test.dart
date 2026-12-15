import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/home/widgets/server_rail.dart';

void main() {
  Widget rail(int unread) => MaterialApp(
    home: Scaffold(
      body: ServerRail(servers: const [], selectedId: 'server', unreadDirect: unread, onDirectMessages: () {}, onServer: (_) {}, onAddServer: () {}),
    ),
  );

  testWidgets('the logo shows how many private messages are unread while a server is open', (tester) async {
    await tester.pumpWidget(rail(0));
    expect(find.byKey(const ValueKey('rail_direct_unread')), findsNothing);
    await tester.pumpWidget(rail(3));
    expect(find.descendant(of: find.byKey(const ValueKey('rail_direct_unread')), matching: find.text('3')), findsOneWidget);
    await tester.pumpWidget(rail(250));
    expect(find.text('99+'), findsOneWidget);
  });
}
