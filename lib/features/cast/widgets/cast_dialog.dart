import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../media/services/local_media_http_server.dart';
import '../models/cast_device.dart';
import '../services/cast_discovery_service.dart';
import '../services/cast_service.dart';

Future<void> showCastDialog(
  BuildContext context, {
  File? file,
  MediaSource? source,
  String filename = '',
  required String title,
  Future<List<CastDevice>> Function()? discoverOverride,
  String? Function(InternetAddress target)? localAddressResolver,
  HttpClient Function()? clientFactory,
}) {
  assert(file != null || source != null);
  return showDialog<void>(
    context: context,
    builder: (_) => CastDialog(
      file: file,
      source: source,
      filename: filename,
      title: title,
      discoverOverride: discoverOverride,
      localAddressResolver: localAddressResolver,
      clientFactory: clientFactory,
    ),
  );
}

class CastDialog extends StatefulWidget {
  final File? file;
  final MediaSource? source;
  final String filename;
  final String title;
  final Future<List<CastDevice>> Function()? discoverOverride;
  final String? Function(InternetAddress target)? localAddressResolver;
  final HttpClient Function()? clientFactory;

  const CastDialog({
    super.key,
    this.file,
    this.source,
    this.filename = '',
    required this.title,
    this.discoverOverride,
    this.localAddressResolver,
    this.clientFactory,
  });

  @override
  State<CastDialog> createState() => _CastDialogState();
}

