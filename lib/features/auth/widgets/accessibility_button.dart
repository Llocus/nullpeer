import 'package:flutter/material.dart';

import '../../../core/accessibility/accessibility_service.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';

class AccessibilityPanel extends StatelessWidget {
  const AccessibilityPanel({super.key});

  static String _scaleLabel(double e) {
    if (e == 0) return tx(en: 'System', pt: 'Do sistema', es: 'Del sistema');
    if (e == 1.0) return tx(en: 'Normal', pt: 'Normal', es: 'Normal');
    if (e == 1.25) return tx(en: 'Large', pt: 'Grande', es: 'Grande');
    if (e == 1.5) return tx(en: 'Larger', pt: 'Maior', es: 'Mayor');
    return tx(en: 'Largest', pt: 'Máximo', es: 'Máximo');
  }

  @override
  Widget build(BuildContext context) {
    final service = AccessibilityService();
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final p = service.prefs;
        Future<void> change(AccessibilityPrefs n) => service.set(n);

        Widget option({required String key, required String title, required String description, required bool value, required ValueChanged<bool> onChanged}) {
          return SwitchListTile(
            key: ValueKey(key),
            contentPadding: EdgeInsets.zero,
            activeThumbColor: AppColors.neonCyan,
            value: value,
            onChanged: onChanged,
            title: Text(title, style: TextStyle(color: AppColors.textPrimary)),
            subtitle: Text(description, style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
          );
        }

        return Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  tx(en: 'Text size', pt: 'Tamanho do texto', es: 'Tamaño del texto'),
                  style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in AccessibilityPrefs.availableScales)
                    ChoiceChip(
                      key: ValueKey('access_text_$e'),
                      label: Text(_scaleLabel(e)),
                      selected: p.textScale == e,
                      showCheckmark: true,
                      onSelected: (_) => change(p.copyWith(textScale: e)),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  tx(en: 'This is how chat text looks.', pt: 'Assim fica o texto das conversas.', es: 'Así se ve el texto de las conversaciones.'),
                  style: TextStyle(color: AppColors.textPrimary),
                ),
              ),
              const SizedBox(height: 8),
              option(
                key: 'access_bold',
                title: tx(en: 'Bold text', pt: 'Texto em negrito', es: 'Texto en negrita'),
                description: tx(
                  en: 'Thicker letters that are easier to read.',
                  pt: 'Letras mais grossas, mais fáceis de ler.',
                  es: 'Letras más gruesas, más fáciles de leer.',
                ),
                value: p.boldText,
                onChanged: (v) => change(p.copyWith(boldText: v)),
              ),
              option(
                key: 'access_contrast',
                title: tx(en: 'High contrast', pt: 'Alto contraste', es: 'Alto contraste'),
                description: tx(
                  en: 'White text and clearly visible outlines.',
                  pt: 'Texto branco e contornos bem visíveis.',
                  es: 'Texto blanco y contornos bien visibles.',
                ),
                value: p.highContrast,
                onChanged: (v) => change(p.copyWith(highContrast: v)),
              ),
              option(
                key: 'access_no_color',
                title: tx(en: 'Do not rely on color alone', pt: 'Não depender só da cor', es: 'No depender solo del color'),
                description: tx(
                  en: 'Shows a symbol and text next to anything that uses color (online, busy, away). Helps people who cannot tell green from red.',
                  pt: 'Mostra um símbolo e um texto junto do que usa cor (online, ocupado, ausente). Ajuda quem não distingue verde e vermelho.',
                  es: 'Muestra un símbolo y un texto junto a lo que usa color (en línea, ocupado, ausente). Ayuda a quien no distingue el verde del rojo.',
                ),
                value: p.doNotRelyOnColor,
                onChanged: (v) => change(p.copyWith(doNotRelyOnColor: v)),
              ),
              option(
                key: 'access_freeze_gifs',
                title: tx(en: 'Freeze GIFs', pt: 'Congelar GIFs', es: 'Congelar GIFs'),
                description: tx(
                  en: 'GIFs and stickers stay on their first frame.',
                  pt: 'GIFs e figurinhas ficam parados no primeiro quadro.',
                  es: 'Los GIFs y stickers se quedan en el primer cuadro.',
                ),
                value: p.freezeGifs,
                onChanged: (v) => change(p.copyWith(freezeGifs: v)),
              ),
              option(
                key: 'access_motion',
                title: tx(en: 'Reduce motion', pt: 'Reduzir movimento', es: 'Reducir movimiento'),
                description: tx(
                  en: 'No animations or screen transitions.',
                  pt: 'Sem animações nem transições entre telas.',
                  es: 'Sin animaciones ni transiciones entre pantallas.',
                ),
                value: p.reduceMotion,
                onChanged: (v) => change(p.copyWith(reduceMotion: v)),
              ),
              option(
                key: 'access_calm',
                title: tx(en: 'Calm mode', pt: 'Modo calmo', es: 'Modo calmo'),
                description: tx(
                  en: 'No interface sounds, no vibration and no animations. The call ringtone stays so you do not miss calls.',
                  pt: 'Sem sons de interface, sem vibração e sem animações. A campainha de chamada continua, para você não perder ligações.',
                  es: 'Sin sonidos de interfaz, sin vibración y sin animaciones. El tono de llamada se mantiene para que no pierdas llamadas.',
                ),
                value: p.calmMode,
                onChanged: (v) => change(p.copyWith(calmMode: v)),
              ),
              option(
                key: 'access_targets',
                title: tx(en: 'Large buttons', pt: 'Botões grandes', es: 'Botones grandes'),
                description: tx(
                  en: 'Larger touch areas that are easier to hit.',
                  pt: 'Áreas de toque maiores, mais fáceis de acertar.',
                  es: 'Áreas táctiles más grandes, más fáciles de acertar.',
                ),
                value: p.largeTargets,
                onChanged: (v) => change(p.copyWith(largeTargets: v)),
              ),
            ],
          ),
        );
      },
    );
  }
}

class AccessibilityButton extends StatelessWidget {
  const AccessibilityButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: const ValueKey('accessibility_button'),
      tooltip: tx(en: 'Accessibility', pt: 'Acessibilidade', es: 'Accesibilidad'),
      icon: const Icon(Icons.accessibility_new_rounded),
      color: AppColors.textPrimary,
      onPressed: () => showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            tx(en: 'Accessibility', pt: 'Acessibilidade', es: 'Accesibilidad'),
                            style: TextStyle(color: AppColors.textPrimary, fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const AccessibilityPanel(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NoAnimation extends StatelessWidget {
  final Widget child;
  final String label;
  const NoAnimation({super.key, required this.child, required this.label});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      image: true,
      child: ListenableBuilder(
        listenable: AccessibilityService(),
        builder: (context, _) {
          final p = AccessibilityService().prefs;
          return TickerMode(enabled: !(p.freezeGifs || p.calmMode), child: child);
        },
      ),
    );
  }
}
