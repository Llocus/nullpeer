import 'package:flutter/foundation.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/files/file_export.dart';
import '../../../core/files/phone_gallery.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/preferences/app_preferences.dart';
import '../../../core/preferences/preferences_provider.dart';
import '../../../core/storage/media_vault.dart';
import '../../../core/theme.dart';
import '../../auth/providers/auth_providers.dart';
import '../../chat/providers/chat_providers.dart';
import '../../chat/services/photo_shrink.dart';
import '../../chat/widgets/attachments.dart';
import '../../media/services/download_policy.dart';
import '../../media/services/transfer_profile.dart';

final storageUsageProvider = FutureProvider.autoDispose<VaultUsage>((ref) => ref.watch(mediaVaultProvider).usage());

class MediaFolderSetting extends ConsumerStatefulWidget {
  const MediaFolderSetting({super.key});

  @override
  ConsumerState<MediaFolderSetting> createState() => _MediaFolderSettingState();
}

class _MediaFolderSettingState extends ConsumerState<MediaFolderSetting> {
  late Future<String> _path = mediaFolderPath();

  Future<void> _use(String path) async {
    await ref.read(appPreferencesProvider).setMediaFolder(path);
    chosenMediaFolder = path;
    setState(() => _path = mediaFolderPath());
  }

  Future<void> _choose() async {
    final picked = await getDirectoryPath(
      initialDirectory: chosenMediaFolder.isEmpty ? null : chosenMediaFolder,
      confirmButtonText: tx(en: 'Use this folder', pt: 'Usar esta pasta', es: 'Usar esta carpeta'),
    );
    if (picked != null && picked.isNotEmpty) await _use(picked);
  }

  @override
  Widget build(BuildContext context) {
    final custom = chosenMediaFolder.isNotEmpty;
    return Column(
      key: const ValueKey('media_folder_setting'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tx(en: 'Folder for saved media', pt: 'Pasta das mídias salvas', es: 'Carpeta de archivos guardados'),
          style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        FutureBuilder<String>(
          future: _path,
          builder: (context, snapshot) => SelectableText(
            snapshot.data ?? '…',
            key: const ValueKey('media_folder_path'),
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('media_folder_change'),
              onPressed: _choose,
              icon: const Icon(Icons.drive_folder_upload_rounded, size: 18),
              label: Text(tx(en: 'Change', pt: 'Alterar', es: 'Cambiar')),
            ),
            if (custom)
              TextButton(
                key: const ValueKey('media_folder_default'),
                onPressed: () => _use(''),
                child: Text(tx(en: 'Use the default', pt: 'Usar padrão', es: 'Usar la predeterminada')),
              ),
            const OpenMediaFolderButton(),
          ],
        ),
      ],
    );
  }
}

class StorageSection extends ConsumerStatefulWidget {
  const StorageSection({super.key});

  @override
  ConsumerState<StorageSection> createState() => _StorageSectionState();
}

class _StorageSectionState extends ConsumerState<StorageSection> {
  bool _cleaning = false;

  static const _limits = [512, 1024, 2048, 5120, 10240, 0];
  static const _mediaAges = [7, 30, 90, 365, 0];
  static const _messageAges = [30, 90, 180, 365, 0];

  String _size(int megabytes) => megabytes == 0
      ? tx(en: 'No limit', pt: 'Sem limite', es: 'Sin límite')
      : megabytes >= 1024
      ? '${megabytes ~/ 1024} GB'
      : '$megabytes MB';

  String _age(int days) => switch (days) {
    0 => tx(en: 'Never', pt: 'Nunca', es: 'Nunca'),
    7 => tx(en: '7 days', pt: '7 dias', es: '7 días'),
    30 => tx(en: '30 days', pt: '30 dias', es: '30 días'),
    90 => tx(en: '3 months', pt: '3 meses', es: '3 meses'),
    180 => tx(en: '6 months', pt: '6 meses', es: '6 meses'),
    _ => tx(en: '1 year', pt: '1 ano', es: '1 año'),
  };

