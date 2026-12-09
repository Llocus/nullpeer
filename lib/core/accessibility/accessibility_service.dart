import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

@immutable
class AccessibilityPrefs {
  final double textScale;

  final bool boldText;

  final bool highContrast;

  final bool doNotRelyOnColor;

  final bool reduceMotion;

  final bool freezeGifs;

  final bool calmMode;

  final bool largeTargets;

  const AccessibilityPrefs({
    this.textScale = 0,
    this.boldText = false,
    this.highContrast = false,
    this.doNotRelyOnColor = true,
    this.reduceMotion = false,
    this.calmMode = false,
    this.freezeGifs = false,
    this.largeTargets = false,
  });

  static const List<double> availableScales = [0, 1.0, 1.25, 1.5, 2.0];

  AccessibilityPrefs copyWith({
    double? textScale,
    bool? boldText,
    bool? highContrast,
    bool? doNotRelyOnColor,
    bool? reduceMotion,
    bool? calmMode,
    bool? freezeGifs,
    bool? largeTargets,
  }) => AccessibilityPrefs(
    textScale: textScale ?? this.textScale,
    boldText: boldText ?? this.boldText,
    highContrast: highContrast ?? this.highContrast,
    doNotRelyOnColor: doNotRelyOnColor ?? this.doNotRelyOnColor,
    reduceMotion: reduceMotion ?? this.reduceMotion,
    calmMode: calmMode ?? this.calmMode,
    freezeGifs: freezeGifs ?? this.freezeGifs,
    largeTargets: largeTargets ?? this.largeTargets,
  );

  Map<String, dynamic> toJson() => {
    'text_scale': textScale,
    'bold_text': boldText,
    'high_contrast': highContrast,
    'do_not_rely_on_color': doNotRelyOnColor,
    'reduce_motion': reduceMotion,
    'calm_mode': calmMode,
    'freeze_gifs': freezeGifs,
    'large_targets': largeTargets,
  };

  factory AccessibilityPrefs.fromJson(Map<String, dynamic> j) {
    double scale = (j['text_scale'] as num?)?.toDouble() ?? 0;
    if (!availableScales.contains(scale)) scale = 0;
    return AccessibilityPrefs(
      textScale: scale,
      boldText: j['bold_text'] == true,
      highContrast: j['high_contrast'] == true,
      doNotRelyOnColor: j['do_not_rely_on_color'] != false,
      reduceMotion: j['reduce_motion'] == true,
      calmMode: j['calm_mode'] == true,
      freezeGifs: j['freeze_gifs'] == true,
      largeTargets: j['large_targets'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AccessibilityPrefs &&
      other.textScale == textScale &&
      other.boldText == boldText &&
      other.highContrast == highContrast &&
      other.doNotRelyOnColor == doNotRelyOnColor &&
      other.reduceMotion == reduceMotion &&
      other.calmMode == calmMode &&
      other.freezeGifs == freezeGifs &&
      other.largeTargets == largeTargets;

  @override
  int get hashCode => Object.hash(textScale, boldText, highContrast, doNotRelyOnColor, reduceMotion, calmMode, freezeGifs, largeTargets);

  MediaQueryData applyTo(MediaQueryData base) {
    final systemScale = base.textScaler.scale(1.0);
    final scale = (textScale == 0 ? systemScale : textScale).clamp(0.8, 2.0);
    return base.copyWith(
      textScaler: TextScaler.linear(scale.toDouble()),
      boldText: base.boldText || boldText,
      highContrast: base.highContrast || highContrast,
      disableAnimations: freezeGifs || calmMode,
    );
  }

  bool get silenceInterface => calmMode;

  double get minTargetSize => largeTargets ? 56 : 48;
}

class AccessibilityService extends ChangeNotifier {
  static final AccessibilityService _instance = AccessibilityService._internal();
  factory AccessibilityService() => _instance;
  AccessibilityService._internal();

  AccessibilityPrefs _prefs = const AccessibilityPrefs();
  AccessibilityPrefs get prefs => _prefs;

  static const _storageKey = 'nullpeer.accessibility';

  Future<void> load() async {
    final raw = (await SharedPreferences.getInstance()).getString(_storageKey);
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        _prefs = AccessibilityPrefs.fromJson(decoded);
        notifyListeners();
      }
    } on FormatException {
      return;
    }
  }

  void vibrate({bool strong = false}) {
    if (_prefs.silenceInterface) return;
    if (strong) {
      HapticFeedback.mediumImpact();
    } else {
      HapticFeedback.lightImpact();
    }
  }

  Future<void> set(AccessibilityPrefs newPrefs) async {
    if (newPrefs == _prefs) return;
    _prefs = newPrefs;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setString(_storageKey, jsonEncode(newPrefs.toJson()));
  }
}

double contrastRatio(Color a, Color b) {
  double lum(Color c) {
    double channel(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
  }

  final la = lum(a), lb = lum(b);
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}
