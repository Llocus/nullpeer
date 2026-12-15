import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/preferences/app_preferences.dart';
import '../../../core/preferences/preferences_provider.dart';
import '../../../core/theme.dart';
import '../../auth/providers/auth_providers.dart';
import '../../home/widgets/account_menus.dart';
import '../models/server.dart';
import '../services/server_node.dart';
import '../services/server_photo.dart';
import 'member_avatar.dart';

String fitNickname(String name) {
  var fitted = name.trim().characters;
  while (fitted.string.length > ServerMember.maxNickname) {
    fitted = fitted.skipLast(1);
  }
  return fitted.string.trim();
}

Future<String?> serverPhotoFrom(Uint8List? bytes) async => bytes == null ? '' : compute(encodeServerPhoto, bytes);

Future<void> syncServerProfile(ServerNode node, AppPreferences prefs, String userId, OwnIdentity own) async {
  final useName = prefs.serverUseAccountProfile(userId, node.serverId);
  final usePhoto = prefs.serverUseAccountPhoto(userId, node.serverId);
  if (!useName && !usePhoto) return;
  final name = useName ? fitNickname(own.name) : null;
  final photo = usePhoto ? await serverPhotoFrom(own.profile.photoBytes) : null;
  if (usePhoto && photo == null) return;
  await node.setProfile(nickname: name, photo: photo);
}

Future<void> showServerProfileEditor(BuildContext context, ServerNode node) => showDialog<void>(
  context: context,
  builder: (_) => _ServerProfileEditor(node: node),
);

class _ServerProfileEditor extends ConsumerStatefulWidget {
  const _ServerProfileEditor({required this.node});

  final ServerNode node;

  @override
  ConsumerState<_ServerProfileEditor> createState() => _ServerProfileEditorState();
}

class _ServerProfileEditorState extends ConsumerState<_ServerProfileEditor> {
  late final TextEditingController _name;
  late bool _accountName;
  late bool _accountPhoto;
  late String _photo;
  bool _busy = false;
  String? _error;

  String get _userId => ref.read(authControllerProvider).session?.userId ?? '';

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(appPreferencesProvider);
    _name = TextEditingController(text: widget.node.myNickname);
    _accountName = prefs.serverUseAccountProfile(_userId, widget.node.serverId);
    _accountPhoto = prefs.serverUseAccountPhoto(_userId, widget.node.serverId);
    _photo = widget.node.photoOf(widget.node.myId);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null || !mounted) return;
    setState(() => _busy = true);
    final encoded = await serverPhotoFrom(await file.readAsBytes());
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (encoded == null || encoded.isEmpty) {
        _error = tx(en: 'This image could not be used.', pt: 'Não foi possível usar esta imagem.', es: 'No se pudo usar esta imagen.');
      } else {
        _photo = encoded;
        _accountPhoto = false;
        _error = null;
      }
    });
  }

  Future<void> _save() async {
    final own = ref.read(ownIdentityProvider);
    final prefs = ref.read(appPreferencesProvider);
    setState(() => _busy = true);
    final name = _accountName ? fitNickname(own.name) : _name.text.trim();
    final photo = _accountPhoto ? await serverPhotoFrom(own.profile.photoBytes) : _photo;
    await prefs.setServerUseAccountProfile(_userId, widget.node.serverId, _accountName);
    await prefs.setServerUseAccountPhoto(_userId, widget.node.serverId, _accountPhoto);
    await widget.node.setProfile(nickname: name, photo: photo ?? _photo);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final own = ref.watch(ownIdentityProvider);
    final preview = _accountPhoto ? own.profile.photoBytes : photoFrom(_photo);
    final previewName = _accountName ? own.name : _name.text;
    return AlertDialog(
      key: const ValueKey('server_profile_editor'),
      backgroundColor: AppColors.dialogBackground,
      title: Text(tx(en: 'Your profile in this server', pt: 'Seu perfil neste servidor', es: 'Tu perfil en este servidor')),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: MemberAvatar(userId: widget.node.myId, name: previewName.isEmpty ? '#' : previewName, size: 80, photo: preview),
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                children: [
                  TextButton.icon(
                    key: const ValueKey('server_profile_pick_photo'),
                    onPressed: _busy ? null : _pick,
                    icon: const Icon(Icons.photo_outlined, size: 18),
                    label: Text(tx(en: 'Choose photo', pt: 'Escolher foto', es: 'Elegir foto')),
                  ),
                  if (!_accountPhoto && _photo.isNotEmpty)
                    TextButton.icon(
                      key: const ValueKey('server_profile_remove_photo'),
                      onPressed: _busy ? null : () => setState(() => _photo = ''),
                      icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.neonRed),
                      label: Text(
                        tx(en: 'Remove photo', pt: 'Remover foto', es: 'Quitar foto'),
                        style: const TextStyle(color: AppColors.neonRed),
                      ),
                    ),
                ],
              ),
              CheckboxListTile(
                key: const ValueKey('server_profile_account_photo'),
                contentPadding: EdgeInsets.zero,
                value: _accountPhoto,
                onChanged: _busy ? null : (value) => setState(() => _accountPhoto = value ?? false),
                title: Text(tx(en: 'Use my account photo', pt: 'Usar a foto da conta', es: 'Usar la foto de la cuenta')),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('server_profile_name'),
                controller: _name,
                enabled: !_accountName && !_busy,
                maxLength: ServerMember.maxNickname,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: tx(en: 'Name in this server', pt: 'Nome neste servidor', es: 'Nombre en este servidor'),
                  helperText: tx(en: 'Empty shows a random code.', pt: 'Vazio mostra um código aleatório.', es: 'Vacío muestra un código aleatorio.'),
                ),
              ),
              CheckboxListTile(
                key: const ValueKey('server_profile_account_name'),
                contentPadding: EdgeInsets.zero,
                value: _accountName,
                onChanged: _busy ? null : (value) => setState(() => _accountName = value ?? false),
                title: Text(tx(en: 'Use my account name', pt: 'Usar o nome da conta', es: 'Usar el nombre de la cuenta')),
                subtitle: Text(own.name, style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error!, style: const TextStyle(color: AppColors.neonRed)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
        ),
        FilledButton(
          key: const ValueKey('server_profile_save'),
          onPressed: _busy ? null : _save,
          child: Text(tx(en: 'Save', pt: 'Salvar', es: 'Guardar')),
        ),
      ],
    );
  }
}
