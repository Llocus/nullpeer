import 'package:flutter/material.dart';

class AppPalette {
  const AppPalette({
    required this.id,
    required this.brightness,
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.serverBackground,
    required this.sidePanel,
    required this.mainBackground,
    required this.chatBackground,
    required this.bubbleFriend,
    required this.dialogBackground,
    required this.border,
    required this.searchField,
    required this.menuText,
    required this.menuIcon,
    required this.attachmentBackground,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
  });

  final String id;
  final Brightness brightness;
  final Color background;
  final Color surface;
  final Color surfaceElevated;
  final Color serverBackground;
  final Color sidePanel;
  final Color mainBackground;
  final Color chatBackground;
  final Color bubbleFriend;
  final Color dialogBackground;
  final Color border;
  final Color searchField;
  final Color menuText;
  final Color menuIcon;
  final Color attachmentBackground;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;

  bool get isLight => brightness == Brightness.light;

  static const neon = AppPalette(
    id: 'neon',
    brightness: Brightness.dark,
    background: Color(0xFF0D1117),
    surface: Color(0xFF161B22),
    surfaceElevated: Color(0xFF1E1F22),
    serverBackground: Color(0xFF0F0F0F),
    sidePanel: Color(0xFF141414),
    mainBackground: Color(0xFF1B1B1B),
    chatBackground: Color(0xFF1E1E1E),
    bubbleFriend: Color(0xFF232323),
    dialogBackground: Color(0xFF2B2D31),
    border: Color(0xFF2A2A2A),
    searchField: Color(0xFF101010),
    menuText: Color(0xFFDBDEE1),
    menuIcon: Color(0xFFB5BAC1),
    attachmentBackground: Color(0xFF2C2C2C),
    textPrimary: Colors.white,
    textSecondary: Color(0xFF8B93A0),
    textMuted: Color(0xFF999999),
  );

  static const amoled = AppPalette(
    id: 'amoled',
    brightness: Brightness.dark,
    background: Color(0xFF000000),
    surface: Color(0xFF0A0A0A),
    surfaceElevated: Color(0xFF111111),
    serverBackground: Color(0xFF000000),
    sidePanel: Color(0xFF050505),
    mainBackground: Color(0xFF000000),
    chatBackground: Color(0xFF000000),
    bubbleFriend: Color(0xFF161616),
    dialogBackground: Color(0xFF121212),
    border: Color(0xFF222222),
    searchField: Color(0xFF0D0D0D),
    menuText: Color(0xFFE4E4E4),
    menuIcon: Color(0xFFB0B0B0),
    attachmentBackground: Color(0xFF1A1A1A),
    textPrimary: Colors.white,
    textSecondary: Color(0xFF9A9A9A),
    textMuted: Color(0xFF8A8A8A),
  );

  static const midnight = AppPalette(
    id: 'midnight',
    brightness: Brightness.dark,
    background: Color(0xFF0A1022),
    surface: Color(0xFF111A33),
    surfaceElevated: Color(0xFF17213F),
    serverBackground: Color(0xFF070C1A),
    sidePanel: Color(0xFF0C142A),
    mainBackground: Color(0xFF0F1830),
    chatBackground: Color(0xFF101A34),
    bubbleFriend: Color(0xFF1A2648),
    dialogBackground: Color(0xFF18233F),
    border: Color(0xFF24305A),
    searchField: Color(0xFF0A1226),
    menuText: Color(0xFFDCE4FF),
    menuIcon: Color(0xFFA9B6DD),
    attachmentBackground: Color(0xFF1C2850),
    textPrimary: Color(0xFFF3F6FF),
    textSecondary: Color(0xFF94A3CF),
    textMuted: Color(0xFF8391BB),
  );

  static const synthwave = AppPalette(
    id: 'synthwave',
    brightness: Brightness.dark,
    background: Color(0xFF140B24),
    surface: Color(0xFF1D1033),
    surfaceElevated: Color(0xFF26163F),
    serverBackground: Color(0xFF0F081C),
    sidePanel: Color(0xFF180D2B),
    mainBackground: Color(0xFF1A0F2E),
    chatBackground: Color(0xFF1C1030),
    bubbleFriend: Color(0xFF2A1A45),
    dialogBackground: Color(0xFF261640),
    border: Color(0xFF3A2560),
    searchField: Color(0xFF120A20),
    menuText: Color(0xFFF1E4FF),
    menuIcon: Color(0xFFC9B3E8),
    attachmentBackground: Color(0xFF2D1B4A),
    textPrimary: Color(0xFFFFF5FF),
    textSecondary: Color(0xFFB59BD6),
    textMuted: Color(0xFFA088C2),
  );

