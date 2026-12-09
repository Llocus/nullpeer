import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/preferences/preferences_provider.dart';
import '../../../core/theme.dart';
import '../../auth/providers/auth_providers.dart';
import '../../chat/widgets/attachments.dart';
import '../../transcription/providers/transcription_providers.dart';
import '../../transcription/services/model_store.dart';

String languageName(String code) => switch (code) {
  'auto' => tx(en: 'Detect automatically', pt: 'Detectar automaticamente', es: 'Detectar automáticamente'),
  'pt' => 'Português',
  'en' => 'English',
  'es' => 'Español',
  'fr' => 'Français',
  'de' => 'Deutsch',
  'it' => 'Italiano',
  'nl' => 'Nederlands',
  'ru' => 'Русский',
  'ja' => '日本語',
  _ => '中文',
};

class TranscriptionSection extends ConsumerStatefulWidget {
  const TranscriptionSection({super.key});

  @override
  ConsumerState<TranscriptionSection> createState() => _TranscriptionSectionState();
}

class _TranscriptionSectionState extends ConsumerState<TranscriptionSection> {
  Future<void> _download(TranscriptionModel model) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surfaceElevated,
        title: Text(tx(en: 'Download the ${model.name} model?', pt: 'Baixar o modelo ${model.name}?', es: '¿Descargar el modelo ${model.name}?')),
        content: Text(
          tx(
            en: 'NullPeer will download ${formatBytes(model.size)} from Hugging Face (whisper.cpp). Your audio never leaves this device: transcription runs here.',
            pt: 'O NullPeer vai baixar ${formatBytes(model.size)} do Hugging Face (whisper.cpp). Seus áudios nunca saem deste aparelho: a transcrição roda aqui.',
            es: 'NullPeer descargará ${formatBytes(model.size)} de Hugging Face (whisper.cpp). Tus audios nunca salen de este dispositivo: la transcripción se hace aquí.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
          ),
          FilledButton(
            key: const ValueKey('transcription_download_confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tx(en: 'Download', pt: 'Baixar', es: 'Descargar')),
          ),
        ],
      ),
    );
    if (confirmed == true) await ref.read(transcriptionProvider.notifier).download(model.id);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(transcriptionProvider);
    final controller = ref.read(transcriptionProvider.notifier);
    final preferences = ref.watch(appPreferencesProvider);
    final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId)) ?? '';
    if (!state.supported) {
      return Text(
        tx(
          en: 'Voice message transcription is available on Android and Linux.',
          pt: 'A transcrição de mensagens de voz está disponível no Android e no Linux.',
          es: 'La transcripción de mensajes de voz está disponible en Android y Linux.',
        ),
        style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
      );
    }
    final active = controller.activeModel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tx(
            en: 'Turns voice messages into text on this device. Choose a model to download; nothing is sent to any server.',
            pt: 'Transforma mensagens de voz em texto neste aparelho. Escolha um modelo para baixar; nada é enviado a servidor nenhum.',
            es: 'Convierte mensajes de voz en texto en este dispositivo. Elige un modelo para descargar; nada se envía a ningún servidor.',
          ),
          style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
        const SizedBox(height: 8),
        for (final model in transcriptionModels)
          Container(
            key: ValueKey('transcription_model_${model.id}'),
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: active == model.id ? AppColors.neonCyan : AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${model.name} · ${formatBytes(model.size)}',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (active == model.id) const Icon(Icons.check_circle_rounded, color: AppColors.neonCyan, size: 18),
                  ],
                ),
                const SizedBox(height: 4),
                Text(model.description, style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                const SizedBox(height: 8),
                if (state.downloads[model.id] case final fraction?)
                  Row(
                    children: [
                      Expanded(
                        child: LinearProgressIndicator(value: fraction, color: AppColors.neonCyan, backgroundColor: Colors.white12),
                      ),
                      const SizedBox(width: 8),
                      Text('${(fraction * 100).round()}%', style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                      TextButton(
                        onPressed: () => controller.cancel(model.id),
                        child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
                      ),
                    ],
                  )
                else if (state.installed.contains(model.id))
                  Wrap(
                    spacing: 8,
                    children: [
                      if (active != model.id)
                        OutlinedButton(
                          key: ValueKey('transcription_use_${model.id}'),
                          onPressed: () => controller.choose(model.id),
                          child: Text(tx(en: 'Use', pt: 'Usar', es: 'Usar')),
                        ),
                      TextButton(
                        key: ValueKey('transcription_remove_${model.id}'),
                        onPressed: () => controller.remove(model.id),
                        child: Text(
                          tx(en: 'Remove', pt: 'Remover', es: 'Quitar'),
                          style: const TextStyle(color: AppColors.neonRed),
                        ),
                      ),
                    ],
                  )
                else
                  OutlinedButton.icon(
                    key: ValueKey('transcription_download_${model.id}'),
                    onPressed: () => _download(model),
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: Text(tx(en: 'Download', pt: 'Baixar', es: 'Descargar')),
                  ),
              ],
            ),
          ),
        if (state.error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              state.error == 'integrity'
                  ? tx(
                      en: 'The downloaded file did not match and was discarded.',
                      pt: 'O arquivo baixado não conferiu e foi descartado.',
                      es: 'El archivo descargado no coincidió y se descartó.',
                    )
                  : tx(
                      en: 'The download failed. Check your connection.',
                      pt: 'O download falhou. Verifique sua conexão.',
                      es: 'La descarga falló. Revisa tu conexión.',
                    ),
              style: const TextStyle(color: AppColors.neonRed, fontSize: 12),
            ),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Text(
                tx(en: 'Language', pt: 'Idioma', es: 'Idioma'),
                style: const TextStyle(color: Colors.white),
              ),
            ),
            Flexible(
              child: DropdownButton<String>(
                key: const ValueKey('transcription_language'),
                isExpanded: true,
                value: preferences.transcriptionLanguage(userId),
                dropdownColor: AppColors.surfaceElevated,
                items: [
                  for (final code in transcriptionLanguages)
                    DropdownMenuItem(
                      value: code,
                      child: Text(languageName(code), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (value) async {
                  if (value == null) return;
                  await preferences.setTranscriptionLanguage(userId, value);
                  setState(() {});
                },
              ),
            ),
          ],
        ),
        SwitchListTile(
          key: const ValueKey('transcription_on_send'),
          contentPadding: EdgeInsets.zero,
          value: preferences.transcribeOnSend(userId),
          activeThumbColor: AppColors.neonCyan,
          title: Text(
            tx(
              en: 'Transcribe my voice messages when sending',
              pt: 'Transcrever minhas mensagens de voz ao enviar',
              es: 'Transcribir mis mensajes de voz al enviar',
            ),
            style: const TextStyle(color: Colors.white, fontSize: 14),
          ),
          subtitle: Text(
            tx(
              en: 'The text goes with the audio, so friends can read it without a model.',
              pt: 'O texto vai junto com o áudio, e os amigos leem sem precisar de modelo.',
              es: 'El texto va con el audio, así tus amigos lo leen sin necesitar un modelo.',
            ),
            style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
          onChanged: active.isEmpty
              ? null
              : (value) async {
                  await preferences.setTranscribeOnSend(userId, value);
                  setState(() {});
                },
        ),
      ],
    );
  }
}
