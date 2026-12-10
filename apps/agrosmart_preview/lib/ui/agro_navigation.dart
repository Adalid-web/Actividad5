import 'package:material_ui/material_ui.dart';

/// Presentation only: the authenticated caller retains all access checks.
abstract final class AgroNavigation {
  static const labels = [
    'Resumen',
    'Gestión agrícola',
    'Inteligencia',
    'Agenda y análisis',
    'Administración',
  ];
  static const shortLabels = [
    'Resumen',
    'Gestión',
    'Inteligencia',
    'Agenda',
    'Admin.',
  ];
  static const icons = [
    Icons.dashboard_outlined,
    Icons.agriculture_outlined,
    Icons.psychology_outlined,
    Icons.calendar_month_outlined,
    Icons.settings_outlined,
  ];
  static Widget mobile(int selected, ValueChanged<int>? change) => Builder(
    builder: (context) => SafeArea(
      top: false,
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Divider(height: 1),
            Row(
              children: [
                for (var i = 0; i < labels.length; i++)
                  Expanded(
                    child: AgroNavItem(
                      icon: icons[i],
                      label: shortLabels[i],
                      semanticLabel: labels[i],
                      selected: i == selected,
                      onTap: change == null ? null : () => change(i),
                      compact: true,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  static Widget desktop(int selected, ValueChanged<int>? change) => Builder(
    builder: (context) => Material(
      color: Theme.of(context).colorScheme.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              for (var i = 0; i < labels.length; i++)
                Expanded(
                  child: AgroNavItem(
                    icon: icons[i],
                    label: labels[i],
                    selected: i == selected,
                    onTap: change == null ? null : () => change(i),
                  ),
                ),
            ],
          ),
          const Divider(height: 1),
        ],
      ),
    ),
  );
  static Widget rail(int selected, ValueChanged<int>? change) => NavigationRail(
    selectedIndex: selected,
    onDestinationSelected: change,
    labelType: NavigationRailLabelType.all,
    groupAlignment: -.8,
    minWidth: 88,
    destinations: [
      for (var i = 0; i < labels.length; i++)
        NavigationRailDestination(
          icon: Icon(icons[i]),
          label: Text(shortLabels[i]),
        ),
    ],
  );
}

class AgroNavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? semanticLabel;
  final bool selected, compact;
  final VoidCallback? onTap;
  const AgroNavItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    this.semanticLabel,
    this.onTap,
    this.compact = false,
  });
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      enabled: onTap != null,
      label: semanticLabel ?? label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          focusColor: c.primaryContainer,
          child: Container(
            constraints: BoxConstraints(minHeight: compact ? 72 : 56),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: selected ? c.primary : Colors.transparent,
                  width: 3,
                ),
              ),
            ),
            padding: EdgeInsets.symmetric(
              vertical: 8,
              horizontal: compact ? 1 : 8,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 22,
                  color: onTap == null ? c.onSurfaceVariant : c.primary,
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: compact ? 11 : 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: c.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
