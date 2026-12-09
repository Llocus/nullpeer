import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api_client.dart';
import '../../core/i18n/translations.dart';
import '../../core/theme.dart';
import '../../core/ui/app_ui.dart';
import 'profile.dart';
import 'profile_providers.dart';
import 'profile_service.dart';

Future<void> showEditProfileDialog(BuildContext context) => showDialog<void>(context: context, builder: (_) => const EditProfileDialog());

class EditProfileDialog extends ConsumerStatefulWidget {
  const EditProfileDialog({super.key});

  @override
  ConsumerState<EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends ConsumerState<EditProfileDialog> {
  late final Profile _initial = ref.read(ownProfileProvider);
  late final _name = TextEditingController(text: _initial.displayName);
  late final _note = TextEditingController(text: _initial.note);
  late String _photo = _initial.photo;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null) return;
    final encoded = ProfileService.encodeAvatar(await file.readAsBytes());
    if (!mounted) return;
    setState(() {
      if (encoded == null || encoded.length > Profile.maxPhotoLength) {
        _error = tx(en: 'This image could not be used.', pt: 'Não foi possível usar esta imagem.', es: 'No se pudo usar esta imagen.');
      } else {
        _photo = encoded;
        _error = null;
      }
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(ownProfileProvider.notifier).save(_initial.copyWith(displayName: _name.text.trim(), note: _note.text.trim(), photo: _photo));
      if (mounted) Navigator.pop(context);
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = txError(error.errorCode);
        });
      }
    }
  }

  static Widget _label(String text) => Text(
    text,
    style: const TextStyle(color: AppColors.textSecondary, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.5),
  );

  @override
  Widget build(BuildContext context) {
    final photo = Profile(photo: _photo).photoBytes;
    return AlertDialog(
      backgroundColor: AppColors.surfaceElevated,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppUi.cardRadius)),
      title: Row(
        children: [
          const Icon(Icons.edit, color: AppColors.cyanSecondary, size: 20),
          const SizedBox(width: 8),
          Text(
            tx(en: 'Edit profile', pt: 'Editar Perfil', es: 'Editar perfil'),
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
          ),
        ],
      ),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Column(
                  children: [
                    Stack(
                      children: [
                        _AvatarPreview(photo: photo),
                        Positioned(
                          bottom: 0,
                          right: 0,
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              key: const ValueKey('profile_photo_pick'),
                              borderRadius: BorderRadius.circular(20),
                              onTap: _pickPhoto,
                              child: Tooltip(
                                message: tx(en: 'Change photo', pt: 'Trocar a foto', es: 'Cambiar la foto'),
                                child: Container(
                                  padding: const EdgeInsets.all(7),
                                  decoration: const BoxDecoration(
                                    color: AppColors.cyanSecondary,
                                    shape: BoxShape.circle,
                                    boxShadow: [BoxShadow(color: Colors.black45, blurRadius: 4)],
                                  ),
                                  child: const Icon(Icons.camera_alt, size: 16, color: Colors.white),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (photo != null) ...[
                      const SizedBox(height: 8),
                      TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: AppColors.neonRed, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2)),
                        icon: const Icon(Icons.delete_outline, size: 15),
                        label: Text(
                          tx(en: 'Remove photo', pt: 'Remover foto', es: 'Quitar foto'),
                          style: const TextStyle(fontSize: 12),
                        ),
                        onPressed: () => setState(() => _photo = ''),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _label(tx(en: 'DISPLAY NAME', pt: 'NOME DE EXIBIÇÃO', es: 'NOMBRE A MOSTRAR')),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey('profile_name'),
                controller: _name,
                inputFormatters: [LengthLimitingTextInputFormatter(Profile.maxNameLength)],
                style: const TextStyle(color: Colors.white, fontSize: 14),
                decoration: AppUi.field(),
              ),
              const SizedBox(height: 16),
              _label(tx(en: 'STATUS NOTE', pt: 'RECADO', es: 'NOTA DE ESTADO')),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey('profile_note'),
                controller: _note,
                maxLines: 2,
                inputFormatters: [LengthLimitingTextInputFormatter(Profile.maxNoteLength)],
                style: const TextStyle(color: Colors.white, fontSize: 14),
                decoration: AppUi.field(
                  hint: tx(en: 'Say something about yourself...', pt: 'Diga algo sobre você...', es: 'Cuéntanos algo sobre ti...'),
                ),
              ),
              if (_error != null) ...[const SizedBox(height: 12), Text(_error!, style: const TextStyle(color: AppColors.neonRed, fontSize: 12))],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: Text(
            tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar'),
            style: const TextStyle(color: AppColors.textMuted),
          ),
        ),
        ElevatedButton(
          key: const ValueKey('profile_save'),
          onPressed: _saving ? null : _save,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.cyanSecondary,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppUi.radius)),
          ),
          child: _saving
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(tx(en: 'Save', pt: 'Salvar', es: 'Guardar')),
        ),
      ],
    );
  }
}

class _AvatarPreview extends StatelessWidget {
  const _AvatarPreview({required this.photo});

  final Uint8List? photo;

  @override
  Widget build(BuildContext context) {
    final bytes = photo;
    return Container(
      width: 88,
      height: 88,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.surfaceElevated,
        border: Border.all(color: AppColors.cyanSecondary.withValues(alpha: 0.8), width: 2.5),
      ),
      child: ClipOval(
        child: bytes == null
            ? const Center(child: Icon(Icons.person, size: 44, color: Colors.white54))
            : Image.memory(bytes, width: 88, height: 88, fit: BoxFit.cover, filterQuality: FilterQuality.high),
      ),
    );
  }
}
