import 'package:material_ui/material_ui.dart';

/// Editorial design tokens. No network fonts or images are required.
abstract final class AgroTokens {
  static const primary = Color(0xFF254D39),
      hover = Color(0xFF193A2A),
      secondary = Color(0xFF527653),
      accent = Color(0xFFB49A62);
  static const background = Color(0xFFFBF9F5),
      surface = Color(0xFFFFFFFF),
      muted = Color(0xFFF1EEE5),
      border = Color(0xFFE9E2D7),
      text = Color(0xFF26362D),
      subtle = Color(0xFF68736A);
  static const darkBackground = Color(0xFF111B15),
      darkSurface = Color(0xFF1B2920),
      darkElevated = Color(0xFF233429),
      darkPrimary = Color(0xFF8FBC8F),
      darkAccent = Color(0xFFD7BD7C),
      darkBorder = Color(0xFF34473A),
      darkText = Color(0xFFF1F3EC),
      darkSubtle = Color(0xFFB6C3B7);
  static const double controlRadius = 8,
      cardRadius = 12,
      heroRadius = 16,
      breakpoint = 800,
      desktop = 1024;
  static const double target = 48;
  static const serif = ['Playfair Display', 'Georgia', 'Noto Serif', 'serif'];
  static const sans = ['DM Sans', 'Roboto', 'Arial', 'sans-serif'];
  static Color editorialAccent(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? darkAccent
      : const Color(0xFF775C2C);
}

TextStyle agroEditorial(BuildContext context, double size, {Color? color}) =>
    TextStyle(
      fontFamily: AgroTokens.serif.first,
      fontFamilyFallback: AgroTokens.serif.skip(1).toList(),
      fontSize: size,
      height: 1.16,
      fontWeight: FontWeight.w500,
      color: color ?? Theme.of(context).colorScheme.onSurface,
    );

ThemeData agroEditorialTheme(
  Brightness brightness, {
  bool highContrast = false,
}) {
  final dark = brightness == Brightness.dark;
  final seed = ColorScheme.fromSeed(
    seedColor: AgroTokens.primary,
    brightness: brightness,
    contrastLevel: highContrast ? 1 : 0,
  );
  final scheme = highContrast
      ? seed
      : seed.copyWith(
          primary: dark ? AgroTokens.darkPrimary : AgroTokens.primary,
          onPrimary: dark ? AgroTokens.darkBackground : Colors.white,
          primaryContainer: dark
              ? AgroTokens.darkElevated
              : const Color(0xFFDCE9DB),
          onPrimaryContainer: dark ? AgroTokens.darkText : AgroTokens.primary,
          secondary: dark ? AgroTokens.darkPrimary : AgroTokens.secondary,
          onSecondary: dark ? AgroTokens.darkBackground : Colors.white,
          secondaryContainer: dark ? AgroTokens.darkElevated : AgroTokens.muted,
          onSecondaryContainer: dark ? AgroTokens.darkText : AgroTokens.text,
          tertiary: dark ? AgroTokens.darkAccent : const Color(0xFF775C2C),
          onTertiary: dark ? AgroTokens.darkBackground : Colors.white,
          surface: dark ? AgroTokens.darkSurface : AgroTokens.surface,
          onSurface: dark ? AgroTokens.darkText : AgroTokens.text,
          onSurfaceVariant: dark ? AgroTokens.darkSubtle : AgroTokens.subtle,
          surfaceContainerLowest: dark
              ? AgroTokens.darkBackground
              : AgroTokens.surface,
          surfaceContainer: dark ? AgroTokens.darkSurface : AgroTokens.muted,
          surfaceContainerHigh: dark
              ? AgroTokens.darkElevated
              : AgroTokens.muted,
          outline: dark ? const Color(0xFF82958A) : const Color(0xFF77847A),
          outlineVariant: dark ? AgroTokens.darkBorder : AgroTokens.border,
        );
  final bg = highContrast
      ? scheme.surface
      : dark
      ? AgroTokens.darkBackground
      : AgroTokens.background;
  final base = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    brightness: brightness,
    fontFamily: AgroTokens.sans.first,
    fontFamilyFallback: AgroTokens.sans.skip(1).toList(),
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
  );
  final text = base.textTheme;
  TextStyle heading(TextStyle? style, double size) =>
      (style ?? const TextStyle()).copyWith(
        fontFamily: AgroTokens.serif.first,
        fontFamilyFallback: AgroTokens.serif.skip(1).toList(),
        fontSize: size,
        height: 1.17,
        fontWeight: FontWeight.w500,
        color: scheme.onSurface,
      );
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AgroTokens.controlRadius),
  );
  final normalBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(AgroTokens.controlRadius),
    borderSide: BorderSide(color: scheme.outline),
  );
  final focusBorder = normalBorder.copyWith(
    borderSide: BorderSide(color: scheme.primary, width: 2),
  );
  final min = const Size(48, AgroTokens.target);
  return base.copyWith(
    scaffoldBackgroundColor: bg,
    textTheme: text.copyWith(
      displayLarge: heading(text.displayLarge, 54),
      displayMedium: heading(text.displayMedium, 42),
      headlineLarge: heading(text.headlineLarge, 36),
      headlineMedium: heading(text.headlineMedium, 30),
      headlineSmall: heading(text.headlineSmall, 26),
      titleLarge: heading(text.titleLarge, 22),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      bodyMedium: text.bodyMedium?.copyWith(height: 1.5),
      bodyLarge: text.bodyLarge?.copyWith(height: 1.5),
    ),
    appBarTheme: AppBarThemeData(
      backgroundColor: bg,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      toolbarHeight: 68,
    ),
    cardTheme: CardThemeData(
      color: scheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 6),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AgroTokens.cardRadius),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: scheme.surface,
      border: normalBorder,
      enabledBorder: normalBorder,
      focusedBorder: focusBorder,
      errorBorder: normalBorder.copyWith(
        borderSide: BorderSide(color: scheme.error),
      ),
      focusedErrorBorder: normalBorder.copyWith(
        borderSide: BorderSide(color: scheme.error, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style:
          FilledButton.styleFrom(
            minimumSize: min,
            shape: shape,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          ).copyWith(
            side: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.focused)
                  ? BorderSide(color: scheme.tertiary, width: 3)
                  : BorderSide.none,
            ),
          ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style:
          OutlinedButton.styleFrom(
            minimumSize: min,
            shape: shape,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ).copyWith(
            side: WidgetStateProperty.resolveWith(
              (states) => BorderSide(
                color: states.contains(WidgetState.focused)
                    ? scheme.primary
                    : scheme.outline,
                width: states.contains(WidgetState.focused) ? 3 : 1,
              ),
            ),
          ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: min, shape: shape),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: min, shape: shape),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      side: BorderSide(color: scheme.outlineVariant),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.primaryContainer,
      height: 76,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 11,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: scheme.onSurface,
        ),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surface,
      indicatorColor: scheme.primaryContainer,
      selectedIconTheme: IconThemeData(color: scheme.primary),
      unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 24),
    listTileTheme: const ListTileThemeData(minVerticalPadding: 12),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    expansionTileTheme: ExpansionTileThemeData(
      shape: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      collapsedShape: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      childrenPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
    ),
  );
}

