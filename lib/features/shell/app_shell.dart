import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/data/datos_locales.dart';
import '../../core/data/conectividad.dart';
import '../../core/data/mock_data.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/appearance.dart';
import '../../core/widgets/salida_app.dart';
import '../agro_ai/agro_ai_screen.dart';
import '../catalog/catalog_screen.dart';
import '../users/team_screen.dart';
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
      this.onSeguridad,
      this.equipoRemoto = false,
      super.key});

  final DatosLocales? datos;
  final AnalizarIa? analizarIa;
  final String userName;
  final String userRole;
  final String organizationName;
  final InventoryAlertsLoader loadInventoryAlerts;
  final VoidCallback onSignOut;
  final VoidCallback? onSeguridad;
  final bool equipoRemoto;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;
  Conexion _conexion = Conexion.sinInternet;
  EstadoRed _estadoRed = const EstadoRed();
  bool get _isOffline => !_conexion.disponible;
  bool get _servidorConfigurado => widget.datos?.sincronizarRemoto != null;
  Timer? _monitor;
  Future<void>? _sincronizacion;
  DateTime? _ultimoIntento;
  int _fallosConsecutivos = 0;
  String? _errorSincronizacion;
  bool _consultandoConexion = false;

  @override
  void initState() {
    super.initState();
    if (widget.datos != null) {
      _consultarConexion();
      _monitor = Timer.periodic(const Duration(seconds: 5), (_) {
        _consultarConexion();
      });
    }
  }

  @override
  void dispose() {
    _monitor?.cancel();
    super.dispose();
  }

  Future<void> _consultarConexion() async {
    if (_consultandoConexion) return;
    _consultandoConexion = true;
    try {
      final anterior = _conexion;
      final detalle = await Conexion.detalle();
      final conexion = detalle.conexion;
      if (!mounted) return;
      if (conexion != anterior || detalle.resumen != _estadoRed.resumen) {
        setState(() {
          _conexion = conexion;
          _estadoRed = detalle;
        });
      }
      if (!_servidorConfigurado || !conexion.disponible) return;
      final transcurrido = _ultimoIntento == null ||
          DateTime.now().difference(_ultimoIntento!) >=
              Duration(seconds: (5 * (1 << _fallosConsecutivos)).clamp(5, 120));
      if (!anterior.disponible || transcurrido) {
        unawaited(_sincronizarAutomaticamente());
      }
    } finally {
      _consultandoConexion = false;
    }
  }

  Future<void> _sincronizarAutomaticamente() async {
    if (!_conexion.disponible || !_servidorConfigurado) return;
    try {
      await _sincronizar();
    } catch (_) {
      // El estado de la cola se conserva; el siguiente ciclo reintenta.
    }
  }

  Future<void> _sincronizar() async {
    if (_sincronizacion != null) return _sincronizacion!;
    if (!_conexion.disponible || !_servidorConfigurado) {
      throw StateError('No pudimos conectar. Inténtalo de nuevo.');
    }
    _ultimoIntento = DateTime.now();
    setState(() => _errorSincronizacion = null);
    final trabajo = widget.datos!.sincronizar();
    _sincronizacion = trabajo;
    try {
      await trabajo;
      _fallosConsecutivos = 0;
    } catch (_) {
      _fallosConsecutivos = (_fallosConsecutivos + 1).clamp(0, 5);
      if (mounted) {
        setState(() => _errorSincronizacion =
            'No pudimos conectar. Los cambios se conservan.');
      }
      rethrow;
    } finally {
      _sincronizacion = null;
      if (mounted) {
        setState(() {
          _pendingCount = widget.datos!.pendientes;
          _syncRevision++;
        });
      }
    }
  }

  void _registroGuardado() {
    setState(() {
      _pendingCount = widget.datos?.pendientes ?? _pendingCount + 1;
      if (widget.datos != null) _syncRevision++;
    });
    _sincronizarAutomaticamente();
  }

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

  final _visited = <int>{0};
  final _catalogos = {
    for (var i = 1; i <= 7; i++) i: GlobalKey<CatalogScreenState>()
  };

  void _selectPage(int index) {
    setState(() {
      _visited.add(index);
      _selectedIndex = index;
    });
  }

  List<Widget> _buildPages() {
    return [
      DashboardScreen(
          datos: widget.datos,
          userName: widget.userName,
          modulos: widget.datos?.modulos,
          onNavigate: _selectPage,
          isOffline: _isOffline,
          pendingCount: _pendingCount),
      for (var index = 1; index <= 6; index++)
        CatalogScreen(
          key: _catalogos[index],
          onVolverInicio: () => _selectPage(0),
          datos: widget.datos,
          indice: index,
          module: widget.datos?.modulos[index] ?? MockData.modules[index]!,
          onItemAdded: _registroGuardado,
          onRecargar: _servidorConfigurado ? _sincronizar : null,
          syncRevision: _syncRevision,
        ),
      TeamScreen(
        organizacion: widget.datos?.idOrganizacion,
        remoto: widget.equipoRemoto,
        conectado: !_isOffline,
        onSalir: widget.onSignOut,
      ),
      AgroAiScreen(
        datos: widget.datos,
        key: const ValueKey('agro-ai'),
        loadInventoryAlerts: widget.loadInventoryAlerts,
        dataRevision: _syncRevision,
        analizar: _isOffline ? null : widget.analizarIa,
      ),
      SyncScreen(
        datos: widget.datos,
        isOffline: _isOffline,
        pendingCount: _pendingCount,
        estadoRed: _estadoRed,
        onConnectivityChanged: (_) => _consultarConexion(),
        onSyncCompleted: _sincronizar,
        automaticSyncing: _sincronizacion != null,
        automaticError: _errorSincronizacion,
        onVincularCuenta: _servidorConfigurado ? null : widget.onSignOut,
      ),
      ProfileScreen(
        conectado: widget.datos?.sincronizarRemoto != null,
        userName: widget.datos?.nombre ?? widget.userName,
        organizationName: widget.organizationName,
        roles: widget.datos?.roles ?? [widget.userRole],
        isOffline: _isOffline,
        pendingCount: _pendingCount,
        onSignOut: widget.onSignOut,
        onSeguridad: widget.onSeguridad,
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

    return SalidaApp(
      onBack: () {
        if (_catalogos[_selectedIndex]?.currentState?.cerrarBusqueda() ==
            true) {
          return true;
        }
        if (_selectedIndex == 0) return false;
        _selectPage(0);
        return true;
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: desktop ? 24 : 0,
          title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_titles[_selectedIndex],
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                if (widget.equipoRemoto)
                  Text(widget.organizationName,
                      style: Theme.of(context).textTheme.labelSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis)
              ]),
          actions: [
            const AppearanceMenu(),
            _ConnectivityAction(
                conexion: _conexion,
                actualizando: _sincronizacion != null,
                onRefresh: _consultarConexion),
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
                  backgroundColor: context.agro.soft,
                  child: Text(
                      widget.userName.isNotEmpty ? widget.userName[0] : 'A',
                      style: TextStyle(
                          color: context.agro.forest,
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
                children: [
                  for (final (index, page) in _buildPages().indexed)
                    if (_visited.contains(index))
                      page
                    else
                      const SizedBox.shrink(),
                ],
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
      ),
    );
  }

  Widget _buildDrawer(BuildContext context) {
    return Drawer(
      backgroundColor: context.agro.paper,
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
      decoration: BoxDecoration(
          color: context.agro.paper,
          border: Border(right: BorderSide(color: context.agro.line))),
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
  const _ConnectivityAction(
      {required this.conexion,
      required this.actualizando,
      required this.onRefresh});

  final Conexion conexion;
  final bool actualizando;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final color = conexion.disponible ? context.agro.leaf : context.agro.amber;
    return Tooltip(
      message: actualizando ? 'Sincronizando cambios' : conexion.etiqueta,
      child: InkWell(
        onTap: onRefresh,
        borderRadius: BorderRadius.circular(99),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          decoration: BoxDecoration(
            color: conexion.disponible ? context.agro.soft : context.agro.warm,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(
                actualizando
                    ? Icons.sync_rounded
                    : switch (conexion) {
                        Conexion.wifi => Icons.wifi_rounded,
                        Conexion.datos => Icons.signal_cellular_alt_rounded,
                        Conexion.ethernet => Icons.settings_ethernet,
                        Conexion.ethernetLocal => Icons.settings_ethernet,
                        Conexion.internet => Icons.public,
                        Conexion.sinInternet => Icons.wifi_off_rounded,
                      },
                color: color,
                size: 16),
            const SizedBox(width: 4),
            Text(actualizando ? 'Sincronizando' : conexion.etiqueta,
                style: TextStyle(
                    color: color, fontWeight: FontWeight.w700, fontSize: 10)),
          ]),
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
                  color: AppColors.constructBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: AppColors.signal.withValues(alpha: 0.45))),
              child: const Icon(Icons.eco_rounded,
                  color: AppColors.lime, size: 21)),
          if (expanded) ...[
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'AgroSmart AI',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: context.agro.forest,
                        fontSize: 15,
                        fontWeight: FontWeight.w800),
                  ),
                  Text(
                    'GESTIÓN AGRÍCOLA',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: context.agro.muted,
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
          color: selected ? context.agro.soft : Colors.transparent,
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
                      color:
                          selected ? context.agro.forest : context.agro.muted,
                      size: 19),
                  if (expanded) ...[
                    const SizedBox(width: 12),
                    Expanded(
                        child: Text(title,
                            style: TextStyle(
                                color: selected
                                    ? context.agro.forest
                                    : context.agro.muted,
                                fontSize: 12,
                                fontWeight: selected
                                    ? FontWeight.w800
                                    : FontWeight.w600))),
                    if (title == 'Sincronización')
                      Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                              color: context.agro.amber,
                              shape: BoxShape.circle)),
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
          CircleAvatar(
              radius: 17,
              backgroundColor: context.agro.soft,
              child: Icon(Icons.person_outline_rounded,
                  color: context.agro.forest, size: 18)),
          if (expanded) ...[
            const SizedBox(width: 10),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(name,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: context.agro.ink,
                          fontSize: 11,
                          fontWeight: FontWeight.w800)),
                  Text(role,
                      style: TextStyle(color: context.agro.muted, fontSize: 9))
                ])),
            Icon(Icons.more_horiz_rounded, color: context.agro.muted, size: 18),
          ],
        ],
      ),
    );
  }
}
