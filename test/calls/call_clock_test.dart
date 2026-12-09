import 'package:nullpeer/features/calls/widgets/active_call.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the call clock keeps counting by itself', (tester) async {
    final started = DateTime.now().millisecondsSinceEpoch;
    await tester.pumpWidget(
      MaterialApp(
        home: CallClock(startedAt: started, builder: (context, elapsed) => Text('${elapsed.inSeconds}')),
      ),
    );
    final first = int.parse(tester.widget<Text>(find.byType(Text)).data!);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2100)));
    await tester.pump(const Duration(seconds: 1));
    expect(int.parse(tester.widget<Text>(find.byType(Text)).data!), greaterThan(first));
  });
}
