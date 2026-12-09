import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppLanguage { auto, portuguese, english, spanish }

class I18n extends ChangeNotifier {
  I18n._();

  static final I18n instance = I18n._();
  static const _preferenceKey = 'nullpeer.language';
  static const supportedLocales = [Locale('en'), Locale('pt', 'BR'), Locale('es')];

  AppLanguage _preference = AppLanguage.auto;

  AppLanguage get preference => _preference;

  String get current => switch (_preference) {
    AppLanguage.portuguese => 'pt',
    AppLanguage.english => 'en',
    AppLanguage.spanish => 'es',
    AppLanguage.auto => detectSystemLanguage(),
  };

  Locale get locale => switch (current) {
    'pt' => const Locale('pt', 'BR'),
    'es' => const Locale('es'),
    _ => const Locale('en'),
  };

  Future<void> load() async {
    final stored = (await SharedPreferences.getInstance()).getString(_preferenceKey);
    final language = AppLanguage.values.asNameMap()[stored];
    if (language != null && language != _preference) {
      _preference = language;
      notifyListeners();
    }
  }

  Future<void> setPreference(AppLanguage language) async {
    if (language == _preference) return;
    _preference = language;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setString(_preferenceKey, language.name);
  }

  static String detectSystemLanguage([Locale? locale]) => switch ((locale ?? PlatformDispatcher.instance.locale).languageCode.toLowerCase()) {
    'pt' => 'pt',
    'es' => 'es',
    _ => 'en',
  };
}

String tx({required String en, required String pt, required String es}) => switch (I18n.instance.current) {
  'pt' => pt,
  'es' => es,
  _ => en,
};

typedef _Text = ({String en, String pt, String es});

