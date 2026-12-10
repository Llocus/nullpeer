import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/preferences/preferences_provider.dart';
import '../../../core/theme.dart';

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
  blue(Color(0xFF3D8BFF)),
  purple(Color(0xFFB388FF)),
  pink(Color(0xFFFF4FA3)),
  red(Color(0xFFFF5252)),
  orange(Color(0xFFFF9100)),
  yellow(Color(0xFFFFEA00)),
  green(Color(0xFF00E676));

  const AccentColorOption(this.color);

  final Color color;

  String get label => switch (this) {
    AccentColorOption.cyan => tx(en: 'Neon cyan', pt: 'Ciano neon', es: 'Cian neón'),
    AccentColorOption.blue => tx(en: 'Blue', pt: 'Azul', es: 'Azul'),
    AccentColorOption.purple => tx(en: 'Neon purple', pt: 'Roxo neon', es: 'Morado neón'),
    AccentColorOption.pink => tx(en: 'Pink', pt: 'Rosa', es: 'Rosa'),
    AccentColorOption.red => tx(en: 'Red', pt: 'Vermelho', es: 'Rojo'),
    AccentColorOption.orange => tx(en: 'Orange', pt: 'Laranja', es: 'Naranja'),
    AccentColorOption.yellow => tx(en: 'Yellow', pt: 'Amarelo', es: 'Amarillo'),
    AccentColorOption.green => tx(en: 'Neon green', pt: 'Verde neon', es: 'Verde neón'),
  };
}

enum AppFont {
  system(null),
  roboto('Roboto'),
  modern('SourceSans'),
  classic('LiberationSerif'),
  playfair('PlayfairDisplay'),
  caveat('Caveat'),
  orbitron('Orbitron'),
  bebas('BebasNeue'),
  mono('Hack');

  const AppFont(this.family);

  final String? family;

  String get label => switch (this) {
    AppFont.system => tx(en: 'System', pt: 'Do sistema', es: 'Del sistema'),
    AppFont.roboto => 'Roboto',
    AppFont.modern => tx(en: 'Modern', pt: 'Moderna', es: 'Moderna'),
    AppFont.classic => tx(en: 'Classic', pt: 'Clássica', es: 'Clásica'),
    AppFont.bebas => tx(en: 'Poster', pt: 'Cartaz', es: 'Cartel'),
    AppFont.playfair => tx(en: 'Elegant', pt: 'Elegante', es: 'Elegante'),
    AppFont.caveat => tx(en: 'Handwritten', pt: 'Manuscrita', es: 'Manuscrita'),
    AppFont.orbitron => tx(en: 'Futuristic', pt: 'Futurista', es: 'Futurista'),
    AppFont.mono => tx(en: 'Terminal', pt: 'Terminal', es: 'Terminal'),
  };

  double get scale => switch (this) {
    AppFont.caveat => 1.2,
    AppFont.orbitron => 0.9,
    AppFont.bebas => 1.15,
    _ => 1,
  };
}

enum PlayerSkin {
  classic,
  neon,
  minimal,
  glass;

  String get label => switch (this) {
    PlayerSkin.classic => tx(en: 'Classic', pt: 'Clássico', es: 'Clásico'),
    PlayerSkin.neon => 'Neon',
    PlayerSkin.minimal => tx(en: 'Minimal', pt: 'Minimalista', es: 'Minimalista'),
    PlayerSkin.glass => tx(en: 'Glass', pt: 'Vidro', es: 'Cristal'),
  };
}

enum AudioSkin {
  classic,
  neon,
  dots,
  minimal,
  gradient;

  String get label => switch (this) {
    AudioSkin.classic => tx(en: 'Classic', pt: 'Clássico', es: 'Clásico'),
    AudioSkin.neon => 'Neon',
    AudioSkin.dots => tx(en: 'Dots', pt: 'Bolinhas', es: 'Puntos'),
    AudioSkin.minimal => tx(en: 'Minimal', pt: 'Minimalista', es: 'Minimalista'),
    AudioSkin.gradient => tx(en: 'Gradient', pt: 'Degradê', es: 'Degradado'),
  };
}

enum ImageSkin {
  classic,
  clean,
  rounded,
  neon,
  polaroid;

