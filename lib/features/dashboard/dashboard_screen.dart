import 'package:material_ui/material_ui.dart';

import '../../core/models/agro_models.dart';
import '../../core/data/datos_locales.dart';
import 'planificacion_campo.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/agro_ui_components.dart';
import '../../core/widgets/metric_card.dart';
import '../../core/widgets/section_heading.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen(
      {this.modulos,
      this.datos,
      this.userName = 'María',
      required this.onNavigate,
      required this.isOffline,
      required this.pendingCount,
      super.key});

  final DatosLocales? datos;
  final String userName;
  final Map<int, CatalogModule>? modulos;
  final ValueChanged<int> onNavigate;
  final bool isOffline;
  final int pendingCount;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1320),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _WelcomeBanner(
                  isOffline: isOffline,
                  name: userName.trim().split(" ").first,
                  pending: pendingCount,
                  onSync: () => onNavigate(9)),
              const SizedBox(height: 14),
              KortexSpotlightCard(
                padding: const EdgeInsets.all(15),
                borderRadius: 20,
                child: Row(
                  children: [
                    const KortexBotAvatar(size: 46),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Asistente Nexus IA',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              HudTelemetryChip(
                                label: 'AGROMLP v2',
                                color: AppColors.lime,
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Asistente local, cálculo de dosis y análisis de hojas.',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.72),
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () => onNavigate(8),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.lime,
                        foregroundColor: AppColors.obsidian,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      child: const Text('Abrir'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text("Resumen de campo",
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 850
                      ? 4
                      : constraints.maxWidth < 270
                          ? 1
                          : 2;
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
                              tint: context.agro.leaf)),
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
                              tint: context.agro.blue)),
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
                              tint: context.agro.amber)),
                      SizedBox(
                          width: width,
                          child: MetricCard(
                              label: 'Pendientes',
                              value: pendingCount.toString(),
                              caption: 'Por sincronizar',
                              icon: Icons.cloud_upload_outlined,
                              tint: context.agro.red)),
                    ],
                  );
                },
              ),
              const SizedBox(height: 27),
              LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 920;
                  final chart = datos == null
                      ? const _ActivityChart()
                      : PlanificacionCampo(datos: datos!);
                  final updates =
                      _RecentActivity(modulos: modulos, onNavigate: onNavigate);
                  if (wide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 6, child: chart),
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
              if (modulos == null) const _DemoNote(),
            ],
          ),
        ),
      ),
    );
  }
}

class _WelcomeBanner extends StatelessWidget {
  const _WelcomeBanner(
      {required this.isOffline,
      required this.name,
      required this.pending,
      required this.onSync});
  final bool isOffline;
  final String name;
  final int pending;
  final VoidCallback onSync;

