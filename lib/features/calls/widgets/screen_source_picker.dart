import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';

typedef ScreenChoice = ({DesktopCapturerSource source, bool audio, bool windowOnly});

enum WindowSound { window, everything, none }

bool get windowSoundChoosable => !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

class SystemWindowSource extends DesktopCapturerSource {
  static const sourceId = 'portal:window';

  @override
  String get id => sourceId;

  @override
  String get name => tx(en: 'Choose a window…', pt: 'Escolher uma janela…', es: 'Elegir una ventana…');

  @override
  Uint8List? get thumbnail => null;

  @override
  ThumbnailSize get thumbnailSize => ThumbnailSize(0, 0);

  @override
  SourceType get type => SourceType.Window;
}

Future<ScreenChoice?> pickScreenSource(BuildContext context, List<DesktopCapturerSource> sources, {bool offerAudio = false, bool? chooseWindowSound}) {
  return showDialog<ScreenChoice>(
    context: context,
    builder: (_) => ScreenSourcePicker(sources: sources, offerAudio: offerAudio, chooseWindowSound: chooseWindowSound ?? windowSoundChoosable),
  );
}

String screenSourceName(DesktopCapturerSource source, int index, int screens) {
  if (source.type == SourceType.Window) {
    final title = source.name.trim();
    return title.isEmpty ? tx(en: 'Untitled window', pt: 'Janela sem título', es: 'Ventana sin título') : title;
  }
  if (screens == 1) return tx(en: 'Entire screen', pt: 'Tela inteira', es: 'Pantalla completa');
  return tx(en: 'Screen ${index + 1}', pt: 'Tela ${index + 1}', es: 'Pantalla ${index + 1}');
}

class ScreenSourcePicker extends StatefulWidget {
  const ScreenSourcePicker({super.key, required this.sources, this.offerAudio = false, this.chooseWindowSound = false});

  final List<DesktopCapturerSource> sources;
  final bool offerAudio;
  final bool chooseWindowSound;

  static bool shareAudio = true;
  static WindowSound windowSound = WindowSound.window;

  @override
  State<ScreenSourcePicker> createState() => _ScreenSourcePickerState();
}

class _ScreenSourcePickerState extends State<ScreenSourcePicker> {
  DesktopCapturerSource? _selected;
  final _thumbnails = <StreamSubscription<Uint8List>>[];

  @override
  void initState() {
    super.initState();
    for (final source in widget.sources) {
      try {
        _thumbnails.add(source.onThumbnailChanged.stream.listen((_) => setState(() {})));
      } on UnimplementedError {
        continue;
      }
    }
  }

  @override
  void dispose() {
    for (final subscription in _thumbnails) {
      subscription.cancel();
    }
    super.dispose();
  }

  bool get _choosesWindowSound => widget.offerAudio && widget.chooseWindowSound && _selected?.type == SourceType.Window;

  ScreenChoice _choice(DesktopCapturerSource source) {
    if (_choosesWindowSound) {
      final sound = ScreenSourcePicker.windowSound;
      return (source: source, audio: sound != WindowSound.none, windowOnly: sound == WindowSound.window);
    }
    return (source: source, audio: widget.offerAudio && ScreenSourcePicker.shareAudio, windowOnly: false);
  }

  static String _soundLabel(WindowSound sound) => switch (sound) {
    WindowSound.window => tx(en: 'Only the window sound', pt: 'Só o som da janela', es: 'Solo el sonido de la ventana'),
    WindowSound.everything => tx(en: 'All the sound', pt: 'Todo o som', es: 'Todo el sonido'),
    WindowSound.none => tx(en: 'No sound', pt: 'Sem som', es: 'Sin sonido'),
  };