  String get label => switch (this) {
    ImageSkin.classic => tx(en: 'Classic', pt: 'Clássico', es: 'Clásico'),
    ImageSkin.clean => tx(en: 'No frame', pt: 'Sem moldura', es: 'Sin marco'),
    ImageSkin.rounded => tx(en: 'Rounded', pt: 'Arredondado', es: 'Redondeado'),
    ImageSkin.neon => 'Neon',
    ImageSkin.polaroid => 'Polaroid',
  };
}

enum MediaSize {
  small(1),
  medium(1.3),
  large(1.65),
  huge(2);

  const MediaSize(this.scale);

  final double scale;

  String get label => switch (this) {
    MediaSize.small => tx(en: 'Small', pt: 'Pequeno', es: 'Pequeño'),
    MediaSize.medium => tx(en: 'Medium', pt: 'Médio', es: 'Mediano'),
    MediaSize.large => tx(en: 'Large', pt: 'Grande', es: 'Grande'),
    MediaSize.huge => tx(en: 'Huge', pt: 'Enorme', es: 'Enorme'),
  };
}

extension AppPaletteLabel on AppPalette {
  String get label => switch (id) {
    'amoled' => 'AMOLED',
    'midnight' => tx(en: 'Midnight', pt: 'Meia-noite', es: 'Medianoche'),
    'synthwave' => 'Synthwave',
    'forest' => tx(en: 'Forest', pt: 'Floresta', es: 'Bosque'),
    'light' => tx(en: 'Light', pt: 'Claro', es: 'Claro'),
    'paper' => tx(en: 'Paper', pt: 'Papel', es: 'Papel'),
    'sky' => tx(en: 'Sky', pt: 'Céu', es: 'Cielo'),
    'ocean' => tx(en: 'Ocean', pt: 'Oceano', es: 'Océano'),
    'grape' => tx(en: 'Grape', pt: 'Uva', es: 'Uva'),
    'ember' => tx(en: 'Ember', pt: 'Brasa', es: 'Brasa'),
    'matrix' => 'Matrix',
    'nord' => 'Nord',
    'mocha' => tx(en: 'Mocha', pt: 'Café', es: 'Café'),
    'rose' => tx(en: 'Rose', pt: 'Rosé', es: 'Rosa'),
    'mint' => tx(en: 'Mint', pt: 'Menta', es: 'Menta'),
    'lavender' => tx(en: 'Lavender', pt: 'Lavanda', es: 'Lavanda'),
    _ => tx(en: 'NullPeer dark', pt: 'NullPeer escuro', es: 'NullPeer oscuro'),
  };
}

class FriendStyle {
  const FriendStyle({this.background, this.font, this.bubble});

  final String? background;
  final AppFont? font;
  final Color? bubble;

  bool get isEmpty => background == null && font == null && bubble == null;

  FriendStyle copyWith({String? Function()? background, AppFont? Function()? font, Color? Function()? bubble}) => FriendStyle(
    background: background == null ? this.background : background(),
    font: font == null ? this.font : font(),
    bubble: bubble == null ? this.bubble : bubble(),
  );

  Map<String, Object?> toJson() => {'background': ?background, 'font': ?font?.name, 'bubble': ?bubble?.toARGB32()};

  static FriendStyle fromJson(Map<String, Object?> json) => FriendStyle(
    background: json['background'] as String?,
    font: AppFont.values.where((font) => font.name == json['font']).firstOrNull,
    bubble: switch (json['bubble']) {
      final int value => Color(value),
      _ => null,
    },
  );
}

class AppearanceSettings {
  const AppearanceSettings({
    this.accentColor = AccentColorOption.cyan,
    this.customAccent,
    this.spacing = MessageSpacing.normal,
    this.palette = AppPalette.neon,
    this.font = AppFont.system,
    this.chatBackground = 'none',
    this.backgroundDim = 0.35,
    this.player = PlayerSkin.classic,
    this.audio = AudioSkin.classic,
    this.image = ImageSkin.classic,
    this.mediaSize = MediaSize.medium,
    this.friends = const {},
  });

  final AccentColorOption accentColor;
  final Color? customAccent;
  final MessageSpacing spacing;
  final AppPalette palette;
  final AppFont font;
  final String chatBackground;
  final double backgroundDim;
  final PlayerSkin player;
  final AudioSkin audio;
  final ImageSkin image;
  final MediaSize mediaSize;
  final Map<String, FriendStyle> friends;

  Color get accent => customAccent ?? accentColor.color;

  FriendStyle friend(String peerId) => friends[peerId] ?? const FriendStyle();