  @override
  Widget build(BuildContext context) {
    const months = [
      'enero',
      'febrero',
      'marzo',
      'abril',
      'mayo',
      'junio',
      'julio',
      'agosto',
      'septiembre',
      'octubre',
      'noviembre',
      'diciembre'
    ];
    const days = [
      'lunes',
      'martes',
      'miércoles',
      'jueves',
      'viernes',
      'sábado',
      'domingo'
    ];
    final now = DateTime.now();
    final dark = context.agro.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: CustomPaint(
        painter: _Valley(dark),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 30),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                '${days[now.weekday - 1]}, ${now.day} de ${months[now.month - 1]}'
                    .toUpperCase(),
                style: const TextStyle(
                    color: AppColors.lime,
                    fontSize: 11,
                    letterSpacing: 1.1,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                HudTelemetryChip(
                  label: isOffline ? 'OFFLINE-FIRST' : 'CONECTADO',
                  icon: isOffline ? Icons.wifi_off_rounded : Icons.wifi_rounded,
                  color: isOffline ? const Color(0xFFFF9A45) : AppColors.signal,
                ),
                const HudTelemetryChip(
                  label: 'NEXUS AGRO 4.0',
                  icon: Icons.bolt_rounded,
                  color: AppColors.lime,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Padding(
                padding: const EdgeInsets.only(right: 38),
                child: Text('¡Buen día, $name!',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 27,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.9))),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: onSync,
              style: FilledButton.styleFrom(
                  backgroundColor: AppColors.lime,
                  foregroundColor: AppColors.obsidian),
              icon: Icon(isOffline ? Icons.cloud_off_outlined : Icons.sync,
                  size: 17),
              label: Text(pending == 0
                  ? 'Sin pendientes'
                  : pending == 1
                      ? '1 cambio pendiente'
                      : '$pending cambios pendientes'),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Valley extends CustomPainter {
  const _Valley(this.dark);
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final sky = dark ? const Color(0xFF142F3A) : const Color(0xFF105445);
    canvas.drawColor(sky, BlendMode.srcOver);
    final sun = Offset(w - 42, h * .26);
    final paint = Paint()
      ..color = dark ? const Color(0xFFDBF2FA) : const Color(0xFFFFD183);
    canvas.drawCircle(sun, 17, paint);
    if (dark) canvas.drawCircle(sun.translate(-7, -5), 15, paint..color = sky);
    final hills = dark
        ? const [0xFF235155, 0xFF23615C, 0xFF193F38]
        : const [0xFF44886B, 0xFF80AF67, 0xFF246A4F];
    for (var i = 0; i < hills.length; i++) {
      final ridge = Path()
        ..moveTo(0, h * (.78 + i * .08))
        ..cubicTo(w * .35, h * (.66 + i * .12), w * .56, h * (1.2 - i * .15), w,
            h * (.42 + i * .19))
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(ridge, paint..color = Color(hills[i]));
    }
  }

  @override
  bool shouldRepaint(_Valley oldDelegate) => dark != oldDelegate.dark;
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
        color: context.agro.paper,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.agro.line),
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
                                    ? context.agro.forest
                                    : context.agro.muted)),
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
                                      ? context.agro.forest
                                      : context.agro.soft,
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
                                    ? context.agro.forest
                                    : context.agro.muted,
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
          Row(
            children: [
              Icon(Icons.circle, color: context.agro.leaf, size: 8),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Actividades registradas',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, color: context.agro.muted),
                ),
              ),
              Text('Últimos 7 días',
                  style: TextStyle(
                      fontSize: 10,
                      color: context.agro.muted,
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
        color: context.agro.paper,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.agro.line),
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
            _ActivityRow(
                icon: Icons.water_drop_outlined,
                tint: context.agro.blue,
                title: 'Riego programado',
                detail: 'Viñedo La Esperanza · Hace 25 min',
                status: 'Pendiente'),
            const Divider(height: 22),
            _ActivityRow(
                icon: Icons.grass_outlined,
                tint: context.agro.leaf,
                title: 'Control de malezas',
                detail: 'Parcela El Nogal · Ayer',
                status: 'Sincronizado'),
            const Divider(height: 22),
            _ActivityRow(
                icon: Icons.inventory_2_outlined,
                tint: context.agro.amber,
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
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: context.agro.ink)),
              const SizedBox(height: 3),
              Text(detail,
                  style: TextStyle(fontSize: 10, color: context.agro.muted)),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
              color: pending ? context.agro.warm : context.agro.soft,
              borderRadius: BorderRadius.circular(99)),
          child: Text(status,
              style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  color: pending ? context.agro.amber : context.agro.leaf)),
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
          color: context.agro.soft, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded,
              color: context.agro.forestSoft, size: 17),
          const SizedBox(width: 10),
          Expanded(
              child: Text(
                  'Esta maqueta utiliza información ficticia. Los cambios que realices solo viven durante la sesión.',
                  style: TextStyle(
                      color: context.agro.forestSoft,
                      fontSize: 11,
                      height: 1.4))),
        ],
      ),
    );
  }
}
