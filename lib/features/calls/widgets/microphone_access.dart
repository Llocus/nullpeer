import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../security/models/app_permission.dart';
import '../../security/services/permission_manager.dart';

String get _unavailable => tx(
  en: 'Could not open the microphone. Check that one is connected and not in use by another app.',
  pt: 'Não foi possível abrir o microfone. Verifique se há um conectado e se outro app não está usando.',
  es: 'No se pudo abrir el micrófono. Revisa que haya uno conectado y que otra app no lo esté usando.',
);

Future<bool> startWithMicrophone(BuildContext context, WidgetRef ref, Future<bool> Function() start, {required bool Function() microphoneFailed}) async {
  final messenger = ScaffoldMessenger.of(context);
  if (await start()) return true;
  if (!microphoneFailed() || !context.mounted || !await regainMicrophone(context, ref)) return false;
  if (await start()) return true;
  if (microphoneFailed()) messenger.showSnackBar(SnackBar(content: Text(_unavailable), backgroundColor: AppColors.neonRed));
  return false;
}

Future<bool> regainMicrophone(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final permissions = ref.read(permissionManagerProvider);
  void tell(String text, {SnackBarAction? action}) => messenger.showSnackBar(SnackBar(content: Text(text), backgroundColor: AppColors.neonRed, action: action));
  if (!permissions.applicable) {
    tell(_unavailable);
    return false;
  }
  final PermissionOutcome outcome;
  try {
    outcome = await permissions.request(AppPermission.microphone);
  } on Exception {
    return false;
  }
  switch (outcome) {
    case PermissionOutcome.granted:
      return true;
    case PermissionOutcome.denied:
      tell(
        tx(en: 'Calls need access to the microphone.', pt: 'As chamadas precisam de acesso ao microfone.', es: 'Las llamadas necesitan acceso al micrófono.'),
      );
    case PermissionOutcome.blocked:
      tell(
        tx(
          en: 'The microphone is blocked for NullPeer. Allow it in the app settings.',
          pt: 'O microfone está bloqueado para o NullPeer. Libere nas configurações do app.',
          es: 'El micrófono está bloqueado para NullPeer. Permítelo en los ajustes de la app.',
        ),
        action: SnackBarAction(
          label: tx(en: 'Open settings', pt: 'Abrir configurações', es: 'Abrir ajustes'),
          onPressed: permissions.openSettings,
        ),
      );
  }
  return false;
}
