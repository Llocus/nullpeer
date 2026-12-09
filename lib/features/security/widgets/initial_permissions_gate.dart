import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/preferences/preferences_provider.dart';
import '../screens/initial_permissions_screen.dart';
import '../services/permission_manager.dart';

class InitialPermissionsGate extends ConsumerStatefulWidget {
  const InitialPermissionsGate({super.key, required this.child, this.manager, this.alreadySeen, this.markAsSeen, this.onHideNotification});

  final Widget child;
  final PermissionManager? manager;
  final Future<bool> Function()? alreadySeen;
  final Future<void> Function()? markAsSeen;
  final Future<bool> Function()? onHideNotification;

  @override
  ConsumerState<InitialPermissionsGate> createState() => _InitialPermissionsGateState();
}

class _InitialPermissionsGateState extends ConsumerState<InitialPermissionsGate> {
  late final PermissionManager _manager = widget.manager ?? ref.read(permissionManagerProvider);
  late bool _decided = !_manager.applicable;
  bool _show = false;

  @override
  void initState() {
    super.initState();
    if (_manager.applicable) {
      _decide();
    }
  }

  Future<void> _decide() async {
    var show = false;
    final seen = await (widget.alreadySeen?.call() ?? Future.value(ref.read(appPreferencesProvider).initialPermissionsSeen));
    if (!seen) {
      final status = await _manager.status();
      show = status.values.any((granted) => !granted);
      if (!show) await _mark(shown: false);
    }
    if (mounted) {
      setState(() {
        _show = show;
        _decided = true;
      });
    }
  }

  Future<void> _mark({required bool shown}) async {
    final custom = widget.markAsSeen;
    if (custom != null) return custom();
    final preferences = ref.read(appPreferencesProvider);
    await preferences.setInitialPermissionsSeen(true);
    if (shown) await preferences.setCallPermissionsAskedAt(DateTime.now().millisecondsSinceEpoch);
  }

  Future<void> _finished() async {
    await _mark(shown: true);
    if (mounted) {
      setState(() => _show = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_decided) {
      return const Scaffold(body: SizedBox.expand());
    }
    if (_show) {
      return InitialPermissionsScreen(manager: _manager, onFinish: _finished, onHideNotification: widget.onHideNotification);
    }
    return widget.child;
  }
}
