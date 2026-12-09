import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_avatar.dart';
import '../../../core/ui/header_actions.dart';
import '../../chat/models/contact.dart';
import '../../chat/providers/chat_providers.dart';
import '../../profile/profile_service.dart';
import '../models/group_state.dart';

Future<String?> pickGroupPhoto() async {
  final file = await ImagePicker().pickImage(source: ImageSource.gallery);
  if (file == null) return null;
  final encoded = ProfileService.encodeAvatar(await file.readAsBytes());
  if (encoded == null || encoded.length > GroupState.maxPhotoLength) return '';
  return encoded;
}

Future<void> showCreateGroupSheet(BuildContext context, {required ValueChanged<String> onOpen}) => showModalBottomSheet<void>(
  context: context,
  backgroundColor: AppColors.surfaceElevated,
  isScrollControlled: true,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
  builder: (_) => _CreateGroupSheet(onOpen: onOpen),
);

Future<Set<String>?> showFriendPicker(BuildContext context, {required String title, Set<String> exclude = const {}, int limit = GroupState.maxMembers}) =>
    showModalBottomSheet<Set<String>>(
      context: context,
      backgroundColor: AppColors.surfaceElevated,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (_) => _FriendPicker(title: title, exclude: exclude, limit: limit),
    );

class _FriendList extends StatelessWidget {
  const _FriendList({required this.contacts, required this.selected, required this.onToggle, this.controller});

  final List<Contact> contacts;
  final Set<String> selected;
  final ValueChanged<String> onToggle;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    if (contacts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            tx(en: 'No friends to add', pt: 'Nenhum amigo para adicionar', es: 'No hay amigos para agregar'),
            style: const TextStyle(color: AppColors.textMuted, fontSize: 14),
          ),
        ),
      );
    }
    return ListView.builder(
      controller: controller,
      itemCount: contacts.length,
      itemBuilder: (context, index) {
        final contact = contacts[index];
        final checked = selected.contains(contact.id);
        return CheckboxListTile(
          key: ValueKey('group_pick_${contact.id}'),
          value: checked,
          onChanged: (_) => onToggle(contact.id),
          activeColor: AppColors.neonCyan,
          controlAffinity: ListTileControlAffinity.trailing,
          secondary: AppAvatar(photo: contact.photo, name: contact.name, radius: 18),
          title: Text(
            contact.name,
            style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
          ),
        );
      },
    );
  }
}

class _FriendPicker extends ConsumerStatefulWidget {
  const _FriendPicker({required this.title, required this.exclude, required this.limit});

  final String title;
  final Set<String> exclude;
  final int limit;

  @override
  ConsumerState<_FriendPicker> createState() => _FriendPickerState();
}

class _FriendPickerState extends ConsumerState<_FriendPicker> {
  final _search = TextEditingController();
  final _selected = <String>{};
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toggle(String id) => setState(() {
    if (!_selected.remove(id) && _selected.length < widget.limit) _selected.add(id);
  });

