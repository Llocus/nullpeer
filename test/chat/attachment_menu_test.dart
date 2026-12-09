import 'dart:async';

import 'package:nullpeer/features/chat/widgets/attachments.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the attachment menu stays above the button when the keyboard closes', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);
    final anchor = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const Spacer(),
              Builder(
                builder: (context) => IconButton(key: anchor, icon: const Icon(Icons.add), onPressed: () => unawaited(showAttachmentMenu(context, anchor))),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(anchor));
    await tester.pumpAndSettle();

    double gap() => tester.getTopLeft(find.byKey(anchor)).dy - tester.getBottomLeft(find.byKey(const ValueKey('attach_poll'))).dy;
    final before = gap();
    expect(tester.getTopLeft(find.byKey(anchor)).dy, lessThan(500));

    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(anchor)).dy, greaterThan(700));
    expect(gap(), closeTo(before, 1));
  });
}
