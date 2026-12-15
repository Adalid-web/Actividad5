import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/section_heading.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({
    required this.userName,
    required this.organizationName,
    required this.roles,
    required this.isOffline,
    this.conectado = false,
    required this.pendingCount,
    required this.onSignOut,
    super.key,
  });

  final String userName;
  final String organizationName;
  final List<String> roles;
  final bool isOffline;
  final bool conectado;
  final int pendingCount;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final pendientes = pendingCount == 1
        ? '1 cambio pendiente'
        : '$pendingCount cambios pendientes';
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(26, 18, 26, 30),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeading(
                title: 'Perfil',
                subtitle: 'Usuario, organización y estado local de la cuenta.',
              ),
              const SizedBox(height: 20),
              _ProfileCard(
                icon: Icons.person_outline_rounded,
                title: 'Usuario',
                value: userName,
              ),
              const SizedBox(height: 12),
              _ProfileCard(
                icon: Icons.apartment_rounded,
                title: 'Organización',
                value: organizationName,
              ),
              const SizedBox(height: 12),
              _ProfileCard(
                icon: Icons.admin_panel_settings_outlined,
                title: 'Roles',
                value: roles.isEmpty ? 'Sin roles asignados' : roles.join(', '),
              ),
              const SizedBox(height: 12),
              _ProfileCard(
                icon: isOffline ? Icons.cloud_off_rounded : Icons.cloud_done,
                title: 'Sincronización',
                value: isOffline
                    ? '$pendientes · modo sin conexión'
                    : '$pendientes · ${conectado ? 'modo conectado' : 'conexión simulada'}',
                valueColor: pendingCount > 0 ? AppColors.amber : AppColors.leaf,
              ),
              const SizedBox(height: 20),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF8E9),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFF0E1BF)),
                ),
                child: const Text(
                  'Cuenta de demostración local. No hay autenticación real ni '
                  'conexión con un servicio remoto.',
                  style: TextStyle(
                    color: AppColors.ink,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              OutlinedButton.icon(
                onPressed: onSignOut,
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Cerrar sesión'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.icon,
    required this.title,
    required this.value,
    this.valueColor = AppColors.ink,
  });

  final IconData icon;
  final String title;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        children: [
          Icon(icon, color: AppColors.forest, size: 21),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: TextStyle(
                    color: valueColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
