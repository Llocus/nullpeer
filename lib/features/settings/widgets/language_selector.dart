import 'package:flutter/material.dart';

import '../../../core/i18n/translations.dart';

class LanguageSelector extends StatelessWidget {
  const LanguageSelector({super.key});

  @override
  Widget build(BuildContext context) {
    return DropdownButton<AppLanguage>(
      key: const ValueKey('settings_language'),
      isExpanded: true,
      value: I18n.instance.preference,
      items: [
        DropdownMenuItem(
          value: AppLanguage.auto,
          child: Text(tx(en: 'Automatic (system)', pt: 'Automático (do sistema)', es: 'Automático (del sistema)')),
        ),
        const DropdownMenuItem(value: AppLanguage.portuguese, child: Text('Português')),
        const DropdownMenuItem(value: AppLanguage.english, child: Text('English')),
        const DropdownMenuItem(value: AppLanguage.spanish, child: Text('Español')),
      ],
      onChanged: (value) {
        if (value != null) I18n.instance.setPreference(value);
      },
    );
  }
}