  static const forest = AppPalette(
    id: 'forest',
    brightness: Brightness.dark,
    background: Color(0xFF0B1410),
    surface: Color(0xFF111E18),
    surfaceElevated: Color(0xFF17271F),
    serverBackground: Color(0xFF08100C),
    sidePanel: Color(0xFF0E1914),
    mainBackground: Color(0xFF101B16),
    chatBackground: Color(0xFF121E18),
    bubbleFriend: Color(0xFF1B2C23),
    dialogBackground: Color(0xFF1A2A22),
    border: Color(0xFF26392F),
    searchField: Color(0xFF0A130F),
    menuText: Color(0xFFDDEFE4),
    menuIcon: Color(0xFFA8C4B3),
    attachmentBackground: Color(0xFF1E3127),
    textPrimary: Color(0xFFF2FBF5),
    textSecondary: Color(0xFF93AE9F),
    textMuted: Color(0xFF82A08F),
  );

  static const light = AppPalette(
    id: 'light',
    brightness: Brightness.light,
    background: Color(0xFFF3F5F9),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFF0F2F6),
    serverBackground: Color(0xFFE6E9EF),
    sidePanel: Color(0xFFEDF0F4),
    mainBackground: Color(0xFFF8F9FB),
    chatBackground: Color(0xFFF4F6F9),
    bubbleFriend: Color(0xFFE8ECF1),
    dialogBackground: Color(0xFFFFFFFF),
    border: Color(0xFFD7DDE5),
    searchField: Color(0xFFE6EAF0),
    menuText: Color(0xFF262B33),
    menuIcon: Color(0xFF59626F),
    attachmentBackground: Color(0xFFE3E8EE),
    textPrimary: Color(0xFF12161D),
    textSecondary: Color(0xFF4A5361),
    textMuted: Color(0xFF677080),
  );

  static const paper = AppPalette(
    id: 'paper',
    brightness: Brightness.light,
    background: Color(0xFFF6F0E4),
    surface: Color(0xFFFFFBF2),
    surfaceElevated: Color(0xFFF1E9DA),
    serverBackground: Color(0xFFE9DFCC),
    sidePanel: Color(0xFFEFE6D5),
    mainBackground: Color(0xFFFAF5EB),
    chatBackground: Color(0xFFF7F0E2),
    bubbleFriend: Color(0xFFEDE3D0),
    dialogBackground: Color(0xFFFFFBF2),
    border: Color(0xFFDCCFB6),
    searchField: Color(0xFFEDE4D2),
    menuText: Color(0xFF3A2F22),
    menuIcon: Color(0xFF6E604C),
    attachmentBackground: Color(0xFFE8DCC5),
    textPrimary: Color(0xFF2B2117),
    textSecondary: Color(0xFF66563F),
    textMuted: Color(0xFF7E6E57),
  );

  static const sky = AppPalette(
    id: 'sky',
    brightness: Brightness.light,
    background: Color(0xFFEAF4FF),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFE3EEFB),
    serverBackground: Color(0xFFD6E6F8),
    sidePanel: Color(0xFFE1EDFA),
    mainBackground: Color(0xFFF2F8FF),
    chatBackground: Color(0xFFEDF5FF),
    bubbleFriend: Color(0xFFDCE9F8),
    dialogBackground: Color(0xFFFFFFFF),
    border: Color(0xFFC6D8EE),
    searchField: Color(0xFFDCE8F6),
    menuText: Color(0xFF1C2B40),
    menuIcon: Color(0xFF4D6385),
    attachmentBackground: Color(0xFFD4E3F5),
    textPrimary: Color(0xFF0F1B2D),
    textSecondary: Color(0xFF41567A),
    textMuted: Color(0xFF5D7090),
  );

  static const ocean = AppPalette(
    id: 'ocean',
    brightness: Brightness.dark,
    background: Color(0xFF09181E),
    surface: Color(0xFF0D242B),
    surfaceElevated: Color(0xFF0F2C35),
    serverBackground: Color(0xFF061216),
    sidePanel: Color(0xFF0A1C22),
    mainBackground: Color(0xFF0B2128),
    chatBackground: Color(0xFF0D252D),
    bubbleFriend: Color(0xFF12343F),
    dialogBackground: Color(0xFF11313B),
    border: Color(0xFF163E4B),
    searchField: Color(0xFF07151A),
    menuText: Color(0xFFD7E1E4),
    menuIcon: Color(0xFFA0C3CF),
    attachmentBackground: Color(0xFF143743),
    textPrimary: Color(0xFFF6F8F9),
    textSecondary: Color(0xFF7EAEBE),
    textMuted: Color(0xFF71A6B7),
  );

  static const grape = AppPalette(
    id: 'grape',
    brightness: Brightness.dark,
    background: Color(0xFF120C1A),
    surface: Color(0xFF1A1226),
    surfaceElevated: Color(0xFF20162E),
    serverBackground: Color(0xFF0D0913),
    sidePanel: Color(0xFF140E1D),
    mainBackground: Color(0xFF181122),
    chatBackground: Color(0xFF1C1328),
    bubbleFriend: Color(0xFF261B37),
    dialogBackground: Color(0xFF241934),
    border: Color(0xFF2E1F41),
    searchField: Color(0xFF100B16),
    menuText: Color(0xFFDDDAE2),
    menuIcon: Color(0xFFB5A9C7),
    attachmentBackground: Color(0xFF291C3B),
    textPrimary: Color(0xFFF7F6F8),
    textSecondary: Color(0xFF9B8AB2),
    textMuted: Color(0xFF907DAA),
  );

  static const ember = AppPalette(
    id: 'ember',
    brightness: Brightness.dark,
    background: Color(0xFF1A0F0C),
    surface: Color(0xFF261612),
    surfaceElevated: Color(0xFF2E1B16),
    serverBackground: Color(0xFF130B09),
    sidePanel: Color(0xFF1D110E),
    mainBackground: Color(0xFF221411),
    chatBackground: Color(0xFF281713),
    bubbleFriend: Color(0xFF37201B),
    dialogBackground: Color(0xFF341E19),
    border: Color(0xFF41261F),
    searchField: Color(0xFF160D0B),
    menuText: Color(0xFFE2DBDA),
    menuIcon: Color(0xFFC7AFA9),
    attachmentBackground: Color(0xFF3B221C),
    textPrimary: Color(0xFFF8F7F6),
    textSecondary: Color(0xFFB2928A),
    textMuted: Color(0xFFAA867D),
  );

  static const matrix = AppPalette(
    id: 'matrix',
    brightness: Brightness.dark,
    background: Color(0xFF0B1C0D),
    surface: Color(0xFF0F2914),
    surfaceElevated: Color(0xFF133218),
    serverBackground: Color(0xFF08140A),
    sidePanel: Color(0xFF0C1F0F),
    mainBackground: Color(0xFF0E2512),
    chatBackground: Color(0xFF102B15),
    bubbleFriend: Color(0xFF163B1D),
    dialogBackground: Color(0xFF15371B),
    border: Color(0xFF1B4622),
    searchField: Color(0xFF09180C),
    menuText: Color(0xFFD9E3DA),
    menuIcon: Color(0xFFA4CBAB),
    attachmentBackground: Color(0xFF183F1E),
    textPrimary: Color(0xFFF6F9F7),
    textSecondary: Color(0xFF84B88D),
    textMuted: Color(0xFF77B181),
  );

  static const nord = AppPalette(
    id: 'nord',
    brightness: Brightness.dark,
    background: Color(0xFF101217),
    surface: Color(0xFF171A21),
    surfaceElevated: Color(0xFF1C2029),
    serverBackground: Color(0xFF0C0D11),
    sidePanel: Color(0xFF12141A),
    mainBackground: Color(0xFF15181E),
    chatBackground: Color(0xFF181C23),
    bubbleFriend: Color(0xFF212630),
    dialogBackground: Color(0xFF1F242D),
    border: Color(0xFF282E39),
    searchField: Color(0xFF0E1014),
    menuText: Color(0xFFDCDDE0),
    menuIcon: Color(0xFFB0B5BF),
    attachmentBackground: Color(0xFF242933),
    textPrimary: Color(0xFFF7F7F8),
    textSecondary: Color(0xFF949BA9),
    textMuted: Color(0xFF88909F),
  );

  static const mocha = AppPalette(
    id: 'mocha',
    brightness: Brightness.dark,
    background: Color(0xFF17130F),
    surface: Color(0xFF221C16),
    surfaceElevated: Color(0xFF2A221B),
    serverBackground: Color(0xFF110E0B),
    sidePanel: Color(0xFF1A1511),
    mainBackground: Color(0xFF1F1914),
    chatBackground: Color(0xFF241D17),
    bubbleFriend: Color(0xFF322820),
    dialogBackground: Color(0xFF2F261E),
    border: Color(0xFF3B3026),
    searchField: Color(0xFF14100D),
    menuText: Color(0xFFE0DEDB),
    menuIcon: Color(0xFFC1B7AE),
    attachmentBackground: Color(0xFF352B22),
    textPrimary: Color(0xFFF8F7F7),
    textSecondary: Color(0xFFAB9D91),
    textMuted: Color(0xFFA29386),
  );

  static const rose = AppPalette(
    id: 'rose',
    brightness: Brightness.light,
    background: Color(0xFFF9E7ED),
    surface: Color(0xFFFDF9FA),
    surfaceElevated: Color(0xFFF6DAE3),
    serverBackground: Color(0xFFF2CAD7),
    sidePanel: Color(0xFFF5D6E0),
    mainBackground: Color(0xFFFBF1F4),
    chatBackground: Color(0xFFFAEBF0),
    bubbleFriend: Color(0xFFF3CEDA),
    dialogBackground: Color(0xFFFDF9FA),
    border: Color(0xFFEDB6C8),
    searchField: Color(0xFFF4D2DD),
    menuText: Color(0xFF3E282F),
    menuIcon: Color(0xFF92455E),
    attachmentBackground: Color(0xFFF1C6D4),
    textPrimary: Color(0xFF25181C),
    textSecondary: Color(0xFF7D3B51),
    textMuted: Color(0xFF9C4965),
  );

  static const mint = AppPalette(
    id: 'mint',
    brightness: Brightness.light,
    background: Color(0xFFEAF6F0),
    surface: Color(0xFFFAFDFB),
    surfaceElevated: Color(0xFFDFF1E8),
    serverBackground: Color(0xFFD1EBDE),
    sidePanel: Color(0xFFDBF0E6),
    mainBackground: Color(0xFFF3FAF6),
    chatBackground: Color(0xFFEDF7F2),
    bubbleFriend: Color(0xFFD4EDE0),
    dialogBackground: Color(0xFFFAFDFB),
    border: Color(0xFFBFE3D1),
    searchField: Color(0xFFD8EEE3),
    menuText: Color(0xFF2C3A33),
    menuIcon: Color(0xFF51856B),
    attachmentBackground: Color(0xFFCDEADB),
    textPrimary: Color(0xFF1A231F),
    textSecondary: Color(0xFF46725C),
    textMuted: Color(0xFF578E73),
  );

  static const lavender = AppPalette(
    id: 'lavender',
    brightness: Brightness.light,
    background: Color(0xFFEDE8F7),
    surface: Color(0xFFFBF9FD),
    surfaceElevated: Color(0xFFE4DDF4),
    serverBackground: Color(0xFFD8CDEE),
    sidePanel: Color(0xFFE1D9F2),
    mainBackground: Color(0xFFF5F2FB),
    chatBackground: Color(0xFFF0ECF9),
    bubbleFriend: Color(0xFFDBD1F0),
    dialogBackground: Color(0xFFFBF9FD),
    border: Color(0xFFC9BAE8),
    searchField: Color(0xFFDED5F1),
    menuText: Color(0xFF302A3C),
    menuIcon: Color(0xFF604B8B),
    attachmentBackground: Color(0xFFD5C9ED),
    textPrimary: Color(0xFF1D1924),
    textSecondary: Color(0xFF534077),
    textMuted: Color(0xFF675095),
  );

  static const all = [neon, amoled, midnight, synthwave, forest, ocean, grape, ember, matrix, nord, mocha, light, paper, sky, rose, mint, lavender];

  static AppPalette byId(String? id) => all.where((palette) => palette.id == id).firstOrNull ?? neon;
}

