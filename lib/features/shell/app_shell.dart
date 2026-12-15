import 'package:material_ui/material_ui.dart';

import '../../core/data/datos_locales.dart';
import '../../core/data/mock_data.dart';
import '../../core/theme/app_theme.dart';
import '../agro_ai/agro_ai_screen.dart';
import '../catalog/catalog_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../profile/profile_screen.dart';
import '../sync/sync_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell(
      {required this.userName,
      this.datos,
      this.analizarIa,
      required this.userRole,
      required this.organizationName,
      required this.loadInventoryAlerts,
      required this.onSignOut,
      super.key});

  final DatosLocales? datos;
  final AnalizarIa? analizarIa;
  final String userName;
  final String userRole;
  final String organizationName;
  final InventoryAlertsLoader loadInventoryAlerts;
  final VoidCallback onSignOut;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;
  late bool _isOffline = widget.datos?.sincronizarRemoto == null;
  late int _pendingCount = widget.datos?.pendientes ?? MockData.pendingCount;
  int _syncRevision = 0;

  static const _titles = [
    'Inicio',
    'Productores',
    'Parcelas',
    'Lotes',
    'Insumos',
    'Actividades',
    'Inventario',
    'Usuarios y roles',
    'AgroSmart IA',
    'Sincronización',
    'Perfil',
  ];

  static const _icons = [
    Icons.space_dashboard_outlined,
    Icons.groups_2_outlined,
    Icons.terrain_outlined,
    Icons.grid_view_rounded,
    Icons.inventory_2_outlined,
    Icons.event_note_outlined,
    Icons.warehouse_outlined,
    Icons.admin_panel_settings_outlined,
    Icons.auto_awesome_outlined,
    Icons.sync_rounded,
    Icons.person_outline_rounded,
  ];

  void _selectPage(int index) {
    setState(() => _selectedIndex = index);
  }

  List<Widget> _buildPages() {
    return [
      DashboardScreen(
          modulos: widget.datos?.modulos,
          onNavigate: _selectPage,
          isOffline: _isOffline,
          pendingCount: _pendingCount),
      for (var index = 1; index <= 7; index++)
        CatalogScreen(
          key: ValueKey('catalog-$index'),
          datos: widget.datos,
          indice: index,
          module: widget.datos?.modulos[index] ?? MockData.modules[index]!,
          onItemAdded: () => setState(() {
            _pendingCount = widget.datos?.pendientes ?? _pendingCount + 1;
            if (widget.datos != null) _syncRevision++;
          }),
          syncRevision: _syncRevision,
        ),
      AgroAiScreen(
        key: const ValueKey('agro-ai'),
        loadInventoryAlerts: widget.loadInventoryAlerts,
        dataRevision: _syncRevision,
        analizar: widget.analizarIa,
      ),
      SyncScreen(
        datos: widget.datos,
        isOffline: _isOffline,
        pendingCount: _pendingCount,
        onConnectivityChanged: (value) => setState(() => _isOffline = value),
        onSyncCompleted: () async {
          await widget.datos?.sincronizar();
          if (!mounted) return;
          setState(() {
            _pendingCount = widget.datos?.pendientes ?? 0;
            _syncRevision += 1;
          });
        },
      ),
      ProfileScreen(
        conectado: widget.datos?.sincronizarRemoto != null,
        userName: widget.datos?.nombre ?? widget.userName,
        organizationName: widget.organizationName,
        roles: widget.datos?.roles ?? [widget.userRole],
        isOffline: _isOffline,
        pendingCount: _pendingCount,
        onSignOut: widget.onSignOut,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final desktop = width >= 920;
    final selectedBottom = switch (_selectedIndex) {
      1 => 1,
      2 => 2,
      6 => 3,
      _ => 0,
    };

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            if (!desktop) ...[
              Container(
                width: 29,
                height: 29,
                decoration: BoxDecoration(
                    color: AppColors.forest,
                    borderRadius: BorderRadius.circular(9)),
                child: const Icon(Icons.eco_rounded,
                    color: Colors.white, size: 17),
              ),
              const SizedBox(width: 9),
            ],
            Expanded(
              child: Text(
                _titles[_selectedIndex],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          _ConnectivityAction(
              isOffline: _isOffline,
              onToggle: () => setState(() => _isOffline = !_isOffline)),
          const SizedBox(width: 8),
          PopupMenuButton<String>(
            tooltip: 'Perfil',
            offset: const Offset(0, 48),
            onSelected: (value) {
              if (value == 'logout') widget.onSignOut();
              if (value == 'profile') _selectPage(10);
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                  value: 'profile',
                  child: ListTile(
                      leading: Icon(Icons.person_outline),
                      title: Text('Mi perfil'),
                      contentPadding: EdgeInsets.zero)),
              PopupMenuDivider(),
              PopupMenuItem(
                  value: 'logout',
                  child: ListTile(
                      leading: Icon(Icons.logout_rounded),
                      title: Text('Cerrar sesión'),
                      contentPadding: EdgeInsets.zero)),
            ],
            child: Padding(
              padding: const EdgeInsets.only(left: 4, right: 17),
              child: CircleAvatar(
                radius: 17,
                backgroundColor: const Color(0xFFDCE9D2),
                child: Text(
                    widget.userName.isNotEmpty ? widget.userName[0] : 'A',
                    style: const TextStyle(
                        color: AppColors.forest,
                        fontSize: 12,
                        fontWeight: FontWeight.w800)),
              ),
            ),
          ),
        ],
      ),
      drawer: desktop ? null : _buildDrawer(context),
      body: Row(
        children: [
          if (desktop) _buildSidebar(context, expanded: width >= 1160),
          Expanded(
            child: IndexedStack(
              index: _selectedIndex,
              children: _buildPages(),
            ),
          ),
        ],
      ),
      bottomNavigationBar: desktop
          ? null
          : NavigationBar(
              height: 68,
              selectedIndex: selectedBottom,
              onDestinationSelected: (value) =>
                  _selectPage([0, 1, 2, 6][value]),
              destinations: const [
                NavigationDestination(
                    icon: Icon(Icons.space_dashboard_outlined),
                    selectedIcon: Icon(Icons.space_dashboard_rounded),
                    label: 'Inicio'),
                NavigationDestination(
                    icon: Icon(Icons.groups_2_outlined),
                    selectedIcon: Icon(Icons.groups_2_rounded),
                    label: 'Productores'),
                NavigationDestination(
                    icon: Icon(Icons.terrain_outlined),
                    selectedIcon: Icon(Icons.terrain_rounded),
                    label: 'Parcelas'),
                NavigationDestination(
                    icon: Icon(Icons.warehouse_outlined),
                    selectedIcon: Icon(Icons.warehouse_rounded),
                    label: 'Inventario'),
              ],
            ),
    );
  }

  Widget _buildDrawer(BuildContext context) {
    return Drawer(
      backgroundColor: Colors.white,
      child: SafeArea(
        child: Column(
          children: [
            const _BrandHeader(expanded: true),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 13, 12, 12),
                itemCount: _titles.length,
                itemBuilder: (context, index) => _NavigationItem(
                  title: _titles[index],
                  icon: _icons[index],
                  selected: _selectedIndex == index,
                  onTap: () {
                    Navigator.pop(context);
                    _selectPage(index);
                  },
                ),
              ),
            ),
            const Divider(height: 1),
            _UserFooter(
                name: widget.datos?.nombre ?? widget.userName,
                role: widget.datos?.roles.join(", ") ?? widget.userRole,
                expanded: true),
          ],
        ),
      ),
    );
  }

  Widget _buildSidebar(BuildContext context, {required bool expanded}) {
    return Container(
      width: expanded ? 244 : 78,
      decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(right: BorderSide(color: AppColors.line))),
      child: Column(
        children: [
          _BrandHeader(expanded: expanded),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(10, 14, 10, 14),
              itemCount: _titles.length,
              itemBuilder: (context, index) => _NavigationItem(
                title: _titles[index],
                icon: _icons[index],
                selected: _selectedIndex == index,
                expanded: expanded,
                onTap: () => _selectPage(index),
              ),
            ),
          ),
          const Divider(height: 1),
          _UserFooter(
              name: widget.datos?.nombre ?? widget.userName,
              role: widget.datos?.roles.join(", ") ?? widget.userRole,
              expanded: expanded),
        ],
      ),
    );
  }
}

