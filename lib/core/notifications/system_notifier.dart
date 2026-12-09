import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../i18n/translations.dart';

class NotificationActionOption {
  const NotificationActionOption({required this.id, required this.title, this.hasInput = false, this.inputLabel});

  final String id;
  final String title;
  final bool hasInput;
  final String? inputLabel;
}

class NotificationResponseAction {
  const NotificationResponseAction({required this.actionId, required this.payload, this.input});

  final String actionId;
  final String payload;
  final String? input;
}

abstract interface class AlertNotifier {
  Stream<String> get taps;
  Stream<NotificationResponseAction> get actions;
  Future<bool> requestPermission();
  Future<void> show(String key, {required String title, required String body, required bool sound, List<NotificationActionOption>? actions});
  Future<void> cancel(String key);
}

class SystemNotifier implements AlertNotifier {
  SystemNotifier({FlutterLocalNotificationsPlugin? plugin}) : _plugin = plugin ?? FlutterLocalNotificationsPlugin() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      const MethodChannel('nullpeer/notifications').setMethodCallHandler((call) async {
        final payload = call.arguments;
        if (call.method == 'tap' && payload is String && payload.isNotEmpty && !_taps.isClosed) _taps.add(payload);
      });
    }
  }

  final FlutterLocalNotificationsPlugin _plugin;
  final _taps = StreamController<String>.broadcast();
  final _actions = StreamController<NotificationResponseAction>.broadcast();
  Future<bool>? _ready;

  static const _soundChannel = 'nullpeer_messages';
  static const _silentChannel = 'nullpeer_messages_silent';

  @override
  Stream<String> get taps => _taps.stream;

  @override
  Stream<NotificationResponseAction> get actions => _actions.stream;

  static int idFor(String key) {
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(key)) {
      hash = ((hash ^ byte) * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }

  Future<bool> _initialize() => _ready ??= () async {
    try {
      const darwin = DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false);
      final ready = await _plugin.initialize(
        settings: InitializationSettings(
          android: const AndroidInitializationSettings('@drawable/ic_notification'),
          iOS: darwin,
          macOS: darwin,
          linux: LinuxInitializationSettings(
            defaultActionName: tx(en: 'Open', pt: 'Abrir', es: 'Abrir'),
          ),
          windows: const WindowsInitializationSettings(
            appName: 'NullPeer',
            appUserModelId: 'NullPeer.NullPeer.Desktop',
            guid: '6f0b6f9e-3c55-4d3e-9a37-2a43c9f2b1d4',
          ),
          web: const WebInitializationSettings(),
        ),
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload;
          final actionId = response.actionId;
          if (actionId != null && actionId.isNotEmpty) {
            if (payload != null && payload.isNotEmpty && !_actions.isClosed) {
              _actions.add(NotificationResponseAction(actionId: actionId, payload: payload, input: response.input));
            }
          } else {
            if (payload != null && payload.isNotEmpty && !_taps.isClosed) {
              _taps.add(payload);
            }
          }
        },
      );
      return ready ?? false;
    } on Exception {
      return false;
    }
  }();

  @override
  Future<bool> requestPermission() async {
    if (!await _initialize()) return false;
    if (kIsWeb) return await _plugin.resolvePlatformSpecificImplementation<WebFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission() ?? false;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android =>
        await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission() ?? false,
      TargetPlatform.iOS =>
        await _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.requestPermissions(alert: true, sound: true) ?? false,
      TargetPlatform.macOS =>
        await _plugin.resolvePlatformSpecificImplementation<MacOSFlutterLocalNotificationsPlugin>()?.requestPermissions(alert: true, sound: true) ?? false,
      _ => true,
    };
  }

  @override
  Future<void> show(String key, {required String title, required String body, required bool sound, List<NotificationActionOption>? actions}) async {
    if (!await _initialize()) return;
    final name = tx(en: 'NullPeer messages', pt: 'Mensagens NullPeer', es: 'Mensajes de NullPeer');
    final description = tx(en: 'Notifications for new messages', pt: 'Notificações de novas mensagens recebidas', es: 'Notificaciones de nuevos mensajes');
    try {
      await _plugin.show(
        id: idFor(key),
        title: title,
        body: body,
        payload: key,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            sound ? _soundChannel : _silentChannel,
            name,
            channelDescription: description,
            importance: Importance.high,
            priority: Priority.high,
            playSound: sound,
            category: AndroidNotificationCategory.message,
            groupKey: 'nullpeer.messages',
            actions: [
              if (actions != null)
                for (final action in actions)
                  AndroidNotificationAction(
                    action.id,
                    action.title,
                    cancelNotification: true,
                    showsUserInterface: true,
                    inputs: action.hasInput ? [AndroidNotificationActionInput(label: action.inputLabel ?? action.title)] : const [],
                  ),
            ],
          ),
          iOS: DarwinNotificationDetails(presentSound: sound, threadIdentifier: key),
          macOS: DarwinNotificationDetails(presentSound: sound, threadIdentifier: key),
          linux: LinuxNotificationDetails(suppressSound: !sound, category: LinuxNotificationCategory.imReceived),
        ),
      );
    } on Exception {
      return;
    }
  }

  @override
  Future<void> cancel(String key) async {
    if (!await _initialize()) return;
    try {
      await _plugin.cancel(id: idFor(key));
    } on Exception {
      return;
    }
  }
}
