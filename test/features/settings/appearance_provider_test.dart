import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/core/preferences/preferences_provider.dart';
import 'package:nullpeer/features/settings/providers/appearance_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('appearance choices survive a restart', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = AppPreferences(await SharedPreferences.getInstance());
    final first = ProviderContainer(overrides: [appPreferencesProvider.overrideWithValue(preferences)]);
    expect(first.read(appearanceProvider).accentColor, AccentColorOption.cyan);
    await first.read(appearanceProvider.notifier).setAccentColor(AccentColorOption.purple);
    await first.read(appearanceProvider.notifier).setSpacing(MessageSpacing.compact);
    first.dispose();
    final second = ProviderContainer(overrides: [appPreferencesProvider.overrideWithValue(preferences)]);
    expect(second.read(appearanceProvider).accentColor, AccentColorOption.purple);
    expect(second.read(appearanceProvider).spacing, MessageSpacing.compact);
    second.dispose();
  });

  test('unknown stored values fall back to the defaults', () async {
    SharedPreferences.setMockInitialValues({'nullpeer.accent_color': 'pink', 'nullpeer.message_spacing': 'huge'});
    final preferences = AppPreferences(await SharedPreferences.getInstance());
    final container = ProviderContainer(overrides: [appPreferencesProvider.overrideWithValue(preferences)]);
    expect(container.read(appearanceProvider).accentColor, AccentColorOption.cyan);
    expect(container.read(appearanceProvider).spacing, MessageSpacing.normal);
    container.dispose();
  });
}