class AppColors {
  AppColors._();

  static AppPalette palette = AppPalette.neon;
  static Color accent = const Color(0xFF00E5FF);

  static bool get isLight => palette.isLight;

  static Color get neonCyan => palette.isLight ? Color.lerp(accent, Colors.black, 0.32)! : accent;
  static Color get cyanSecondary => !palette.isLight && accent.toARGB32() == 0xFF00E5FF ? const Color(0xFF00A3B8) : Color.lerp(neonCyan, Colors.black, 0.28)!;

  static const Color neonRed = Colors.redAccent;
  static const Color neonGreen = Colors.greenAccent;

  static Color get textPrimary => palette.textPrimary;
  static Color ink(double alpha) => palette.textPrimary.withValues(alpha: alpha);
  static Color get textSecondary => palette.textSecondary;
  static Color get textMuted => palette.textMuted;

  static Color get background => palette.background;
  static Color get surface => palette.surface;
  static Color get surfaceElevated => palette.surfaceElevated;
  static Color get serverBackground => palette.serverBackground;
  static Color get sidePanel => palette.sidePanel;
  static Color get mainBackground => palette.mainBackground;
  static Color get chatBackground => palette.chatBackground;
  static Color get bubbleFriend => palette.bubbleFriend;
  static Color get dialogBackground => palette.dialogBackground;