const Map<String, _Text> _errors = {
  'ERR_2FA_ALREADY_ACTIVE': (
    en: 'Two-step verification is already on',
    pt: 'A verificação em duas etapas já está ativa',
    es: 'La verificación en dos pasos ya está activa',
  ),
  'ERR_2FA_INVALID': (en: 'Invalid verification code', pt: 'Código de verificação inválido', es: 'Código de verificación inválido'),
  'ERR_2FA_NOT_ACTIVE': (
    en: 'Two-step verification is off',
    pt: 'A verificação em duas etapas está desativada',
    es: 'La verificación en dos pasos está desactivada',
  ),
  'ERR_2FA_NOT_CONFIGURED': (en: 'Start the setup again', pt: 'Inicie a configuração novamente', es: 'Inicia la configuración de nuevo'),
  'ERR_2FA_REQUIRED': (
    en: 'Two-step verification code required',
    pt: 'Código de verificação em duas etapas necessário',
    es: 'Se requiere el código de verificación en dos pasos',
  ),
  'ERR_ACCOUNT_RESTRICTED': (
    en: 'Your account is temporarily restricted',
    pt: 'Sua conta está temporariamente restrita',
    es: 'Tu cuenta está restringida temporalmente',
  ),
  'ERR_ACCOUNT_TEMPORARILY_LOCKED': (
    en: 'Too many attempts. Try again in 10 minutes.',
    pt: 'Muitas tentativas. Tente novamente em 10 minutos.',
    es: 'Demasiados intentos. Inténtalo de nuevo en 10 minutos.',
  ),
  'ERR_CANNOT_ADD_SELF': (en: 'You cannot add yourself', pt: 'Você não pode se adicionar', es: 'No puedes añadirte a ti mismo'),
  'ERR_CANNOT_BLOCK_SELF': (en: 'You cannot block yourself', pt: 'Você não pode se bloquear', es: 'No puedes bloquearte a ti mismo'),
  'ERR_CONNECTION_EXISTS': (en: 'You are already friends', pt: 'Vocês já são amigos', es: 'Ya son amigos'),
  'ERR_DEVICE_CONFLICT': (
    en: 'This device is linked to another account',
    pt: 'Este dispositivo está ligado a outra conta',
    es: 'Este dispositivo está vinculado a otra cuenta',
  ),
  'ERR_DEVICE_LIMIT_REACHED': (
    en: 'Device limit reached. Remove a device first.',
    pt: 'Limite de dispositivos atingido. Remova um dispositivo antes.',
    es: 'Límite de dispositivos alcanzado. Elimina uno primero.',
  ),
  'ERR_DEVICE_NOT_FOUND': (en: 'Device not found', pt: 'Dispositivo não encontrado', es: 'Dispositivo no encontrado'),
  'ERR_DEVICE_REVOKED': (en: 'This device was signed out', pt: 'Este dispositivo foi desconectado', es: 'Este dispositivo fue desconectado'),
  'ERR_EMAIL_SEND_FAILED': (
    en: 'Failed to send email. Try again.',
    pt: 'Falha ao enviar o e-mail. Tente novamente.',
    es: 'Error al enviar el correo. Inténtalo de nuevo.',
  ),
  'ERR_EMAIL_IN_USE': (
    en: 'This email is already in use by another account',
    pt: 'Este e-mail já está em uso por outra conta',
    es: 'Este correo ya está en uso por otra cuenta',
  ),
  'ERR_EMAIL_UNAVAILABLE': (
    en: 'Email is not available on this server',
    pt: 'E-mail indisponível neste servidor',
    es: 'El correo no está disponible en este servidor',
  ),
  'ERR_FORBIDDEN': (en: 'Access denied', pt: 'Acesso negado', es: 'Acceso denegado'),
  'ERR_INTERNAL': (en: 'Server error. Try again.', pt: 'Erro no servidor. Tente novamente.', es: 'Error del servidor. Inténtalo de nuevo.'),
  'ERR_INVALID_ACTION': (en: 'Invalid action', pt: 'Ação inválida', es: 'Acción inválida'),
  'ERR_INVALID_CREDENTIALS': (en: 'Invalid ID or access key', pt: 'ID ou chave de acesso inválida', es: 'ID o clave de acceso inválida'),
  'ERR_INVALID_DEVICE_SIGNATURE': (
    en: 'Device key could not be verified',
    pt: 'A chave do dispositivo não pôde ser verificada',
    es: 'No se pudo verificar la clave del dispositivo',
  ),
  'ERR_INVALID_EMAIL': (en: 'Invalid email', pt: 'E-mail inválido', es: 'Correo inválido'),
  'ERR_INVALID_OTP': (en: 'Invalid verification code', pt: 'Código de verificação inválido', es: 'Código de verificación inválido'),
  'ERR_OTP_INVALID': (en: 'Invalid verification code', pt: 'Código de verificação inválido', es: 'Código de verificación inválido'),
  'ERR_INVALID_PAYLOAD': (en: 'Invalid data', pt: 'Dados inválidos', es: 'Datos inválidos'),
  'ERR_INVALID_RECOVERY_CODE': (en: 'Invalid recovery code', pt: 'Código de recuperação inválido', es: 'Código de recuperación inválido'),
  'ERR_INVALID_USERNAME': (en: 'Invalid username', pt: 'Nome de usuário inválido', es: 'Nombre de usuario inválido'),
  'ERR_INVITE_EXISTS': (en: 'Invite already exists', pt: 'O convite já existe', es: 'La invitación ya existe'),
  'ERR_INVITE_INVALID': (en: 'Invalid or expired invite', pt: 'Convite inválido ou expirado', es: 'Invitación inválida o vencida'),
  'ERR_INVITE_NOT_FOUND': (en: 'Invite not found', pt: 'Convite não encontrado', es: 'Invitación no encontrada'),
  'ERR_MISSING_FIELDS': (en: 'Fill in all required fields', pt: 'Preencha todos os campos obrigatórios', es: 'Completa todos los campos obligatorios'),
  'ERR_NETWORK': (en: 'Network error. Check your connection.', pt: 'Erro de rede. Verifique sua conexão.', es: 'Error de red. Verifica tu conexión.'),
  'ERR_NOT_BLOCKED': (en: 'User is not blocked', pt: 'O usuário não está bloqueado', es: 'El usuario no está bloqueado'),
  'ERR_NOTE_TOO_LONG': (en: 'Note too long', pt: 'Nota muito longa', es: 'Nota demasiado larga'),
  'ERR_NOT_FOUND': (en: 'Not found', pt: 'Não encontrado', es: 'No encontrado'),
  'ERR_NOT_RESTRICTED': (en: 'Your account is not restricted', pt: 'Sua conta não está restrita', es: 'Tu cuenta no está restringida'),
  'ERR_OTP_COOLDOWN': (
    en: 'Wait a minute before requesting a new code',
    pt: 'Aguarde um minuto antes de pedir um novo código',
    es: 'Espera un minuto antes de pedir un nuevo código',
  ),
  'ERR_OTP_REQUIRED': (en: 'Verification code required', pt: 'Código de verificação necessário', es: 'Se requiere el código de verificación'),
  'ERR_OWNER_CANNOT_LEAVE': (
    en: 'The owner cannot leave. Delete the server instead.',
    pt: 'O dono não pode sair. Apague o servidor.',
    es: 'El propietario no puede salir. Elimina el servidor.',
  ),
  'ERR_PAYLOAD_TOO_LARGE': (en: 'Content too large', pt: 'Conteúdo grande demais', es: 'Contenido demasiado grande'),
  'ERR_PROFILE_NOT_ENCRYPTED': (
    en: 'Profile data must be encrypted',
    pt: 'Os dados do perfil precisam estar criptografados',
    es: 'Los datos del perfil deben estar cifrados',
  ),
  'ERR_REQUEST_EXISTS': (en: 'Request already sent', pt: 'Pedido já enviado', es: 'Solicitud ya enviada'),
  'ERR_REQUEST_LIMIT': (en: 'Daily request limit reached', pt: 'Limite diário de pedidos atingido', es: 'Límite diario de solicitudes alcanzado'),
  'ERR_REQUEST_NOT_FOUND': (en: 'Request not found', pt: 'Pedido não encontrado', es: 'Solicitud no encontrada'),
  'ERR_SAVED_NOTES_LIMIT': (en: 'Saved notes limit reached', pt: 'Limite de notas salvas atingido', es: 'Límite de notas guardadas alcanzado'),
  'ERR_SERVER_NOT_FOUND': (en: 'Server not found', pt: 'Servidor não encontrado', es: 'Servidor no encontrado'),
  'ERR_SERVICE_UNAVAILABLE': (
    en: 'Service unavailable. Try again soon.',
    pt: 'Serviço indisponível. Tente em breve.',
    es: 'Servicio no disponible. Inténtalo pronto.',
  ),
  'ERR_SESSION_EXPIRED': (en: 'Session expired. Sign in again.', pt: 'Sessão expirada. Entre novamente.', es: 'Sesión vencida. Inicia sesión de nuevo.'),
  'ERR_SESSION_NOT_FOUND': (en: 'Session not found', pt: 'Sessão não encontrada', es: 'Sesión no encontrada'),
  'ERR_TIMEOUT': (en: 'The server took too long to respond', pt: 'O servidor demorou demais para responder', es: 'El servidor tardó demasiado en responder'),
  'ERR_TOO_MANY_REQUESTS': (en: 'Too many requests. Slow down.', pt: 'Muitas requisições. Vá mais devagar.', es: 'Demasiadas solicitudes. Ve más despacio.'),
  'ERR_TOO_MANY_SERVERS': (en: 'You own too many servers', pt: 'Você é dono de servidores demais', es: 'Eres propietario de demasiados servidores'),
  'ERR_UNAUTHORIZED': (en: 'Session expired. Sign in again.', pt: 'Sessão expirada. Entre novamente.', es: 'Sesión vencida. Inicia sesión de nuevo.'),
  'ERR_UNAUTHORIZED_RESET': (
    en: 'Could not authorize the reset',
    pt: 'Não foi possível autorizar a redefinição',
    es: 'No se pudo autorizar el restablecimiento',
  ),
  'ERR_UNKNOWN': (en: 'Something went wrong. Try again.', pt: 'Algo deu errado. Tente novamente.', es: 'Algo salió mal. Inténtalo de nuevo.'),
  'ERR_KEYRING_LOCKED': (
    en: 'The system key store (KWallet or GNOME Keyring) is locked. Unlock it and try again.',
    pt: 'O cofre de chaves do sistema (KWallet ou GNOME Keyring) está bloqueado. Desbloqueie e tente novamente.',
    es: 'El almacén de claves del sistema (KWallet o GNOME Keyring) está bloqueado. Desbloquéalo e inténtalo de nuevo.',
  ),
  'ERR_UPDATE_ARCHIVE_INVALID': (en: 'The update package is invalid', pt: 'O pacote de atualização é inválido', es: 'El paquete de actualización no es válido'),
  'ERR_UPDATE_DOWNLOAD': (en: 'Could not download the update', pt: 'Não foi possível baixar a atualização', es: 'No se pudo descargar la actualización'),
  'ERR_UPDATE_INTEGRITY': (
    en: 'The update failed the integrity check',
    pt: 'A atualização falhou na verificação de integridade',
    es: 'La actualización no pasó la verificación de integridad',
  ),
  'ERR_UPDATE_LOCATION_READ_ONLY': (
    en: 'The app folder is read-only. Install the update manually.',
    pt: 'A pasta do app é somente leitura. Instale a atualização manualmente.',
    es: 'La carpeta de la app es de solo lectura. Instala la actualización manualmente.',
  ),
  'ERR_UPDATE_PERMISSION_REQUIRED': (
    en: 'Allow NullPeer to install apps, then tap update again',
    pt: 'Permita que o NullPeer instale apps e toque em atualizar novamente',
    es: 'Permite que NullPeer instale apps y vuelve a tocar actualizar',
  ),
  'ERR_UPDATE_SIGNATURE': (
    en: 'The update signature is invalid',
    pt: 'A assinatura da atualização é inválida',
    es: 'La firma de la actualización no es válida',
  ),
  'ERR_UPDATE_SIZE_MISMATCH': (
    en: 'The update size does not match',
    pt: 'O tamanho da atualização não confere',
    es: 'El tamaño de la actualización no coincide',
  ),
  'ERR_UPDATE_UNSUPPORTED': (
    en: 'Updates are not supported on this platform',
    pt: 'Atualizações não são suportadas nesta plataforma',
    es: 'Las actualizaciones no son compatibles en esta plataforma',
  ),
  'ERR_USER_BLOCKED_BY_YOU': (en: 'You blocked this user', pt: 'Você bloqueou este usuário', es: 'Bloqueaste a este usuario'),
  'ERR_USERNAME_COOLDOWN': (
    en: 'Wait before changing your unique name again',
    pt: 'Aguarde antes de trocar o nome único de novo',
    es: 'Espera antes de cambiar tu nombre único otra vez',
  ),
  'ERR_USERNAME_INVALID': (en: 'Invalid unique name', pt: 'Nome único inválido', es: 'Nombre único inválido'),
  'ERR_USERNAME_RESERVED': (en: 'This name is reserved', pt: 'Este nome é reservado', es: 'Este nombre está reservado'),
  'ERR_USERNAME_TAKEN': (en: 'This name is already taken', pt: 'Este nome já está em uso', es: 'Este nombre ya está en uso'),
  'ERR_USER_NOT_FOUND': (en: 'User not found', pt: 'Usuário não encontrado', es: 'Usuario no encontrado'),
};

String txError(String code) {
  final entry = _errors[code] ?? _errors['ERR_UNKNOWN']!;
  return tx(en: entry.en, pt: entry.pt, es: entry.es);
}

bool hasErrorTranslation(String code) => _errors.containsKey(code);
