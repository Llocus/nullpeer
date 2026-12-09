import 'package:flutter/material.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';

class MobileMenu extends StatelessWidget {
  const MobileMenu({super.key, required this.onSettings, required this.onLibrary, required this.onDownloads, required this.onApps});

  final VoidCallback onSettings;
  final VoidCallback onLibrary;
  final VoidCallback onDownloads;
  final VoidCallback onApps;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _MenuCard(
          itemKey: 'menu_settings',
          icon: Icons.settings_rounded,
          title: tx(en: 'Settings', pt: 'Configurações', es: 'Configuración'),
          description: tx(
            en: 'Account, privacy, appearance and accessibility',
            pt: 'Conta, privacidade, aparência e acessibilidade',
            es: 'Cuenta, privacidad, apariencia y accesibilidad',
          ),
          onTap: onSettings,
        ),
        const SizedBox(height: 12),
        _MenuCard(
          itemKey: 'menu_library',
          icon: Icons.perm_media_rounded,
          title: tx(en: 'Media', pt: 'Mídias', es: 'Medios'),
          description: tx(
            en: 'Photos, videos, audio and files from your chats',
            pt: 'Fotos, vídeos, áudios e arquivos das suas conversas',
            es: 'Fotos, videos, audios y archivos de tus chats',
          ),
          onTap: onLibrary,
        ),
        const SizedBox(height: 12),
        _MenuCard(
          itemKey: 'menu_downloads',
          icon: Icons.download_rounded,
          title: tx(en: 'Downloads', pt: 'Downloads', es: 'Descargas'),
          description: tx(
            en: 'Files coming from your friends right now',
            pt: 'Arquivos chegando dos seus amigos agora',
            es: 'Archivos que llegan de tus amigos ahora',
          ),
          onTap: onDownloads,
        ),
        const SizedBox(height: 12),
        _MenuCard(
          itemKey: 'menu_apps',
          icon: Icons.apps_rounded,
          title: tx(en: 'Apps', pt: 'Apps', es: 'Apps'),
          description: tx(en: 'Word of the day, Sudoku and more', pt: 'Termo do dia, Sudoku e mais', es: 'Palabra del día, Sudoku y más'),
          onTap: onApps,
        ),
      ],
    );
  }
}

class _MenuCard extends StatelessWidget {
  const _MenuCard({required this.itemKey, required this.icon, required this.title, required this.description, required this.onTap});

  final String itemKey;
  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$title. $description',
      excludeSemantics: true,
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: ValueKey(itemKey),
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 76),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Icon(icon, color: AppColors.neonCyan, size: 28),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 3),
                        Text(description, style: const TextStyle(color: AppColors.textMuted, fontSize: 13)),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