  static Color get border => palette.border;

  static const Color statusAway = Color(0xFFFAA61A);
  static Color get searchField => palette.searchField;
  static Color get menuText => palette.menuText;
  static Color get menuIcon => palette.menuIcon;
  static const Color profileBanner = Color(0xFF00A8FC);
  static const Color addServer = Color(0xFF23A55A);
  static Color get attachmentBackground => palette.attachmentBackground;

  static const List<Color> identityPalette = [
    Color(0xFF5865F2),
    Color(0xFF3BA55D),
    Color(0xFFEB459E),
    Color(0xFFF0B232),
    Color(0xFF00A3B8),
    Color(0xFFED4245),
    Color(0xFF9B59B6),
    Color(0xFF1ABC9C),
  ];

  static Color forId(String id) {
    var hash = 0;
    for (final unit in id.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return identityPalette[hash % identityPalette.length];
  }
}

class AppTheme {
  AppTheme._();

  static const fallbackFonts = ['system-ui', 'sans-serif', 'Noto Color Emoji', 'Apple Color Emoji', 'Segoe UI Emoji'];

  static ThemeData build({required AppPalette palette, required Color accent, String? fontFamily}) {
    AppColors.palette = palette;
    AppColors.accent = accent;
    final light = palette.isLight;
    final primary = AppColors.neonCyan;
    final base = light ? const ColorScheme.light() : const ColorScheme.dark();
    final scheme = base.copyWith(
      primary: primary,
      onPrimary: light ? Colors.white : Colors.black,
      secondary: primary,
      surface: palette.surface,
      onSurface: palette.textPrimary,
      error: AppColors.neonRed,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: palette.brightness,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      colorScheme: scheme,
      scaffoldBackgroundColor: palette.background,
      canvasColor: palette.surface,
      dialogTheme: DialogThemeData(backgroundColor: palette.dialogBackground),
      focusColor: primary.withValues(alpha: 0.28),
      iconTheme: IconThemeData(color: palette.menuIcon),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(48, 48))),
      fontFamily: fontFamily ?? 'sans-serif',
      fontFamilyFallback: fallbackFonts,
      appBarTheme: AppBarTheme(backgroundColor: palette.background, foregroundColor: palette.textPrimary, elevation: 0, centerTitle: false),
      cardTheme: CardThemeData(
        color: palette.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: palette.border),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: palette.surfaceElevated,
        contentTextStyle: TextStyle(color: palette.textPrimary),
        actionTextColor: primary,
        closeIconColor: palette.textSecondary,
      ),
    );
  }

  static ThemeData dark({Color accent = const Color(0xFF00E5FF)}) => build(palette: AppPalette.neon, accent: accent);
}
