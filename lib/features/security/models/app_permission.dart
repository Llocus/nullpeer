import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/i18n/translations.dart';

enum AppPermission {
  microphone('microfone'),
  camera('camera'),
  notifications('notificacoes'),
  location('localizacao'),
  bluetooth('bluetooth');

  const AppPermission(this.keyName);
  final String keyName;

  Permission get permission => switch (this) {
    AppPermission.microphone => Permission.microphone,
    AppPermission.camera => Permission.camera,
    AppPermission.notifications => Permission.notification,
    AppPermission.location => Permission.locationWhenInUse,
    AppPermission.bluetooth => Permission.bluetoothConnect,
  };

  IconData get icon => switch (this) {
    AppPermission.microphone => Icons.mic_rounded,
    AppPermission.camera => Icons.videocam_rounded,
    AppPermission.notifications => Icons.notifications_rounded,
    AppPermission.location => Icons.location_on_rounded,
    AppPermission.bluetooth => Icons.bluetooth_audio_rounded,
  };

  String get title => switch (this) {
    AppPermission.microphone => tx(en: 'Microphone', pt: 'Microfone', es: 'Micrófono'),
    AppPermission.camera => tx(en: 'Camera', pt: 'Câmera', es: 'Cámara'),
    AppPermission.notifications => tx(en: 'Notifications', pt: 'Notificações', es: 'Notificaciones'),
    AppPermission.location => tx(en: 'Location', pt: 'Localização', es: 'Ubicación'),
    AppPermission.bluetooth => tx(en: 'Bluetooth headsets', pt: 'Fones Bluetooth', es: 'Auriculares Bluetooth'),
  };

  String get reason => switch (this) {
    AppPermission.microphone => tx(
      en: 'Calls, voice messages and voice channels.',
      pt: 'Ligações, mensagens de voz e canais de voz.',
      es: 'Llamadas, mensajes de voz y canales de voz.',
    ),
    AppPermission.camera => tx(
      en: 'Video calls, photos and videos in chats.',
      pt: 'Chamadas de vídeo, fotos e vídeos nas conversas.',
      es: 'Videollamadas, fotos y vídeos en las conversaciones.',
    ),
    AppPermission.notifications => tx(
      en: 'Alert you to messages and calls when the app is closed.',
      pt: 'Avisar de mensagens e ligações com o app fechado.',
      es: 'Avisar de mensajes y llamadas con la app cerrada.',
    ),
    AppPermission.location => tx(
      en: 'Only when you choose to share where you are.',
      pt: 'Só quando você escolhe compartilhar onde está.',
      es: 'Solo cuando eliges compartir dónde estás.',
    ),
    AppPermission.bluetooth => tx(
      en: 'Calls and voice messages through wireless headset.',
      pt: 'Ligações e mensagens de voz pelo fone sem fio.',
      es: 'Llamadas y mensajes de voz a través del auricular inalámbrico.',
    ),
  };
}