class _CastDialogState extends State<CastDialog> {
  List<CastDevice>? _devices;
  CastSession? _session;
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _search();
  }

  Future<void> _search() async {
    setState(() {
      _searching = true;
      _devices = null;
    });

    final results = widget.discoverOverride != null ? await widget.discoverOverride!() : await CastDiscoveryService.discoverDevices();

    if (mounted) {
      setState(() {
        _devices = results;
        _searching = false;
      });
    }
  }

  Future<void> _selectDevice(CastDevice device) async {
    final session = widget.file != null
        ? CastSession.fromFile(
            device: device,
            file: widget.file!,
            title: widget.title,
            localAddressResolver: widget.localAddressResolver,
            clientFactory: widget.clientFactory,
          )
        : CastSession(
            device: device,
            source: widget.source!,
            filename: widget.filename,
            title: widget.title,
            localAddressResolver: widget.localAddressResolver,
            clientFactory: widget.clientFactory,
          );

    setState(() => _session = session);
    await session.start();
  }

  @override
  void dispose() {
    final s = _session;
    if (s != null && s.state.value != CastState.stopped) {
      s.stop();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return AlertDialog(
      backgroundColor: AppColors.dialogBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppColors.ink(0.12), width: 0.8),
      ),
      title: Row(
        children: [
          Icon(Icons.tv_rounded, color: AppColors.neonCyan, size: 22),
          const SizedBox(width: 10),
          Text(
            tx(en: 'Cast to TV', pt: 'Transmitir para a TV', es: 'Transmitir a la TV'),
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
          ),
        ],
      ),
      content: SizedBox(width: 360, child: session == null ? _buildPicker() : _buildControl(session)),
      actions: [
        if (session == null)
          TextButton(
            key: const ValueKey('tv_search_again'),
            onPressed: _searching ? null : _search,
            child: Text(
              tx(en: 'Search again', pt: 'Procurar de novo', es: 'Buscar de nuevo'),
              style: TextStyle(color: AppColors.neonCyan),
            ),
          ),
        TextButton(
          key: const ValueKey('tv_close'),
          onPressed: () => Navigator.pop(context),
          child: Text(
            session == null ? tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar') : tx(en: 'Stop and close', pt: 'Parar e fechar', es: 'Detener y cerrar'),
            style: TextStyle(color: AppColors.ink(0.7)),
          ),
        ),
      ],
    );
  }

  Widget _buildPicker() {
    final devices = _devices;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tx(
            en: 'The TV and this device must be on the same Wi-Fi. The file is served only while casting.',
            pt: 'A TV e este aparelho precisam estar no mesmo Wi-Fi. O arquivo fica disponível apenas durante a transmissão.',
            es: 'La TV y este dispositivo deben estar en el mismo Wi-Fi. El archivo solo está disponible durante la transmisión.',
          ),
          style: TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),
        const SizedBox(height: 16),
        if (_searching || devices == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.neonCyan)),
                const SizedBox(width: 12),
                Text(
                  tx(en: 'Looking for TVs...', pt: 'Procurando TVs...', es: 'Buscando TVs...'),
                  style: TextStyle(color: AppColors.ink(0.7), fontSize: 13),
                ),
              ],
            ),
          )
        else if (devices.isEmpty)
          Padding(
            key: const ValueKey('tv_none_found'),
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              tx(
                en: 'No TV found. Make sure your TV is turned on and on the same Wi-Fi network.',
                pt: 'Nenhuma TV encontrada. Confira se a TV está ligada e no mesmo Wi-Fi.',
                es: 'No se encontró ninguna TV. Verifica que la TV esté encendida y en el mismo Wi-Fi.',
              ),
              style: TextStyle(color: AppColors.textMuted, fontSize: 13),
              textAlign: TextAlign.center,
            ),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: devices.length,
              itemBuilder: (context, i) {
                final d = devices[i];
                return ListTile(
                  key: ValueKey('tv_item_$i'),
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: AppColors.neonCyan.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
                    child: Icon(Icons.tv_rounded, size: 20, color: AppColors.neonCyan),
                  ),
                  title: Text(
                    d.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  subtitle: Text(d.address.address, style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                  onTap: () => _selectDevice(d),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildControl(CastSession session) {
    return ValueListenableBuilder<CastState>(
      valueListenable: session.state,
      builder: (context, state, _) {
        final stateLabel = switch (state) {
          CastState.idle => '',
          CastState.connecting => tx(en: 'Connecting to TV...', pt: 'Conectando à TV...', es: 'Conectando a la TV...'),
          CastState.playing => tx(en: 'Playing on TV', pt: 'Tocando na TV', es: 'Reproduciendo en la TV'),
          CastState.paused => tx(en: 'Paused', pt: 'Pausado', es: 'En pausa'),
          CastState.stopped => tx(en: 'Stopped', pt: 'Parado', es: 'Detenido'),
          CastState.error => tx(
            en: 'The TV could not play it. ${session.errorMessage ?? ''}',
            pt: 'A TV não conseguiu tocar. ${session.errorMessage ?? ''}',
            es: 'La TV no pudo reproducirlo. ${session.errorMessage ?? ''}',
          ),
        };

        final isPlaying = state == CastState.playing;
        final isPaused = state == CastState.paused;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              session.device.name,
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.textPrimary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: AppColors.textMuted, fontSize: 13),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: isPlaying ? AppColors.neonCyan.withValues(alpha: 0.1) : AppColors.ink(0.1),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                stateLabel,
                key: const ValueKey('tv_status'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: isPlaying ? AppColors.neonCyan : (state == CastState.error ? Colors.redAccent : AppColors.ink(0.7)),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(height: 20),
            if (isPlaying || isPaused)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton.filled(
                    key: const ValueKey('tv_play_pause'),
                    iconSize: 36,
                    style: IconButton.styleFrom(backgroundColor: AppColors.neonCyan, foregroundColor: AppColors.mainBackground),
                    tooltip: isPlaying ? tx(en: 'Pause', pt: 'Pausar', es: 'Pausar') : tx(en: 'Play', pt: 'Reproduzir', es: 'Reproducir'),
                    onPressed: session.togglePause,
                    icon: Icon(isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                  ),
                  const SizedBox(width: 16),
                  IconButton.filledTonal(
                    key: const ValueKey('tv_stop'),
                    iconSize: 24,
                    tooltip: tx(en: 'Stop', pt: 'Parar', es: 'Detener'),
                    onPressed: session.stop,
                    icon: const Icon(Icons.stop_rounded),
                  ),
                ],
              ),
          ],
        );
      },
    );
  }
}