class AgroLogo extends StatelessWidget {
  final bool light, compact;
  const AgroLogo({super.key, this.light = false, this.compact = false});
  @override
  Widget build(BuildContext context) {
    final color = light ? Colors.white : Theme.of(context).colorScheme.primary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Container(
            width: 40,
            height: 46,
            decoration: BoxDecoration(
              border: Border.all(color: color),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
                bottom: Radius.circular(5),
              ),
            ),
            child: Icon(Icons.grass_outlined, color: color, size: 26),
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'AgroSmart AI',
                style: agroEditorial(context, compact ? 21 : 26, color: color),
              ),
              if (!compact)
                Text(
                  'INTELIGENCIA PARA CULTIVAR',
                  style: TextStyle(
                    color: color,
                    fontSize: 10,
                    letterSpacing: 1.6,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class AgroPhoto extends StatelessWidget {
  final ImageProvider? image;
  final String label;
  const AgroPhoto({
    super.key,
    this.image,
    this.label = 'Ilustración agrícola conceptual',
  });
  @override
  Widget build(BuildContext context) {
    Widget fallback() => const RepaintBoundary(
      child: CustomPaint(
        painter: AgroLandscapePainter(),
        child: SizedBox.expand(),
      ),
    );
    return Semantics(
      image: true,
      label: image == null
          ? 'Ilustración agrícola, no fotografía de campo'
          : label,
      child: ExcludeSemantics(
        child: image == null
            ? fallback()
            : Image(
                image: image!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback(),
              ),
      ),
    );
  }
}

/// Original low-cost vector fallback, inspired by the source's mountain paths.
/// It is illustrative only; it contains no geographic or diagnostic evidence.
class AgroLandscapePainter extends CustomPainter {
  const AgroLandscapePainter();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= 0 || h <= 0) return;
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFB9C9A4), Color(0xFFE9D2A2), Color(0xFF7B9766)],
        ).createShader(rect),
    );
    canvas.drawCircle(
      Offset(w * .79, h * .24),
      h * .09,
      Paint()..color = const Color(0xFFF1D6A0),
    );
    void hill(Color color, double top, double end) {
      final p = Path()
        ..moveTo(0, h * top)
        ..quadraticBezierTo(w * .23, h * (top - .25), w * .47, h * (top + .03))
        ..quadraticBezierTo(w * .73, h * (end - .28), w, h * end)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(p, Paint()..color = color);
    }

    hill(const Color(0xFF718767), .51, .44);
    hill(const Color(0xFF496E4D), .67, .53);
    hill(const Color(0xFF365F3E), .77, .69);
    final field = Path()
      ..moveTo(0, h)
      ..lineTo(w * .54, h * .60)
      ..quadraticBezierTo(w * .80, h * .65, w, h * .74)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(field, Paint()..color = const Color(0xFF80995A));
    canvas.save();
    canvas.clipPath(field);
    for (var i = 0; i < 9; i++) {
      final x = w * (i - 2) / 6;
      final p = Path()
        ..moveTo(w * .57, h * .62)
        ..quadraticBezierTo(w * .65, h * .81, x, h * 1.04);
      canvas.drawPath(
        p,
        Paint()
          ..color = (i.isEven
              ? const Color(0xFF36563B)
              : const Color(0xFFC2B87C))
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * .024,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant AgroLandscapePainter oldDelegate) => false;
}