  String backgroundFor(String peerId) => friends[peerId]?.background ?? chatBackground;

  AppFont fontFor(String peerId) => friends[peerId]?.font ?? font;

  AppearanceSettings copyWith({
    AccentColorOption? accentColor,
    Color? Function()? customAccent,
    MessageSpacing? spacing,
    AppPalette? palette,
    AppFont? font,
    String? chatBackground,
    double? backgroundDim,
    PlayerSkin? player,
    AudioSkin? audio,
    ImageSkin? image,
    MediaSize? mediaSize,
    Map<String, FriendStyle>? friends,
  }) => AppearanceSettings(
    accentColor: accentColor ?? this.accentColor,
    customAccent: customAccent == null ? this.customAccent : customAccent(),
    spacing: spacing ?? this.spacing,
    palette: palette ?? this.palette,
    font: font ?? this.font,
    chatBackground: chatBackground ?? this.chatBackground,
    backgroundDim: backgroundDim ?? this.backgroundDim,
    player: player ?? this.player,
    audio: audio ?? this.audio,
    image: image ?? this.image,
    mediaSize: mediaSize ?? this.mediaSize,
    friends: friends ?? this.friends,
  );

  String encodeTheme() => jsonEncode({
    'palette': palette.id,
    'accent': ?customAccent?.toARGB32(),
    'font': font.name,
    'background': chatBackground,
    'dim': backgroundDim,
    'player': player.name,
    'audio': audio.name,
    'image': image.name,
    'media': mediaSize.name,
    'friends': {for (final entry in friends.entries) entry.key: entry.value.toJson()},
  });
}

class AppearanceNotifier extends Notifier<AppearanceSettings> {
  static T _pick<T extends Enum>(List<T> values, String? name, T fallback) => values.where((value) => value.name == name).firstOrNull ?? fallback;

  final _changes = StreamController<void>.broadcast();
  int _at = 0;

  Stream<void> get localChanges => _changes.stream;

  int get updatedAt => _at;

  static AppearanceSettings _decode(AppearanceSettings base, Map<String, Object?> json) {
    final friends = json['friends'] is Map ? (json['friends'] as Map).cast<String, Object?>() : const <String, Object?>{};
    return base.copyWith(
      palette: AppPalette.byId(json['palette'] as String?),
      customAccent: () => switch (json['accent']) {
        final int value => Color(value).withAlpha(255),
        _ => null,
      },
      font: _pick(AppFont.values, json['font'] as String?, AppFont.system),
      chatBackground: json['background'] as String? ?? 'none',
      backgroundDim: (json['dim'] as num?)?.toDouble().clamp(0.0, 0.85),
      player: _pick(PlayerSkin.values, json['player'] as String?, PlayerSkin.classic),
      audio: _pick(AudioSkin.values, json['audio'] as String?, AudioSkin.classic),
      image: _pick(ImageSkin.values, json['image'] as String?, ImageSkin.classic),
      mediaSize: _pick(MediaSize.values, json['media'] as String?, MediaSize.medium),
      friends: {
        for (final entry in friends.entries)
          if (entry.value is Map) entry.key: FriendStyle.fromJson((entry.value as Map).cast<String, Object?>()),
      },
    );
  }

  @override
  AppearanceSettings build() {
    ref.onDispose(_changes.close);
    final preferences = ref.read(appPreferencesProvider);
    final base = AppearanceSettings(
      accentColor: _pick(AccentColorOption.values, preferences.accentColor, AccentColorOption.cyan),
      spacing: _pick(MessageSpacing.values, preferences.messageSpacing, MessageSpacing.normal),
    );
    final raw = preferences.themeSettings;
    if (raw == null) return base;
    try {
      final json = jsonDecode(raw) as Map<String, Object?>;
      _at = (json['at'] as num?)?.toInt() ?? 0;
      return _decode(base, json);
    } on Object {
      return base;
    }
  }

  Map<String, Object?> snapshot() => {
    'at': _at,
    'accentColor': state.accentColor.name,
    'spacing': state.spacing.name,
    'theme': jsonDecode(state.encodeTheme()),
  };