  @override
  Widget build(BuildContext context) {
    final contacts = ref.watch(contactsProvider).where((contact) => !widget.exclude.contains(contact.id) && contact.matches(_query)).toList();
    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scroll) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          children: [
            const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: SheetHandle()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
                    ),
                  ),
                  FilledButton(
                    key: const ValueKey('group_pick_done'),
                    onPressed: _selected.isEmpty ? null : () => Navigator.pop(context, Set.of(_selected)),
                    style: FilledButton.styleFrom(backgroundColor: AppColors.neonCyan, foregroundColor: Colors.black),
                    child: Text(tx(en: 'Add (${_selected.length})', pt: 'Adicionar (${_selected.length})', es: 'Agregar (${_selected.length})')),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: SearchBox(
                controller: _search,
                hint: tx(en: 'Search friends...', pt: 'Buscar amigos...', es: 'Buscar amigos...'),
                onChanged: (value) => setState(() => _query = value.trim()),
              ),
            ),
            const Divider(color: AppColors.border, height: 1),
            Expanded(
              child: _FriendList(contacts: contacts, selected: _selected, onToggle: _toggle, controller: scroll),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreateGroupSheet extends ConsumerStatefulWidget {
  const _CreateGroupSheet({required this.onOpen});

  final ValueChanged<String> onOpen;

  @override
  ConsumerState<_CreateGroupSheet> createState() => _CreateGroupSheetState();
}

class _CreateGroupSheetState extends ConsumerState<_CreateGroupSheet> {
  final _name = TextEditingController();
  final _search = TextEditingController();
  final _selected = <String>{};
  String _query = '';
  String _photo = '';
  String? _error;
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _search.dispose();
    super.dispose();
  }

  void _toggle(String id) => setState(() {
    if (!_selected.remove(id) && _selected.length < GroupState.maxMembers - 1) _selected.add(id);
  });

  Future<void> _pickPhoto() async {
    final photo = await pickGroupPhoto();
    if (photo == null || !mounted) return;
    setState(() {
      if (photo.isEmpty) {
        _error = tx(en: 'This image could not be used.', pt: 'Não foi possível usar esta imagem.', es: 'No se pudo usar esta imagen.');
      } else {
        _photo = photo;
        _error = null;
      }
    });
  }

  bool get _ready => GroupState.cleanName(_name.text).isNotEmpty && _selected.isNotEmpty && !_creating;

  Future<void> _create() async {
    setState(() {
      _creating = true;
      _error = null;
    });
    final group = await ref.read(chatControllerProvider.notifier).createGroup(_name.text, _selected, photo: _photo);
    if (!mounted) return;
    if (group == null) {
      setState(() {
        _creating = false;
        _error = tx(en: 'The group could not be created.', pt: 'Não foi possível criar o grupo.', es: 'No se pudo crear el grupo.');
      });
      return;
    }
    Navigator.pop(context);
    widget.onOpen(group.id);
  }

  @override
  Widget build(BuildContext context) {
    final contacts = ref.watch(contactsProvider).where((contact) => contact.matches(_query)).toList();
    final photo = _photo.isEmpty ? null : base64Decode(_photo);
    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scroll) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          children: [
            const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: SheetHandle()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tx(en: 'New group', pt: 'Novo grupo', es: 'Nuevo grupo'),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
                    ),
                  ),
                  FilledButton(
                    key: const ValueKey('group_create'),
                    onPressed: _ready ? _create : null,
                    style: FilledButton.styleFrom(backgroundColor: AppColors.neonCyan, foregroundColor: Colors.black),
                    child: _creating
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                        : Text(tx(en: 'Create', pt: 'Criar', es: 'Crear')),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Row(
                children: [
                  Tooltip(
                    message: tx(en: 'Group photo', pt: 'Foto do grupo', es: 'Foto del grupo'),
                    child: InkWell(
                      key: const ValueKey('group_photo'),
                      customBorder: const CircleBorder(),
                      onTap: _pickPhoto,
                      child: photo == null
                          ? const CircleAvatar(
                              radius: 26,
                              backgroundColor: AppColors.bubbleFriend,
                              child: Icon(Icons.add_a_photo_outlined, color: AppColors.neonCyan),
                            )
                          : AppAvatar(photo: photo, name: _name.text, radius: 26),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('group_name'),
                      controller: _name,
                      maxLength: GroupState.maxNameLength,
                      autofocus: true,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        labelText: tx(en: 'Group name', pt: 'Nome do grupo', es: 'Nombre del grupo'),
                        counterText: '',
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(error, style: const TextStyle(color: AppColors.neonRed, fontSize: 12)),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  tx(
                    en: 'Participants: ${_selected.length + 1} of ${GroupState.maxMembers}',
                    pt: 'Participantes: ${_selected.length + 1} de ${GroupState.maxMembers}',
                    es: 'Participantes: ${_selected.length + 1} de ${GroupState.maxMembers}',
                  ),
                  style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: SearchBox(
                controller: _search,
                hint: tx(en: 'Search friends...', pt: 'Buscar amigos...', es: 'Buscar amigos...'),
                onChanged: (value) => setState(() => _query = value.trim()),
              ),
            ),
            const Divider(color: AppColors.border, height: 1),
            Expanded(
              child: _FriendList(contacts: contacts, selected: _selected, onToggle: _toggle, controller: scroll),
            ),
          ],
        ),
      ),
    );
  }
}
