import 'dart:async';

import 'package:flutter/widgets.dart';

class StickerBeat extends ChangeNotifier with WidgetsBindingObserver {
  StickerBeat._();

  static final shared = StickerBeat._();
  static const step = Duration(milliseconds: 33);

  Timer? _timer;
  int _elapsed = 0;

  int get elapsed => _elapsed;

  bool get running => _timer != null;

  @override
  void addListener(VoidCallback listener) {
    if (!hasListeners) WidgetsBinding.instance.addObserver(this);
    super.addListener(listener);
    _sync();
  }

  @override
  void removeListener(VoidCallback listener) {
    final had = hasListeners;
    super.removeListener(listener);
    if (had && !hasListeners) WidgetsBinding.instance.removeObserver(this);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _sync(state);

  void _sync([AppLifecycleState? changed]) {
    final state = changed ?? WidgetsBinding.instance.lifecycleState;
    final onScreen = state == null || state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    if (hasListeners && onScreen) {
      _timer ??= Timer.periodic(step, (_) {
        _elapsed += step.inMilliseconds;
        notifyListeners();
      });
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }
}

mixin StickerMotion<T extends StatefulWidget> on State<T> {
  final phase = ValueNotifier<double>(0);
  bool _moving = false;
  int _origin = 0;

  Duration get cycle;

  double get still => 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final calm = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final move = !calm && TickerMode.valuesOf(context).enabled;
    if (calm) phase.value = still;
    if (move == _moving) return;
    _moving = move;
    if (move) {
      _origin = StickerBeat.shared.elapsed - (phase.value * cycle.inMilliseconds).round();
      StickerBeat.shared.addListener(_advance);
    } else {
      StickerBeat.shared.removeListener(_advance);
    }
  }

  void _advance() => phase.value = (StickerBeat.shared.elapsed - _origin) % cycle.inMilliseconds / cycle.inMilliseconds;

  @override
  void dispose() {
    if (_moving) StickerBeat.shared.removeListener(_advance);
    phase.dispose();
    super.dispose();
  }
}
