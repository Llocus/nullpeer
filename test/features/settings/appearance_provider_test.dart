import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/core/preferences/preferences_provider.dart';
import 'package:nullpeer/core/theme.dart';
import 'package:nullpeer/features/settings/providers/appearance_provider.dart';
import 'package:flutter/material.dart';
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
    SharedPreferences.setMockInitialValues({'nullpeer.accent_color': 'magenta', 'nullpeer.message_spacing': 'huge'});
    final preferences = AppPreferences(await SharedPreferences.getInstance());
    final container = ProviderContainer(overrides: [appPreferencesProvider.overrideWithValue(preferences)]);
    expect(container.read(appearanceProvider).accentColor, AccentColorOption.cyan);
    expect(container.read(appearanceProvider).spacing, MessageSpacing.normal);
    container.dispose();
  });

  test('themes, fonts, backgrounds, player and per-friend styles survive a restart', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = AppPreferences(await SharedPreferences.getInstance());
    final first = ProviderContainer(overrides: [appPreferencesProvider.overrideWithValue(preferences)]);
    final notifier = first.read(appearanceProvider.notifier);
    await notifier.setPalette(AppPalette.paper);
    await notifier.setFont(AppFont.caveat);
    await notifier.setChatBackground('ghosts');
    await notifier.setBackgroundDim(0.5);
    await notifier.setPlayer(PlayerSkin.neon);
    await notifier.setFriend('friend-1', const FriendStyle(background: 'stars', font: AppFont.mono, bubble: Color(0xFFFF4FA3)));
    first.dispose();
    final second = ProviderContainer(overrides: [appPreferencesProvider.overrideWithValue(preferences)]);
    final look = second.read(appearanceProvider);
    expect(look.palette.id, 'paper');
    expect(look.palette.isLight, isTrue);
    expect(look.font, AppFont.caveat);
    expect(look.backgroundFor('friend-1'), 'stars');
    expect(look.backgroundFor('friend-2'), 'ghosts');
    expect(look.fontFor('friend-1'), AppFont.mono);
    expect(look.friend('friend-1').bubble, const Color(0xFFFF4FA3));
    expect(look.backgroundDim, 0.5);
    expect(second.read(playerSkinProvider), PlayerSkin.neon);
    await second.read(appearanceProvider.notifier).setFriend('friend-1', const FriendStyle());
    expect(second.read(appearanceProvider).friends, isEmpty);
    await second.read(appearanceProvider.notifier).reset();
    expect(second.read(appearanceProvider).palette.id, 'neon');
    second.dispose();
  });

  test('the light palette switches the app colors and the theme brightness', () {
    final theme = AppTheme.build(palette: AppPalette.light, accent: const Color(0xFF00E5FF));
    expect(theme.brightness, Brightness.light);
    expect(AppColors.textPrimary, AppPalette.light.textPrimary);
    expect(AppColors.background, AppPalette.light.background);
    AppTheme.dark();
    expect(AppColors.textPrimary, Colors.white);
  });

  test('a custom accent color survives a restart and a preset clears it', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = AppPreferences(await SharedPreferences.getInstance());
    final first = ProviderContainer(overrides: [appPreferencesProvider.overrideWithValue(preferences)]);
    await first.read(appearanceProvider.notifier).setCustomAccent(const Color(0xFF12AB34));
    expect(first.read(appearanceProvider).accent, const Color(0xFF12AB34));
    first.dispose();
    final second = ProviderContainer(overrides: [appPreferencesProvider.overrideWithValue(preferences)]);
    expect(second.read(appearanceProvider).accent, const Color(0xFF12AB34));
    await second.read(appearanceProvider.notifier).setAccentColor(AccentColorOption.pink);
    expect(second.read(appearanceProvider).accent, AccentColorOption.pink.color);
    second.dispose();
    final third = ProviderContainer(overrides: [appPreferencesProvider.overrideWithValue(preferences)]);
    expect(third.read(appearanceProvider).customAccent, isNull);
    third.dispose();
  });

  test('every palette has a unique id and a readable text color', () {
    expect(AppPalette.all.map((palette) => palette.id).toSet(), hasLength(AppPalette.all.length));
    for (final palette in AppPalette.all) {
      final contrast = (palette.textPrimary.computeLuminance() - palette.chatBackground.computeLuminance()).abs();
      expect(contrast, greaterThan(0.6), reason: palette.id);
      expect(AppPalette.byId(palette.id), palette);
    }
  });

  test('voice message look, photo look and media size survive a restart', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = AppPreferences(await SharedPreferences.getInstance());
    final first = ProviderContainer(overrides: [appPreferencesProvider.overrideWithValue(preferences)]);
    final notifier = first.read(appearanceProvider.notifier);
    await notifier.setAudio(AudioSkin.neon);
    await notifier.setImage(ImageSkin.polaroid);
    await notifier.setMediaSize(MediaSize.large);
    first.dispose();
    final second = ProviderContainer(overrides: [appPreferencesProvider.overrideWithValue(preferences)]);
    expect(second.read(audioSkinProvider), AudioSkin.neon);
    expect(second.read(imageSkinProvider), ImageSkin.polaroid);
    expect(second.read(mediaScaleProvider), MediaSize.large.scale);
    await second.read(appearanceProvider.notifier).reset();
    expect(second.read(mediaScaleProvider), MediaSize.medium.scale);
    second.dispose();
  });
}
