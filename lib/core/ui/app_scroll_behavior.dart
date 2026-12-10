import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) {
    final scrollbar = super.buildScrollbar(context, child, details);
    final controller = details.controller;
    if (axisDirectionToAxis(details.direction) != Axis.horizontal || controller == null) return scrollbar;
    return SidewaysScroll(controller: controller, reversed: axisDirectionIsReversed(details.direction), child: scrollbar);
  }
}

class SidewaysScroll extends StatelessWidget {
  const SidewaysScroll({super.key, required this.controller, required this.child, this.reversed = false});

  final ScrollController controller;
  final Widget child;
  final bool reversed;

  ScrollPosition? get _position => controller.hasClients && controller.positions.length == 1 ? controller.position : null;

  void _moveBy(double delta) {
    final position = _position;
    if (position == null) return;
    position.jumpTo((position.pixels + (reversed ? -delta : delta)).clamp(position.minScrollExtent, position.maxScrollExtent));
  }

  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final delta = event.scrollDelta;
    if (delta.dy == 0 || delta.dx != 0) return;
    final position = _position;
    if (position == null || position.maxScrollExtent <= position.minScrollExtent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) => _moveBy(delta.dy));
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerSignal: _wheel,
    child: GestureDetector(supportedDevices: const {PointerDeviceKind.mouse}, onHorizontalDragUpdate: (details) => _moveBy(-details.delta.dx), child: child),
  );
}
