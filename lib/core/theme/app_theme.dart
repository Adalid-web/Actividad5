import 'package:material_ui/material_ui.dart';

/// Tokens inspirados en **Kortex** (`#0C0E0D`, `#F1F2F0`, `#C6F23A`) y
/// **Construct** (`#03100C`, `#3FE0A2`, `#FF9A45`).
abstract final class AppColors {
  static const forest = Color(0xFF061E16);
  static const signal = Color(0xFF3FE0A2);
  static const lime = Color(0xFFC6F23A);
  static const limeSoft = Color(0xFFE6FF92);
  static const limeDeep = Color(0xFFA6D419);
  static const obsidian = Color(0xFF0C0E0D);
  static const constructBg = Color(0xFF03100C);
  static const snow = Color(0xFFF5F7F8);
}

enum EstiloAgro {
  bosque('Bosque'),
  agricola('Agrícola'),
  dorado('Dorado'),
  crema('Crema'),
  oscuro('Oscuro');

  const EstiloAgro(this.nombre);
  final String nombre;
}

extension AgroTheme on BuildContext {
  AgroPalette get agro =>
      Theme.of(this).extension<AgroPalette>() ??
      AgroPalette(Theme.of(this).brightness == Brightness.dark);
}

class AgroPalette extends ThemeExtension<AgroPalette> {
  const AgroPalette(this.dark, {this.estilo = EstiloAgro.bosque});
  final bool dark;
  final EstiloAgro estilo;

  @override
  AgroPalette copyWith({bool? dark, EstiloAgro? estilo}) =>
      AgroPalette(dark ?? this.dark, estilo: estilo ?? this.estilo);
  @override
  AgroPalette lerp(covariant AgroPalette? other, double t) =>
      t < .5 ? this : other ?? this;

  Color _elegir(Color bosque, Color agricola, Color dorado, Color crema,
          Color oscuro) =>
      switch (estilo) {
        EstiloAgro.bosque => bosque,
        EstiloAgro.agricola => agricola,
        EstiloAgro.dorado => dorado,
        EstiloAgro.crema => crema,
        EstiloAgro.oscuro => oscuro,
      };

  Color get forest => dark
      ? _elegir(
          const Color(0xFF3FE0A2),
          const Color(0xFFA7D889),
          const Color(0xFFFFCE70),
          const Color(0xFFF0D5A3),
          const Color(0xFF75E8D6))
      : _elegir(
          const Color(0xFF0E5A41),
          const Color(0xFF3E652D),
          const Color(0xFF81530B),
          const Color(0xFF76543B),
          const Color(0xFF11695B));
  Color get onForest =>
      dark ? const Color(0xFF03100C) : const Color(0xFFFFFFFF);
  Color get forestSoft =>
      dark ? const Color(0xFFBFE6D4) : const Color(0xFF1E5240);
  Color get leaf => dark ? const Color(0xFF6FEAB8) : const Color(0xFF287153);
  Color get accent => AppColors.lime;
  Color get cream => dark
      ? _elegir(
          const Color(0xFF03100C),
          const Color(0xFF101A0C),
          const Color(0xFF1D150A),
          const Color(0xFF1F1811),
          const Color(0xFF101418))
      : _elegir(
          const Color(0xFFF1F2F0),
          const Color(0xFFF0F5E9),
          const Color(0xFFFAF3E3),
          const Color(0xFFF8F1E8),
          const Color(0xFFEFF3F5));
  Color get paper => dark
      ? _elegir(
          const Color(0xFF0A1713),
          const Color(0xFF1D2A17),
          const Color(0xFF2D2214),
          const Color(0xFF30251B),
          const Color(0xFF1C252C))
      : _elegir(Colors.white, const Color(0xFFFCFFF9), const Color(0xFFFFFCF4),
          const Color(0xFFFFFCF6), Colors.white);
  Color get field => dark ? const Color(0xFF0F201A) : const Color(0xFFF6F8F6);
  Color get ink => dark ? const Color(0xFFE8FFF4) : const Color(0xFF0C0E0D);
  Color get muted => dark ? const Color(0xFF7FA894) : const Color(0xFF53665E);
  Color get line => dark ? const Color(0xFF1D3A2F) : const Color(0xFFD7E0DC);
  Color get amber => dark ? const Color(0xFFFF9A45) : const Color(0xFF99550A);
  Color get red => dark ? const Color(0xFFFF8F85) : const Color(0xFFB33930);
  Color get blue => dark ? const Color(0xFF77C8F2) : const Color(0xFF21648C);
  Color get soft => dark ? const Color(0xFF122D23) : const Color(0xFFDEF0E6);
  Color get warm => dark ? const Color(0xFF332212) : const Color(0xFFFFF1D9);
}

abstract final class AppTheme {
  static ThemeData build(Brightness brightness,
      {EstiloAgro estilo = EstiloAgro.bosque}) {
    final palette = AgroPalette(brightness == Brightness.dark, estilo: estilo);
    final scheme = ColorScheme.fromSeed(
      seedColor: palette.forest,
      brightness: brightness,
    ).copyWith(
      primary: palette.forest,
      onSurfaceVariant: palette.muted,
      onSecondaryContainer: palette.forest,
      outlineVariant: palette.line,
      secondary: palette.leaf,
      surface: palette.paper,
      error: palette.red,
      onPrimary: palette.onForest,
      onSurface: palette.ink,
    );

    return ThemeData(
      useMaterial3: true,
      extensions: [palette],
      colorScheme: scheme,
      scaffoldBackgroundColor: palette.cream,
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.paper,
        surfaceTintColor: Colors.transparent,
        indicatorColor: palette.soft,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
            color: selected ? palette.forest : palette.muted,
          );
        }),
      ),
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        backgroundColor: palette.cream,
        foregroundColor: palette.ink,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: palette.ink,
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.35,
        ),
      ),
      cardTheme: CardThemeData(
        color: palette.paper,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: palette.line),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(99),
        ),
        side: BorderSide(color: palette.line),
        selectedColor: palette.soft,
        backgroundColor: palette.field,
        labelStyle: TextStyle(
          color: palette.ink,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: palette.line,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.field,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.forest, width: 1.5),
        ),
        hintStyle: TextStyle(color: palette.muted, fontSize: 14),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: palette.forest,
          foregroundColor: palette.onForest,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(99),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 13.5,
            letterSpacing: -0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.forest,
          side: BorderSide(color: palette.line),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(99),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      textTheme: TextTheme(
        headlineLarge: TextStyle(
          color: palette.ink,
          fontSize: 30,
          fontWeight: FontWeight.w800,
          letterSpacing: -1.0,
          height: 1.12,
        ),
        headlineMedium: TextStyle(
          color: palette.ink,
          fontSize: 23,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.55,
        ),
        titleLarge: TextStyle(
          color: palette.ink,
          fontSize: 17,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
        titleMedium: TextStyle(
          color: palette.ink,
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
        bodyLarge: TextStyle(color: palette.ink, fontSize: 14, height: 1.5),
        bodyMedium: TextStyle(color: palette.muted, fontSize: 13, height: 1.45),
        bodySmall: TextStyle(color: palette.muted, fontSize: 12, height: 1.4),
      ),
    );
  }
}