  Future<void> _clean() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _cleaning = true);
    try {
      final freed = await ref.read(chatControllerProvider.notifier).cleanStorage();
      ref.invalidate(storageUsageProvider);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            freed > 0
                ? tx(en: '${formatBytes(freed)} freed.', pt: '${formatBytes(freed)} liberados.', es: '${formatBytes(freed)} liberados.')
                : tx(
                    en: 'Nothing to remove with the current settings.',
                    pt: 'Nada para remover com as configurações atuais.',
                    es: 'Nada que borrar con la configuración actual.',
                  ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _cleaning = false);
    }
  }

  Future<void> _confirmMessages(String userId, int days) async {
    final preferences = ref.read(appPreferencesProvider);
    if (days != 0) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: AppColors.surfaceElevated,
          title: Text(tx(en: 'Delete old messages?', pt: 'Apagar mensagens antigas?', es: '¿Borrar mensajes antiguos?')),
          content: Text(
            tx(
              en: 'Messages older than ${_age(days)} will be deleted from this device, now and from now on. Messages with media kept forever stay. Your friends keep their copies.',
              pt: 'Mensagens com mais de ${_age(days)} serão apagadas deste aparelho, agora e daqui para frente. Mensagens com mídia mantida para sempre ficam. Seus amigos mantêm as cópias deles.',
              es: 'Los mensajes de más de ${_age(days)} se borrarán de este dispositivo, ahora y en adelante. Los mensajes con archivos conservados para siempre se quedan. Tus amigos conservan sus copias.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
            ),
            FilledButton(
              key: const ValueKey('storage_messages_confirm'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.neonRed, foregroundColor: AppColors.textPrimary),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tx(en: 'Delete', pt: 'Apagar', es: 'Borrar')),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    await preferences.setMessageMaxAgeDays(userId, days);
    if (mounted) setState(() {});
    if (days != 0) await _clean();
  }

  Widget _choices(String title, String subtitle, List<int> values, int selected, String Function(int) label, ValueChanged<int> onSelected, String key) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(subtitle, style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final value in values)
                ChoiceChip(key: ValueKey('${key}_$value'), label: Text(label(value)), selected: selected == value, onSelected: (_) => onSelected(value)),
            ],
          ),
        ],
      );

  Widget _stat(String label, String value, {Color? color}) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(color: color ?? AppColors.textPrimary, fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
      ],
    ),
  );

  Widget _qualitySection(String userId, AppPreferences preferences) {
    final quality = MediaQuality.fromString(preferences.mediaSendQuality(userId));
    String label(MediaQuality value) => switch (value) {
      MediaQuality.compact => tx(en: 'Fast', pt: 'Rápida', es: 'Rápida'),
      MediaQuality.original => tx(en: 'Original (HD)', pt: 'Original (HD)', es: 'Original (HD)'),
    };
    final detail = switch (quality) {
      MediaQuality.compact => tx(
        en: 'Photos and videos are made smaller before sending, so they arrive almost instantly. They look the same on a phone screen.',
        pt: 'Fotos e vídeos ficam menores antes de enviar, então chegam quase na hora. Na tela do celular ficam iguais.',
        es: 'Las fotos y los videos se reducen antes de enviar, así llegan casi al instante. En la pantalla del móvil se ven iguales.',
      ),
      MediaQuality.original => tx(
        en: 'Photos and videos go exactly as they are, with no loss. They take longer to arrive.',
        pt: 'Fotos e vídeos vão exatamente como estão, sem perda nenhuma. Demoram mais para chegar.',
        es: 'Las fotos y los videos van exactamente como están, sin pérdida. Tardan más en llegar.',
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tx(en: 'Photo and video quality', pt: 'Qualidade das fotos e vídeos', es: 'Calidad de fotos y videos'),
          style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          tx(
            en: 'You can still pick HD for a single send in the attach menu.',
            pt: 'Você ainda pode escolher HD em um envio só, no menu de anexar.',
            es: 'Aún puedes elegir HD para un solo envío en el menú de adjuntar.',
          ),
          style: TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final value in MediaQuality.values)
              ChoiceChip(
                key: ValueKey('media_quality_${value.name}'),
                label: Text(label(value)),
                selected: quality == value,
                onSelected: (_) async {
                  await preferences.setMediaSendQuality(userId, value.name);
                  if (mounted) setState(() {});
                },
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          detail,
          key: const ValueKey('media_quality_detail'),
          style: TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
      ],
    );
  }

  Widget _transferSection(String userId, AppPreferences preferences) {
    final level = TransferLevel.fromString(preferences.mediaTransferLevel(userId));
    String label(TransferLevel value) => switch (value) {
      TransferLevel.saver => tx(en: 'Saver', pt: 'Economia', es: 'Ahorro'),
      TransferLevel.balanced => tx(en: 'Balanced', pt: 'Equilibrado', es: 'Equilibrado'),
      TransferLevel.max => tx(en: 'Maximum', pt: 'Máximo', es: 'Máximo'),
    };
    final detail = switch (level) {
      TransferLevel.saver => tx(
        en: 'Uses little battery and processing. Only small photos arrive ready; the rest downloads when you open it.',
        pt: 'Gasta pouca bateria e processamento. Só fotos pequenas já chegam prontas; o resto baixa quando você abrir.',
        es: 'Usa poca batería y procesamiento. Solo las fotos pequeñas llegan listas; el resto se descarga al abrirlo.',
      ),
      TransferLevel.balanced => tx(
        en: 'Faster transfers. Photos and audio arrive ready to open.',
        pt: 'Transferências mais rápidas. Fotos e áudios já chegam prontos para abrir.',
        es: 'Transferencias más rápidas. Fotos y audios llegan listos para abrir.',
      ),
      TransferLevel.max => tx(
        en: 'As fast as the connection allows. Photos, audio and videos arrive ready to open, using more battery.',
        pt: 'O mais rápido que a conexão permitir. Fotos, áudios e vídeos já chegam prontos para abrir, gastando mais bateria.',
        es: 'Tan rápido como permita la conexión. Fotos, audios y videos llegan listos para abrir, usando más batería.',
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tx(en: 'Media transfer speed', pt: 'Velocidade de envio de mídias', es: 'Velocidad de envío de archivos'),
          style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          tx(
            en: 'On Wi-Fi or cable. On mobile data, transfers always stay light to save your data plan.',
            pt: 'No Wi-Fi ou cabo. Nos dados móveis, o envio fica sempre leve para economizar seu plano.',
            es: 'Con Wi-Fi o cable. Con datos móviles, el envío siempre es ligero para ahorrar tu plan.',
          ),
          style: TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final value in TransferLevel.values)
              ChoiceChip(
                key: ValueKey('media_transfer_${value.name}'),
                label: Text(label(value)),
                selected: level == value,
                onSelected: (_) async {
                  await preferences.setMediaTransferLevel(userId, value.name);
                  ref.read(mediaServiceProvider).transferLevel = value;
                  if (mounted) setState(() {});
                },
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          detail,
          key: const ValueKey('media_transfer_detail'),
          style: TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
      ],
    );
  }

  Widget _autoDownloadSection(String userId, AppPreferences preferences) {
    final mode = DownloadMode.fromString(preferences.autoDownloadMode(userId));
    final categories = preferences.autoDownloadCategories(userId);
    final limitMb = preferences.autoDownloadLimitMb(userId);
    final simultaneous = preferences.downloadsSimultaneous(userId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tx(en: 'Auto-download media', pt: 'Baixar mídias automaticamente', es: 'Descargar archivos automáticamente'),
          style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          tx(
            en: 'New photos, audio and videos are downloaded to this device as they arrive.',
            pt: 'Novas fotos, áudios e vídeos são baixados para este aparelho assim que chegam.',
            es: 'Las nuevas fotos, audios y videos se descargan a este dispositivo al llegar.',
          ),
          style: TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ChoiceChip(
              key: const ValueKey('auto_download_never'),
              label: Text(tx(en: 'Never', pt: 'Nunca', es: 'Nunca')),
              selected: mode == DownloadMode.never,
              onSelected: (_) => _saveAutoDownload(userId, preferences, DownloadMode.never, categories, limitMb, simultaneous),
            ),
            ChoiceChip(
              key: const ValueKey('auto_download_by_type'),
              label: Text(tx(en: 'By type', pt: 'Por tipo', es: 'Por tipo')),
              selected: mode == DownloadMode.byType,
              onSelected: (_) => _saveAutoDownload(userId, preferences, DownloadMode.byType, categories, limitMb, simultaneous),
            ),
            ChoiceChip(
              key: const ValueKey('auto_download_by_size'),
              label: Text(tx(en: 'By size', pt: 'Por tamanho', es: 'Por tamaño')),
              selected: mode == DownloadMode.bySize,
              onSelected: (_) => _saveAutoDownload(userId, preferences, DownloadMode.bySize, categories, limitMb, simultaneous),
            ),
            ChoiceChip(
              key: const ValueKey('auto_download_all'),
              label: Text(tx(en: 'Everything', pt: 'Tudo', es: 'Todo')),
              selected: mode == DownloadMode.all,
              onSelected: (_) => _saveAutoDownload(userId, preferences, DownloadMode.all, categories, limitMb, simultaneous),
            ),
          ],
        ),
        if (mode == DownloadMode.byType) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final category in mediaCategories)
                ChoiceChip(
                  key: ValueKey('auto_download_cat_$category'),
                  label: Text(_categoryLabel(category)),
                  selected: categories.contains(category),
                  onSelected: (_) => _toggleCategory(userId, preferences, mode, category, categories, limitMb, simultaneous),
                ),
            ],
          ),
        ],
        if (mode == DownloadMode.bySize || mode == DownloadMode.byType) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final limit in downloadSizeLimitsMb)
                ChoiceChip(
                  key: ValueKey('auto_download_limit_$limit'),
                  label: Text('$limit MB'),
                  selected: limitMb == limit,
                  onSelected: (_) => _saveAutoDownload(userId, preferences, mode, categories, limit, simultaneous),
                ),
            ],
          ),
        ],
        if (PhoneGallery.available)
          SwitchListTile(
            key: const ValueKey('save_to_gallery'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: preferences.saveToGallery(userId),
            onChanged: (value) async {
              await preferences.setSaveToGallery(userId, value);
              if (mounted) setState(() {});
            },
            title: Text(
              tx(en: 'Show photos and videos in the gallery', pt: 'Mostrar fotos e vídeos na galeria', es: 'Mostrar fotos y videos en la galería'),
              style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
            ),
            subtitle: Text(
              tx(
                en: 'View once and disappearing chats are never saved.',
                pt: 'Visualização única e conversas temporárias nunca são salvas.',
                es: 'Ver una vez y los chats temporales nunca se guardan.',
              ),
              style: TextStyle(color: AppColors.textMuted, fontSize: 11),
            ),
          ),
        if (mode != DownloadMode.never && !kIsWeb && defaultTargetPlatform == TargetPlatform.android)
          SwitchListTile(
            key: const ValueKey('auto_download_mobile_data'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: preferences.autoDownloadOnMobileData(userId),
            onChanged: (value) async {
              await preferences.setAutoDownloadOnMobileData(userId, value);
              if (mounted) setState(() {});
            },
            title: Text(
              tx(en: 'Also on mobile data', pt: 'Também nos dados móveis', es: 'También con datos móviles'),
              style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
            ),
            subtitle: Text(
              tx(
                en: 'Off: downloads wait for Wi-Fi, and you can still open any file by tapping it.',
                pt: 'Desligado: os downloads esperam o Wi-Fi, e você ainda pode abrir qualquer arquivo tocando nele.',
                es: 'Apagado: las descargas esperan el Wi-Fi, y aún puedes abrir cualquier archivo tocándolo.',
              ),
              style: TextStyle(color: AppColors.textMuted, fontSize: 11),
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Text(
              tx(en: 'Simultaneous downloads:', pt: 'Downloads simultâneos:', es: 'Descargas simultáneas:'),
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
            for (final count in [1, 2, 3, 4])
              ChoiceChip(
                key: ValueKey('auto_download_sim_$count'),
                label: Text('$count'),
                selected: simultaneous == count,
                onSelected: (_) => _saveAutoDownload(userId, preferences, mode, categories, limitMb, count),
              ),
          ],
        ),
      ],
    );
  }

  String _categoryLabel(String category) => switch (category) {
    'photo' => tx(en: 'Photos', pt: 'Fotos', es: 'Fotos'),
    'audio' => tx(en: 'Audio', pt: 'Áudio', es: 'Audio'),
    'video' => tx(en: 'Video', pt: 'Vídeo', es: 'Video'),
    _ => tx(en: 'Files', pt: 'Arquivos', es: 'Archivos'),
  };

  Future<void> _saveAutoDownload(String userId, AppPreferences preferences, DownloadMode mode, List<String> categories, int limitMb, int simultaneous) async {
    await preferences.setAutoDownloadMode(userId, mode.value);
    await preferences.setAutoDownloadCategories(userId, categories);
    await preferences.setAutoDownloadLimitMb(userId, limitMb);
    await preferences.setDownloadsSimultaneous(userId, simultaneous);
    if (mounted) setState(() {});
  }

  Future<void> _toggleCategory(
    String userId,
    AppPreferences preferences,
    DownloadMode mode,
    String category,
    List<String> categories,
    int limitMb,
    int simultaneous,
  ) async {
    final updated = categories.contains(category) ? categories.where((c) => c != category).toList() : [...categories, category];
    await _saveAutoDownload(userId, preferences, mode, updated, limitMb, simultaneous);
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId)) ?? '';
    final preferences = ref.watch(appPreferencesProvider);
    final usage = ref.watch(storageUsageProvider).value;
    final divider = Divider(color: AppColors.border, height: 24);
    Future<void> save(Future<void> Function() change) async {
      await change();
      if (mounted) setState(() {});
      await _clean();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _stat(
              tx(en: 'Used on this device', pt: 'Usado neste aparelho', es: 'Usado en este dispositivo'),
              usage == null ? '…' : formatBytes(usage.stored),
              color: AppColors.neonCyan,
            ),
            _stat(
              tx(en: 'Saved by sharing and compression', pt: 'Economizado por reuso e compressão', es: 'Ahorrado por reutilización y compresión'),
              usage == null ? '…' : formatBytes(usage.saved),
            ),
            _stat(tx(en: 'Kept forever', pt: 'Mantido para sempre', es: 'Conservado para siempre'), usage == null ? '…' : formatBytes(usage.permanent)),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          tx(
            en: 'Each file is stored once, even if several friends send it, and compressed when that helps. Everything stays encrypted on this device.',
            pt: 'Cada arquivo é guardado uma vez só, mesmo que vários amigos o enviem, e comprimido quando vale a pena. Tudo fica cifrado neste aparelho.',
            es: 'Cada archivo se guarda una sola vez, aunque varios amigos lo envíen, y se comprime cuando vale la pena. Todo queda cifrado en este dispositivo.',
          ),
          style: TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
        if (canOpenMediaFolder) ...[divider, const MediaFolderSetting()],
        divider,
        _choices(
          tx(en: 'Media cache limit', pt: 'Limite do cache de mídias', es: 'Límite de la caché de archivos'),
          tx(
            en: 'Past the limit, the least recently opened media is removed first.',
            pt: 'Passando do limite, as mídias abertas há mais tempo saem primeiro.',
            es: 'Al pasar el límite, se borran primero los archivos abiertos hace más tiempo.',
          ),
          _limits,
          preferences.mediaLimitMb(userId),
          _size,
          (value) => save(() => preferences.setMediaLimitMb(userId, value)),
          'storage_limit',
        ),
        divider,
        _choices(
          tx(en: 'Remove media not opened for', pt: 'Apagar mídias não abertas há', es: 'Borrar archivos no abiertos desde hace'),
          tx(
            en: 'The message stays; the file can be downloaded again while whoever sent it still has it.',
            pt: 'A mensagem fica; o arquivo pode ser baixado de novo enquanto quem enviou ainda o tiver.',
            es: 'El mensaje se queda; el archivo puede descargarse de nuevo mientras quien lo envió aún lo tenga.',
          ),
          _mediaAges,
          preferences.mediaMaxAgeDays(userId),
          _age,
          (value) => save(() => preferences.setMediaMaxAgeDays(userId, value)),
          'storage_media_age',
        ),
        divider,
        _choices(
          tx(en: 'Delete messages older than', pt: 'Apagar mensagens com mais de', es: 'Borrar mensajes de más de'),
          tx(
            en: 'Applies to every chat on this device.',
            pt: 'Vale para todas as conversas deste aparelho.',
            es: 'Vale para todas las conversaciones de este dispositivo.',
          ),
          _messageAges,
          preferences.messageMaxAgeDays(userId),
          _age,
          (value) => _confirmMessages(userId, value),
          'storage_message_age',
        ),
        divider,
        _qualitySection(userId, preferences),
        divider,
        _transferSection(userId, preferences),
        divider,
        _autoDownloadSection(userId, preferences),
        divider,
        Text(
          tx(
            en: 'Files you sent in the last 7 days, saved stickers and media marked "Keep media forever" (in the message menu) are never removed. Media only you have, like files you sent, can be lost for friends who have not downloaded them yet.',
            pt: 'Arquivos que você enviou nos últimos 7 dias, figurinhas salvas e mídias marcadas como "Manter mídia para sempre" (no menu da mensagem) nunca são apagados. Mídias que só você tem, como arquivos que você enviou, podem se perder para amigos que ainda não as baixaram.',
            es: 'Los archivos que enviaste en los últimos 7 días, los stickers guardados y los archivos marcados como "Conservar para siempre" (en el menú del mensaje) nunca se borran. Los archivos que solo tú tienes, como los que enviaste, pueden perderse para amigos que aún no los descargaron.',
          ),
          style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            key: const ValueKey('storage_clean'),
            onPressed: _cleaning ? null : _clean,
            icon: _cleaning
                ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.neonCyan))
                : const Icon(Icons.cleaning_services_outlined, size: 18),
            label: Text(tx(en: 'Free up space now', pt: 'Liberar espaço agora', es: 'Liberar espacio ahora')),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.neonCyan,
              side: BorderSide(color: AppColors.neonCyan.withValues(alpha: 0.5)),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
          ),
        ),
      ],
    );
  }
}