  Widget _windowSound() {
    final sound = ScreenSourcePicker.windowSound;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          sound == WindowSound.none ? Icons.volume_off_rounded : Icons.volume_up_rounded,
          color: sound == WindowSound.none ? AppColors.textMuted : AppColors.neonCyan,
          size: 20,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: DropdownButton<WindowSound>(
            key: const ValueKey('screen_source_window_sound'),
            value: sound,
            isExpanded: true,
            underline: const SizedBox.shrink(),
            dropdownColor: AppColors.dialogBackground,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            items: [
              for (final value in WindowSound.values)
                DropdownMenuItem(
                  value: value,
                  child: Text(_soundLabel(value), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) {
              if (value != null) setState(() => ScreenSourcePicker.windowSound = value);
            },
          ),
        ),
      ],
    );
  }

  List<DesktopCapturerSource> _of(SourceType type) => widget.sources.where((source) => source.type == type).toList();

  Widget _grid(List<DesktopCapturerSource> sources, int screens) {
    if (sources.isEmpty) {
      return Center(
        child: Text(
          tx(en: 'Nothing to share here', pt: 'Nada para compartilhar aqui', es: 'Nada para compartir aquí'),
          style: TextStyle(color: AppColors.textMuted),
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 240, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 1.25),
      itemCount: sources.length,
      itemBuilder: (context, index) {
        final source = sources[index];
        final selected = identical(source, _selected);
        final name = screenSourceName(source, index, screens);
        final thumbnail = source.thumbnail;
        return Semantics(
          button: true,
          selected: selected,
          label: name,
          child: InkWell(
            key: ValueKey('screen_source_${source.id}'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _selected = source),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: selected ? AppColors.neonCyan : AppColors.border, width: selected ? 2 : 1),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: ColoredBox(
                        color: Colors.black,
                        child: thumbnail == null || thumbnail.isEmpty
                            ? Icon(
                                source.type == SourceType.Screen ? Icons.desktop_windows_rounded : Icons.web_asset_rounded,
                                color: AppColors.textMuted,
                                size: 36,
                              )
                            : Image.memory(thumbnail, fit: BoxFit.contain, gaplessPlayback: true),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final screens = _of(SourceType.Screen);
    final windows = _of(SourceType.Window);
    final selected = _selected;
    return Dialog(
      backgroundColor: AppColors.dialogBackground,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 560),
        child: DefaultTabController(
          length: windows.isEmpty ? 1 : 2,
          child: Column(
            key: const ValueKey('screen_source_picker'),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        tx(en: 'Choose what to share', pt: 'Escolha o que compartilhar', es: 'Elige qué compartir'),
                        style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
              if (windows.isEmpty)
                Expanded(child: _grid(screens, screens.length))
              else ...[
                TabBar(
                  indicatorColor: AppColors.neonCyan,
                  labelColor: Colors.white,
                  unselectedLabelColor: AppColors.textMuted,
                  tabs: [
                    Tab(
                      text: tx(en: 'Screens (${screens.length})', pt: 'Telas (${screens.length})', es: 'Pantallas (${screens.length})'),
                    ),
                    Tab(
                      text: tx(en: 'Windows (${windows.length})', pt: 'Janelas (${windows.length})', es: 'Ventanas (${windows.length})'),
                    ),
                  ],
                ),
                Expanded(child: TabBarView(children: [_grid(screens, screens.length), _grid(windows, screens.length)])),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (_choosesWindowSound)
                      Expanded(
                        child: Align(alignment: Alignment.centerLeft, child: _windowSound()),
                      )
                    else if (widget.offerAudio)
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: InkWell(
                            key: const ValueKey('screen_source_audio'),
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => setState(() => ScreenSourcePicker.shareAudio = !ScreenSourcePicker.shareAudio),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    ScreenSourcePicker.shareAudio ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                                    color: ScreenSourcePicker.shareAudio ? AppColors.neonCyan : AppColors.textMuted,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      ScreenSourcePicker.shareAudio
                                          ? tx(en: 'Sharing the sound', pt: 'Compartilhando o som', es: 'Compartiendo el sonido')
                                          : tx(en: 'Sound muted: video only', pt: 'Som mutado: só a imagem', es: 'Sonido silenciado: solo imagen'),
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Colors.white, fontSize: 13),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Switch(value: ScreenSourcePicker.shareAudio, onChanged: (value) => setState(() => ScreenSourcePicker.shareAudio = value)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      key: const ValueKey('screen_source_share'),
                      onPressed: selected == null ? null : () => Navigator.pop(context, _choice(selected)),
                      child: Text(tx(en: 'Share', pt: 'Compartilhar', es: 'Compartir')),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
