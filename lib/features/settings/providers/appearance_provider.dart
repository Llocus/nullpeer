import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/preferences/preferences_provider.dart';

enum MessageSpacing {
  compact(4),
  normal(12),
  comfortable(20);

  const MessageSpacing(this.gap);

  final double gap;

  String get label => switch (this) {
    MessageSpacing.compact => tx(en: 'Compact', pt: 'Compacto', es: 'Compacto'),
    MessageSpacing.normal => tx(en: 'Standard', pt: 'Padrão', es: 'Estándar'),
    MessageSpacing.comfortable => tx(en: 'Comfortable', pt: 'Confortável', es: 'Cómodo'),
  };
}

enum AccentColorOption {
  cyan(Color(0xFF00E5FF)),
  purple(Color(0xFFB388FF)),
  green(Color(0xFF00E676)),
  yellow(Color(0xFFFFEA00));

  const AccentColorOption(this.color);

  final Color color;

  String get label => switch (this) {
    AccentColorOption.cyan => tx(en: 'Neon cyan', pt: 'Ciano neon', es: 'Cian neón'),
    AccentColorOption.purple => tx(en: 'Neon purple', pt: 'Roxo neon', es: 'Morado neón'),
    AccentColorOption.green => tx(en: 'Neon green', pt: 'Verde neon', es: 'Verde neón'),
    AccentColorOption.yellow => tx(en: 'Yellow', pt: 'Amarelo', es: 'Amarillo'),
  };
}

class AppearanceSettings {
  const AppearanceSettings({this.accentColor = AccentColorOption.cyan, this.spacing = MessageSpacing.normal});

  final AccentColorOption accentColor;
  final MessageSpacing spacing;

  AppearanceSettings copyWith({AccentColorOption? accentColor, MessageSpacing? spacing}) =>
      AppearanceSettings(accentColor: accentColor ?? this.accentColor, spacing: spacing ?? this.spacing);
}

class AppearanceNotifier extends Notifier<AppearanceSettings> {
  static T _pick<T extends Enum>(List<T> values, String? name, T fallback) => values.where((value) => value.name == name).firstOrNull ?? fallback;

  @override
  AppearanceSettings build() {
    final preferences = ref.read(appPreferencesProvider);
    return AppearanceSettings(
      accentColor: _pick(AccentColorOption.values, preferences.accentColor, AccentColorOption.cyan),
      spacing: _pick(MessageSpacing.values, preferences.messageSpacing, MessageSpacing.normal),
    );
  }

  Future<void> setAccentColor(AccentColorOption color) async {
    state = state.copyWith(accentColor: color);
    await ref.read(appPreferencesProvider).setAccentColor(color.name);
  }

  Future<void> setSpacing(MessageSpacing spacing) async {
    state = state.copyWith(spacing: spacing);
    await ref.read(appPreferencesProvider).setMessageSpacing(spacing.name);
  }
}

final appearanceProvider = NotifierProvider<AppearanceNotifier, AppearanceSettings>(AppearanceNotifier.new);
