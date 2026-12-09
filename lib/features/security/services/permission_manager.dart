import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/app_permission.dart';

enum PermissionOutcome { granted, denied, blocked }

abstract class PermissionManager {
  bool get applicable;
  Future<Map<AppPermission, bool>> status();
  Future<PermissionOutcome> request(AppPermission permission);
  Future<Map<AppPermission, bool>> requestMissing();
  Future<bool> anyPermanentlyDenied();
  Future<void> openSettings();
}

class RealPermissionManager implements PermissionManager {
  @override
  bool get applicable => !kIsWeb && Platform.isAndroid;

  @override
  Future<Map<AppPermission, bool>> status() async {
    final result = <AppPermission, bool>{};
    for (final p in AppPermission.values) {
      try {
        final s = await p.permission.status;
        result[p] = s.isGranted || s.isLimited || s.isProvisional;
      } catch (_) {
        result[p] = true;
      }
    }
    return result;
  }

  @override
  Future<Map<AppPermission, bool>> requestMissing() async {
    final current = await status();
    for (final p in AppPermission.values) {
      if (current[p] == true) continue;
      try {
        await p.permission.request();
      } catch (_) {}
    }
    return status();
  }

  @override
  Future<PermissionOutcome> request(AppPermission permission) async {
    final result = await permission.permission.request();
    if (result.isGranted || result.isLimited || result.isProvisional) return PermissionOutcome.granted;
    return result.isPermanentlyDenied || result.isRestricted ? PermissionOutcome.blocked : PermissionOutcome.denied;
  }

  @override
  Future<bool> anyPermanentlyDenied() async {
    for (final p in AppPermission.values) {
      try {
        if (await p.permission.isPermanentlyDenied) return true;
      } catch (_) {}
    }
    return false;
  }

  @override
  Future<void> openSettings() async {
    await openAppSettings();
  }
}

final permissionManagerProvider = Provider<PermissionManager>((ref) => RealPermissionManager());
