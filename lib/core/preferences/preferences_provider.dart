import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_preferences.dart';

final appPreferencesProvider = Provider<AppPreferences>((ref) => throw StateError('AppPreferences must be loaded before the app starts'));