class _ConnectivityAction extends StatelessWidget {
  const _ConnectivityAction({required this.isOffline, required this.onToggle});

  final bool isOffline;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message:
          isOffline ? 'Activar conexión simulada' : 'Activar modo sin conexión',
      child: InkWell(
        onTap: onToggle,
        borderRadius: BorderRadius.circular(99),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
              color:
                  isOffline ? const Color(0xFFFFF2DD) : const Color(0xFFE8F3EB),
              borderRadius: BorderRadius.circular(99)),
          child: Row(
            children: [
              Icon(isOffline ? Icons.wifi_off_rounded : Icons.wifi_rounded,
                  color: isOffline ? AppColors.amber : AppColors.leaf,
                  size: 14),
              const SizedBox(width: 6),
              Text(isOffline ? 'Offline' : 'Online',
                  style: TextStyle(
                      color: isOffline ? AppColors.amber : AppColors.leaf,
                      fontWeight: FontWeight.w800,
                      fontSize: 10)),
            ],
          ),
        ),
      ),
    );
  }
}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader({required this.expanded});

  final bool expanded;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          EdgeInsets.symmetric(horizontal: expanded ? 20 : 0, vertical: 20),
      child: Row(
        mainAxisAlignment:
            expanded ? MainAxisAlignment.start : MainAxisAlignment.center,
        children: [
          Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                  color: AppColors.forest,
                  borderRadius: BorderRadius.circular(12)),
              child:
                  const Icon(Icons.eco_rounded, color: Colors.white, size: 21)),
          if (expanded) ...[
            const SizedBox(width: 10),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'AgroSmart AI',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: AppColors.forest,
                        fontSize: 15,
                        fontWeight: FontWeight.w800),
                  ),
                  Text(
                    'GESTIÓN AGRÍCOLA',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: AppColors.muted,
                        fontSize: 8,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _NavigationItem extends StatelessWidget {
  const _NavigationItem(
      {required this.title,
      required this.icon,
      required this.selected,
      required this.onTap,
      this.expanded = true});

  final String title;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Tooltip(
        message: expanded ? '' : title,
        child: Material(
          color: selected ? const Color(0xFFEAF1E5) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              height: 45,
              padding: EdgeInsets.symmetric(horizontal: expanded ? 12 : 0),
              child: Row(
                mainAxisAlignment: expanded
                    ? MainAxisAlignment.start
                    : MainAxisAlignment.center,
                children: [
                  Icon(icon,
                      color: selected ? AppColors.forest : AppColors.muted,
                      size: 19),
                  if (expanded) ...[
                    const SizedBox(width: 12),
                    Expanded(
                        child: Text(title,
                            style: TextStyle(
                                color: selected
                                    ? AppColors.forest
                                    : AppColors.muted,
                                fontSize: 12,
                                fontWeight: selected
                                    ? FontWeight.w800
                                    : FontWeight.w600))),
                    if (title == 'Sincronización')
                      Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                              color: AppColors.amber, shape: BoxShape.circle)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UserFooter extends StatelessWidget {
  const _UserFooter(
      {required this.name, required this.role, required this.expanded});

  final String name;
  final String role;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          EdgeInsets.symmetric(horizontal: expanded ? 16 : 0, vertical: 15),
      child: Row(
        mainAxisAlignment:
            expanded ? MainAxisAlignment.start : MainAxisAlignment.center,
        children: [
          const CircleAvatar(
              radius: 17,
              backgroundColor: Color(0xFFDCE9D2),
              child: Icon(Icons.person_outline_rounded,
                  color: AppColors.forest, size: 18)),
          if (expanded) ...[
            const SizedBox(width: 10),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: AppColors.ink,
                          fontSize: 11,
                          fontWeight: FontWeight.w800)),
                  Text(role,
                      style:
                          const TextStyle(color: AppColors.muted, fontSize: 9))
                ])),
            const Icon(Icons.more_horiz_rounded,
                color: AppColors.muted, size: 18),
          ],
        ],
      ),
    );
  }
}