class AgroSectionHeader extends StatelessWidget {
  final String eyebrow, title;
  final String? description;
  const AgroSectionHeader({
    super.key,
    required this.eyebrow,
    required this.title,
    this.description,
  });
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        eyebrow.toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          letterSpacing: 1.7,
          fontWeight: FontWeight.w600,
          color: AgroTokens.editorialAccent(context),
        ),
      ),
      const SizedBox(height: 8),
      Semantics(
        header: true,
        child: Text(title, style: Theme.of(context).textTheme.headlineMedium),
      ),
      if (description != null) ...[
        const SizedBox(height: 8),
        Text(
          description!,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ],
  );
}

class AgroCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const AgroCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: padding, child: child),
  );
}

class AgroStatusLabel extends StatelessWidget {
  final String label;
  final IconData icon;
  const AgroStatusLabel({
    super.key,
    required this.label,
    this.icon = Icons.info_outline,
  });
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: c.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: c.onSecondaryContainer),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: TextStyle(color: c.onSecondaryContainer, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class AgroFeatureCard extends StatelessWidget {
  final String title, description;
  final IconData icon;
  final VoidCallback? onTap;
  final bool selected;
  const AgroFeatureCard({
    super.key,
    required this.title,
    required this.description,
    required this.icon,
    this.onTap,
    this.selected = false,
  });
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Card(
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              constraints: const BoxConstraints(minHeight: 70),
              color: selected ? c.primaryContainer : c.secondaryContainer,
              padding: const EdgeInsets.all(14),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Icon(icon, size: 30, color: c.onSecondaryContainer),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: agroEditorial(context, 20)),
                  const SizedBox(height: 6),
                  Text(
                    description,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          onTap == null
                              ? 'No disponible'
                              : selected
                              ? 'Consulta seleccionada'
                              : 'Abrir',
                          style: TextStyle(
                            color: c.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Icon(
                        onTap == null
                            ? Icons.lock_outline
                            : Icons.arrow_forward,
                        size: 18,
                        color: c.primary,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AgroHero extends StatelessWidget {
  final String eyebrow, title, description;
  final Widget? actions;
  final bool compact;
  const AgroHero({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.description,
    this.actions,
    this.compact = false,
  });
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 600;
      return ClipRRect(
        borderRadius: BorderRadius.circular(AgroTokens.heroRadius),
        child: Stack(
          children: [
            const Positioned.fill(child: AgroPhoto()),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: wide
                        ? const [
                            Color(0xFF142E22),
                            Color(0xEB142E22),
                            Color(0xB8142E22),
                          ]
                        : const [Color(0xFF142E22), Color(0xE6142E22)],
                    stops: wide ? const [0, .54, 1] : null,
                  ),
                ),
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: compact
                    ? 240
                    : wide
                    ? 350
                    : 280,
              ),
              child: Padding(
                padding: EdgeInsets.all(wide ? 36 : 24),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 540),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          eyebrow.toUpperCase(),
                          style: const TextStyle(
                            color: Color(0xFFF1D9A3),
                            fontSize: 11,
                            letterSpacing: 1.8,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 15),
                        Semantics(
                          header: true,
                          child: Text(
                            title,
                            style: agroEditorial(
                              context,
                              wide ? 48 : 34,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          description,
                          style: const TextStyle(
                            color: Color(0xFFF1F3EC),
                            fontSize: 16,
                            height: 1.5,
                          ),
                        ),
                        if (actions != null) ...[
                          const SizedBox(height: 22),
                          actions!,
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Responsive editorial login, retaining the actual form supplied by AccountPage.
class AgroAuthLayout extends StatelessWidget {
  final Widget form;
  final bool opening;
  const AgroAuthLayout({super.key, required this.form, required this.opening});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth < AgroTokens.desktop || box.maxHeight < 440 || opening) {
        return form;
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              children: [
                const Positioned.fill(child: AgroPhoto()),
                const Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0xDC193A2A),
                          Color(0xDD193A2A),
                          Color(0xFF193A2A),
                        ],
                      ),
                    ),
                  ),
                ),
                SingleChildScrollView(
                  padding: const EdgeInsets.all(40),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const AgroLogo(light: true),
                      const SizedBox(height: 75),
                      const Text(
                        'AGRICULTURA · TECNOLOGÍA · FUTURO',
                        style: TextStyle(
                          color: Color(0xFFF1D9A3),
                          letterSpacing: 1.6,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'El futuro del campo comienza aquí.',
                        style: agroEditorial(context, 48, color: Colors.white),
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'Gestiona tus cultivos, protege tu información y toma mejores decisiones con inteligencia artificial.',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 56),
                      const Text(
                        'Ilustración conceptual · funcionamiento local',
                        style: TextStyle(
                          color: Color(0xFFE1E7D9),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: form),
        ],
      );
    },
  );
}

class AgroEmptyState extends StatelessWidget {
  final String message;
  const AgroEmptyState({super.key, required this.message});
  @override
  Widget build(BuildContext context) => AgroCard(
    child: Column(
      children: [
        Icon(
          Icons.inbox_outlined,
          size: 36,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(height: 8),
        Text(message, textAlign: TextAlign.center),
      ],
    ),
  );
}

class AgroErrorState extends StatelessWidget {
  final String message;
  const AgroErrorState({super.key, required this.message});
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: AgroCard(
      child: Row(
        children: [
          Icon(Icons.error_outline, color: Theme.of(context).colorScheme.error),
          const SizedBox(width: 12),
          Expanded(child: Text(message)),
        ],
      ),
    ),
  );
}

class AgroLoadingState extends StatelessWidget {
  final String message;
  const AgroLoadingState({super.key, required this.message});
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LinearProgressIndicator(semanticsLabel: message),
        const SizedBox(height: 8),
        Text(message),
      ],
    ),
  );
}

