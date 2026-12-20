import 'package:material_ui/material_ui.dart';
import 'app_theme.dart';

class Appearance extends InheritedWidget {
  const Appearance(
      {required this.mode,
      required this.change,
      this.estilo = EstiloAgro.bosque,
      this.changeStyle,
      required super.child,
      super.key});
  final ThemeMode mode;
  final ValueChanged<ThemeMode> change;
  final EstiloAgro estilo;
  final ValueChanged<EstiloAgro>? changeStyle;

  @override
  bool updateShouldNotify(Appearance oldWidget) =>
      mode != oldWidget.mode || estilo != oldWidget.estilo;
}

class AppearanceMenu extends StatelessWidget {
  const AppearanceMenu({super.key});

  static const options = {
    ThemeMode.light: (Icons.light_mode_outlined, 'Diurno'),
    ThemeMode.dark: (Icons.dark_mode_outlined, 'Nocturno'),
    ThemeMode.system: (Icons.brightness_auto_outlined, 'Según el sistema'),
  };

  @override
  Widget build(BuildContext context) {
    final settings = context.dependOnInheritedWidgetOfExactType<Appearance>();
    if (settings == null) return const SizedBox.shrink();
    return PopupMenuButton<Object>(
      tooltip: 'Apariencia',
      initialValue: settings.mode,
      onSelected: (value) {
        if (value is ThemeMode) settings.change(value);
        if (value is EstiloAgro) settings.changeStyle?.call(value);
      },
      icon: Icon(options[settings.mode]!.$1),
      position: PopupMenuPosition.under,
      itemBuilder: (context) => [
        for (final option in options.entries)
          PopupMenuItem(
            value: option.key,
            child: Row(children: [
              Icon(option.value.$1, size: 20),
              const SizedBox(width: 12),
              Expanded(child: Text(option.value.$2)),
              if (option.key == settings.mode)
                Icon(Icons.check_rounded,
                    color: Theme.of(context).colorScheme.primary),
            ]),
          ),
        if (settings.changeStyle != null) ...[
          const PopupMenuDivider(),
          for (final estilo in EstiloAgro.values)
            PopupMenuItem(
              value: estilo,
              child: Row(children: [
                const Icon(Icons.palette_outlined, size: 20),
                const SizedBox(width: 12),
                Expanded(child: Text(estilo.nombre)),
                if (settings.estilo == estilo) const Icon(Icons.check_rounded),
              ]),
            ),
        ],
      ],
    );
  }
}