  Future<bool> applySnapshot(Map<String, Object?> snapshot) async {
    final at = snapshot['at'];
    final theme = snapshot['theme'];
    if (at is! int || at <= _at || theme is! Map) return false;
    try {
      final base = AppearanceSettings(
        accentColor: _pick(AccentColorOption.values, snapshot['accentColor'] as String?, state.accentColor),
        spacing: _pick(MessageSpacing.values, snapshot['spacing'] as String?, state.spacing),
      );
      state = _decode(base, theme.cast<String, Object?>());
    } on Object {
      return false;
    }
    _at = at;
    if (!ref.mounted) return false;
    final preferences = ref.read(appPreferencesProvider);
    await preferences.setAccentColor(state.accentColor.name);
    await preferences.setMessageSpacing(state.spacing.name);
    await _saveTheme(local: false);
    return true;
  }

  void refresh() {
    if (ref.mounted) state = state.copyWith();
  }

  Future<void> _saveTheme({bool local = true}) async {
    if (!ref.mounted) return;
    if (local) _at = math.max(_at + 1, DateTime.now().millisecondsSinceEpoch);
    final theme = jsonDecode(state.encodeTheme()) as Map<String, Object?>;
    await ref.read(appPreferencesProvider).setThemeSettings(jsonEncode({...theme, 'at': _at}));
    if (local && !_changes.isClosed) _changes.add(null);
  }

  Future<void> setAccentColor(AccentColorOption color) async {
    state = state.copyWith(accentColor: color, customAccent: () => null);
    await ref.read(appPreferencesProvider).setAccentColor(color.name);
    await _saveTheme();
  }

  Future<void> setCustomAccent(Color color) async {
    final preset = AccentColorOption.values.where((option) => option.color.toARGB32() == color.withAlpha(255).toARGB32()).firstOrNull;
    if (preset != null) return setAccentColor(preset);
    state = state.copyWith(customAccent: () => color.withAlpha(255));
    await _saveTheme();
  }

  Future<void> setSpacing(MessageSpacing spacing) async {
    state = state.copyWith(spacing: spacing);
    await ref.read(appPreferencesProvider).setMessageSpacing(spacing.name);
    await _saveTheme();
  }

  Future<void> setPalette(AppPalette palette) async {
    state = state.copyWith(palette: palette);
    await _saveTheme();
  }

  Future<void> setFont(AppFont font) async {
    state = state.copyWith(font: font);
    await _saveTheme();
  }

  Future<void> setChatBackground(String background) async {
    state = state.copyWith(chatBackground: background);
    await _saveTheme();
  }

  Future<void> setBackgroundDim(double dim) async {
    state = state.copyWith(backgroundDim: dim.clamp(0.0, 0.85));
    await _saveTheme();
  }

  Future<void> setPlayer(PlayerSkin player) async {
    state = state.copyWith(player: player);
    await _saveTheme();
  }

  Future<void> setAudio(AudioSkin audio) async {
    state = state.copyWith(audio: audio);
    await _saveTheme();
  }

  Future<void> setImage(ImageSkin image) async {
    state = state.copyWith(image: image);
    await _saveTheme();
  }

  Future<void> setMediaSize(MediaSize size) async {
    state = state.copyWith(mediaSize: size);
    await _saveTheme();
  }

  Future<void> setFriend(String peerId, FriendStyle style) async {
    final friends = {...state.friends};
    if (style.isEmpty) {
      friends.remove(peerId);
    } else {
      friends[peerId] = style;
    }
    state = state.copyWith(friends: friends);
    await _saveTheme();
  }

  Future<void> reset() async {
    state = AppearanceSettings(spacing: state.spacing, friends: state.friends);
    await ref.read(appPreferencesProvider).setAccentColor(state.accentColor.name);
    await _saveTheme();
  }
}

final appearanceProvider = NotifierProvider<AppearanceNotifier, AppearanceSettings>(AppearanceNotifier.new);

final playerSkinProvider = Provider<PlayerSkin>((ref) {
  try {
    return ref.watch(appearanceProvider.select((look) => look.player));
  } on Object {
    return PlayerSkin.classic;
  }
});

final audioSkinProvider = Provider<AudioSkin>((ref) {
  try {
    return ref.watch(appearanceProvider.select((look) => look.audio));
  } on Object {
    return AudioSkin.classic;
  }
});

final imageSkinProvider = Provider<ImageSkin>((ref) {
  try {
    return ref.watch(appearanceProvider.select((look) => look.image));
  } on Object {
    return ImageSkin.classic;
  }
});

final mediaScaleProvider = Provider<double>((ref) {
  try {
    return ref.watch(appearanceProvider.select((look) => look.mediaSize.scale));
  } on Object {
    return MediaSize.medium.scale;
  }
});