/// A bar chart with explicit values; no demo series or mixed measurement units.
class AgroChartCard extends StatelessWidget {
  final String title;
  final Map<String, num> values;
  const AgroChartCard({super.key, required this.title, required this.values});
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final max = values.values.fold<num>(0, (a, b) => a > b ? a : b);
    return AgroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: Theme.of(context).textTheme.titleLarge),
          ),
          const SizedBox(height: 12),
          if (values.isEmpty) const Text('No hay indicadores disponibles.'),
          for (final entry in values.entries) ...[
            Row(
              children: [
                Expanded(child: Text(entry.key)),
                Text(
                  entry.value is int
                      ? '${entry.value}'
                      : entry.value.toStringAsFixed(3),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: c.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: max <= 0
                      ? 0.0
                      : (entry.value / max).clamp(0.0, 1.0).toDouble(),
                  minHeight: 8,
                  color: c.primary,
                  backgroundColor: c.secondaryContainer,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}

/// This screen exists only while the real database opener is pending.
class AgroSplash extends StatelessWidget {
  const AgroSplash({super.key});
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const AgroPhoto(),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xF0193A2A), Color(0xDE193A2A)],
          ),
        ),
      ),
      SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AgroLogo(light: true),
                  const SizedBox(height: 36),
                  Semantics(
                    header: true,
                    child: Text(
                      'Inteligencia que transforma el campo.',
                      textAlign: TextAlign.center,
                      style: agroEditorial(
                        context,
                        MediaQuery.sizeOf(context).width >= 800 ? 48 : 34,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Preparando tu espacio agrícola.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 16),
                  ),
                  const SizedBox(height: 32),
                  const SizedBox(
                    width: 180,
                    child: LinearProgressIndicator(
                      semanticsLabel: 'Verificando almacenamiento protegido',
                      color: Color(0xFFD7BD7C),
                      backgroundColor: Color(0xFF527653),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Verificando almacenamiento protegido…',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
