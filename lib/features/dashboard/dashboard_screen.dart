import 'package:material_ui/material_ui.dart';

import '../../core/models/agro_models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/metric_card.dart';
import '../../core/widgets/section_heading.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen(
      {this.modulos,
      required this.onNavigate,
      required this.isOffline,
      required this.pendingCount,
      super.key});

  final Map<int, CatalogModule>? modulos;
  final ValueChanged<int> onNavigate;
  final bool isOffline;
  final int pendingCount;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(26, 18, 26, 30),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1320),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _WelcomeBanner(isOffline: isOffline),
              const SizedBox(height: 24),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 850 ? 4 : 2;
                  const spacing = 13.0;
                  final width =
                      (constraints.maxWidth - (spacing * (columns - 1))) /
                          columns;
                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: [
                      SizedBox(
                          width: width,
                          child: MetricCard(
                              label: 'Productores',
                              value:
                                  (modulos?[1]?.items.length ?? 128).toString(),
                              caption: modulos == null
                                  ? '+8 este mes'
                                  : 'Registros locales',
                              icon: Icons.groups_2_outlined,
                              tint: AppColors.leaf)),
                      SizedBox(
                          width: width,
                          child: MetricCard(
                              label: 'Parcelas activas',
                              value:
                                  (modulos?[2]?.items.length ?? 86).toString(),
                              caption: modulos == null
                                  ? 'En 6 municipios'
                                  : 'Registros locales',
                              icon: Icons.terrain_outlined,
                              tint: AppColors.blue)),
                      SizedBox(
                          width: width,
                          child: MetricCard(
                              label: 'Lotes en curso',
                              value:
                                  (modulos?[3]?.items.length ?? 214).toString(),
                              caption: modulos == null
                                  ? '7 cultivos registrados'
                                  : 'Registros locales',
                              icon: Icons.grass_outlined,
                              tint: AppColors.amber)),
                      SizedBox(
                          width: width,
                          child: MetricCard(
                              label: 'Pendientes',
                              value: pendingCount.toString(),
                              caption: 'Por sincronizar',
                              icon: Icons.cloud_upload_outlined,
                              tint: AppColors.red)),
                    ],
                  );
                },
              ),
              const SizedBox(height: 27),
              LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 920;
                  const chart = _ActivityChart();
                  final updates =
                      _RecentActivity(modulos: modulos, onNavigate: onNavigate);
                  if (wide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Expanded(flex: 6, child: chart),
                        const SizedBox(width: 16),
                        Expanded(flex: 5, child: updates),
                      ],
                    );
                  }
                  return Column(
                    children: [chart, const SizedBox(height: 16), updates],
                  );
                },
              ),
              const SizedBox(height: 26),
              const SectionHeading(
                title: 'Accesos rápidos',
                subtitle: 'Continúa con las tareas habituales de tu operación.',
              ),
              const SizedBox(height: 13),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _QuickAction(
                      icon: Icons.person_add_alt_1_outlined,
                      label: 'Registrar productor',
                      onTap: () => onNavigate(1)),
                  _QuickAction(
                      icon: Icons.add_location_alt_outlined,
                      label: 'Nueva parcela',
                      onTap: () => onNavigate(2)),
                  _QuickAction(
                      icon: Icons.event_available_outlined,
                      label: 'Crear actividad',
                      onTap: () => onNavigate(5)),
                  _QuickAction(
                      icon: Icons.inventory_2_outlined,
                      label: 'Ver inventario',
                      onTap: () => onNavigate(6)),
                ],
              ),
              const SizedBox(height: 20),
              const _DemoNote(),
            ],
          ),
        ),
      ),
    );
  }
}

class _WelcomeBanner extends StatelessWidget {
  const _WelcomeBanner({required this.isOffline});

