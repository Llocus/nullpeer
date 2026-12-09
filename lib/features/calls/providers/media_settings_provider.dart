import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/preferences/preferences_provider.dart';
import '../models/media_settings.dart';
import '../services/noise_reduction.dart';

class MediaSettingsController extends Notifier<MediaSettings> {
  @override
  MediaSettings build() => MediaSettings.decode(ref.read(appPreferencesProvider).mediaSettings);

  Future<void> update(MediaSettings Function(MediaSettings current) change) async {
    final next = change(state);
    final noiseChanged = next.noise != state.noise;
    state = next;
    if (noiseChanged) await noiseReduction.apply(next);
    await ref.read(appPreferencesProvider).setMediaSettings(next.encode());
  }
}

final mediaSettingsProvider = NotifierProvider<MediaSettingsController, MediaSettings>(MediaSettingsController.new);
