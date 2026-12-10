import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/settings/widgets/themes_section.dart';

void main() {
  testWidgets('the color dialog takes a hex code and hands back that exact color', (tester) async {
    Color? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) =>
                TextButton(onPressed: () async => picked = await showRgbColorDialog(context, const Color(0xFF00E5FF)), child: const Text('open')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('rgb_dialog')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('rgb_hex')), '#7F3AC2');
    await tester.pump();
    expect(tester.widget<Slider>(find.byKey(const ValueKey('rgb_r'))).value, 0x7F);
    await tester.tap(find.byKey(const ValueKey('rgb_apply')));
    await tester.pumpAndSettle();
    expect(picked, const Color(0xFF7F3AC2));
  });

  testWidgets('the accent row ends with a button that opens the color dialog', (tester) async {
    Color? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ColorDots(selected: const Color(0xFF00E5FF), onSelected: (color) => chosen = color),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('theme_accent_custom')));
    await tester.pumpAndSettle();
    await tester.drag(find.byKey(const ValueKey('rgb_g')), const Offset(-400, 0));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('rgb_apply')));
    await tester.pumpAndSettle();
    expect(chosen, const Color(0xFF0000FF));
  });
}