  final bool isOffline;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(25),
      decoration: BoxDecoration(
        color: AppColors.forest,
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          colors: [AppColors.forest, Color(0xFF285B43)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: 6,
            top: -18,
            child: Icon(Icons.eco_rounded,
                size: 146, color: Colors.white.withValues(alpha: 0.055)),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.wb_sunny_outlined,
                      color: AppColors.lime, size: 17),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'LUNES, 14 DE DICIEMBRE DE 2026',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 10,
                        letterSpacing: 1.1,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 15),
              const Text('¡Buen día, María!',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 27,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6)),
              const SizedBox(height: 7),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: Text(
                  'Tu operación agrícola está tomando forma. Aquí tienes un resumen de lo que sucede en tus campos.',
                  style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.76),
                      fontSize: 13,
                      height: 1.5),
                ),
              ),
              const SizedBox(height: 18),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border:
                      Border.all(color: Colors.white.withValues(alpha: 0.12)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                        isOffline ? Icons.wifi_off_rounded : Icons.wifi_rounded,
                        color: AppColors.lime,
                        size: 15),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        isOffline
                            ? 'Trabajando sin conexión'
                            : 'Conexión disponible',
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActivityChart extends StatelessWidget {
  const _ActivityChart();

  @override
  Widget build(BuildContext context) {
    const bars = [0.38, 0.63, 0.49, 0.82, 0.58, 0.91, 0.35];
    const days = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(
              title: 'Actividad semanal',
              subtitle: 'Registros de campo · Datos de ejemplo'),
          const SizedBox(height: 22),
          SizedBox(
            height: 126,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: List.generate(bars.length, (index) {
                final selected = index == 5;
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text('${(bars[index] * 100).round()}',
                            style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: selected
                                    ? AppColors.forest
                                    : AppColors.muted)),
                        const SizedBox(height: 6),
                        Expanded(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: FractionallySizedBox(
                              heightFactor: bars[index],
                              widthFactor: 1,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: selected
                                      ? AppColors.forest
                                      : const Color(0xFFDCE9D2),
                                  borderRadius: BorderRadius.circular(7),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(days[index],
                            style: TextStyle(
                                fontSize: 10,
                                color: selected
                                    ? AppColors.forest
                                    : AppColors.muted,
                                fontWeight: selected
                                    ? FontWeight.w800
                                    : FontWeight.w500)),
                      ],
                    ),
                  ),
                );
              }),
            ),
          ),
          const SizedBox(height: 17),
          const Row(
            children: [
              Icon(Icons.circle, color: AppColors.leaf, size: 8),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Actividades registradas',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, color: AppColors.muted),
                ),
              ),
              Text('Últimos 7 días',
                  style: TextStyle(
                      fontSize: 10,
                      color: AppColors.muted,
                      fontWeight: FontWeight.w600)),
            ],
          ),
        ],
      ),
    );
  }
}

class _RecentActivity extends StatelessWidget {
  const _RecentActivity({this.modulos, required this.onNavigate});

  final Map<int, CatalogModule>? modulos;
  final ValueChanged<int> onNavigate;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeading(
            title: 'Actividad reciente',
            subtitle: 'Últimos movimientos registrados.',
            action: TextButton(
                onPressed: () => onNavigate(5), child: const Text('Ver todo')),
          ),
          const SizedBox(height: 12),
          if (modulos != null)
            for (final item in modulos![5]!.items.take(3))
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: _ActivityRow(
                      icon: item.icon,
                      tint: item.state.color,
                      title: item.title,
                      detail: item.subtitle,
                      status: item.state.label))
          else ...[
            const _ActivityRow(
                icon: Icons.water_drop_outlined,
                tint: AppColors.blue,
                title: 'Riego programado',
                detail: 'Viñedo La Esperanza · Hace 25 min',
                status: 'Pendiente'),
            const Divider(height: 22),
            const _ActivityRow(
                icon: Icons.grass_outlined,
                tint: AppColors.leaf,
                title: 'Control de malezas',
                detail: 'Parcela El Nogal · Ayer',
                status: 'Sincronizado'),
            const Divider(height: 22),
            const _ActivityRow(
                icon: Icons.inventory_2_outlined,
                tint: AppColors.amber,
                title: 'Movimiento de inventario',
                detail: 'Bodega principal · Ayer',
                status: 'Sincronizado'),
          ],
        ],
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow(
      {required this.icon,
      required this.tint,
      required this.title,
      required this.detail,
      required this.status});

  final IconData icon;
  final Color tint;
  final String title;
  final String detail;
  final String status;

  @override
  Widget build(BuildContext context) {
    final pending = status == 'Pendiente';
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(11)),
          child: Icon(icon, color: tint, size: 18),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink)),
              const SizedBox(height: 3),
              Text(detail,
                  style: const TextStyle(fontSize: 10, color: AppColors.muted)),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
              color:
                  pending ? const Color(0xFFFFF2DD) : const Color(0xFFE8F3EB),
              borderRadius: BorderRadius.circular(99)),
          child: Text(status,
              style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  color: pending ? AppColors.amber : AppColors.leaf)),
        ),
      ],
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction(
      {required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 17),
      label: Text(label),
    );
  }
}

class _DemoNote extends StatelessWidget {
  const _DemoNote();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: const Color(0xFFF0F3EB),
          borderRadius: BorderRadius.circular(14)),
      child: const Row(
        children: [
          Icon(Icons.info_outline_rounded,
              color: AppColors.forestSoft, size: 17),
          SizedBox(width: 10),
          Expanded(
              child: Text(
                  'Esta maqueta utiliza información ficticia. Los cambios que realices solo viven durante la sesión.',
                  style: TextStyle(
                      color: AppColors.forestSoft, fontSize: 11, height: 1.4))),
        ],
      ),
    );
  }
}
