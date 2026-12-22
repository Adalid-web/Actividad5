import 'package:material_ui/material_ui.dart';

import '../../core/data/datos_locales.dart';
import '../../core/models/agro_models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_status_chip.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/dialogo.dart';
import '../../core/widgets/section_heading.dart';
import '../inspector/ui/inspector_screen.dart';
import '../sync/fichas_productor_screen.dart';

class CatalogScreen extends StatefulWidget {
  const CatalogScreen(
      {this.datos,
      this.indice = 0,
      required this.module,
      required this.onItemAdded,
      required this.syncRevision,
      this.onVolverInicio,
      this.onRecargar,
      super.key});

  final DatosLocales? datos;
  final int indice;
  final CatalogModule module;
  final VoidCallback onItemAdded;
  final int syncRevision;
  final VoidCallback? onVolverInicio;
  final Future<void> Function()? onRecargar;

  @override
  CatalogScreenState createState() => CatalogScreenState();
}

class CatalogScreenState extends State<CatalogScreen> {
  late final TextEditingController _searchController;
  late List<CatalogItem> _items;
  String _filter = 'Todos';
  late int _lastSyncRevision;

  bool cerrarBusqueda() {
    if (_searchController.text.isEmpty) return false;
    _searchController.clear();
    FocusManager.instance.primaryFocus?.unfocus();
    return true;
  }

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _items = List<CatalogItem>.of(widget.module.items);
    _lastSyncRevision = widget.syncRevision;
    _searchController.addListener(() => setState(() {}));
  }

  @override
  void didUpdateWidget(covariant CatalogScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.datos != null) {
      _items = List.of(widget.module.items);
      return;
    }
    if (oldWidget.module.title != widget.module.title) {
      _items = List<CatalogItem>.of(widget.module.items);
      _searchController.clear();
      _filter = 'Todos';
    }
    if (_lastSyncRevision != widget.syncRevision) {
      _items = _items.map((item) {
        if (item.state != SyncState.pending) return item;
        return CatalogItem(
          title: item.title,
          subtitle: item.subtitle,
          detail: item.detail,
          tag: item.tag,
          state: SyncState.synced,
          icon: item.icon,
        );
      }).toList();
      _lastSyncRevision = widget.syncRevision;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<CatalogItem> get _visibleItems {
    final query = _searchController.text.trim().toLowerCase();
    final origen = _filter == 'Dados de baja'
        ? widget.datos?.archivados[widget.indice] ?? <CatalogItem>[]
        : _items;
    return origen.where((item) {
      final matchesQuery = query.isEmpty ||
          '${item.title} ${item.subtitle} ${item.detail} ${item.tag}'
              .toLowerCase()
              .contains(query);
      final matchesFilter = switch (_filter) {
        'Pendientes' => item.state == SyncState.pending,
        'Sincronizados' => item.state == SyncState.synced,
        'Locales' => item.state == SyncState.localOnly,
        _ => true,
      };
      return matchesQuery && matchesFilter;
    }).toList();
  }

  Future<void> _revertir(CatalogItem item) async {
    final aceptar = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
                title: const Text('¿Revertir movimiento?'),
                content: Text('${item.title} · ${item.subtitle}'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Cancelar')),
                  TextButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Revertir'))
                ]));
    if (aceptar != true || !mounted) return;
    try {
      await widget.datos!.revertir(item);
      if (mounted) widget.onItemAdded();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content:
                Text('No se pudo revertir. Revise el saldo y el movimiento.')));
      }
    }
  }

  Future<void> _eliminarRegistro(CatalogItem item) async {
    final aceptar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Dar de baja este registro?'),
        content: Text(item.title),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Dar de baja')),
        ],
      ),
    );
    if (aceptar != true || !mounted) return;
    try {
      await widget.datos!.eliminarRegistro(widget.indice, item);
      if (mounted) widget.onItemAdded();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'No se pudo dar de baja. Revisa las dependencias activas y la versión del registro.'),
        ));
      }
    }
  }

  Future<void> _abrirInspector() async {
    final guardado = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => InspectorScreen(
          datos: widget.datos, onVolverInicio: widget.onVolverInicio),
    ));
    if (guardado == true && mounted) widget.onItemAdded();
  }

  Future<void> _addItem([CatalogItem? anterior]) async {
    if (widget.datos?.puedeGestionarCatalogo(widget.indice,
            accion: anterior == null ? 'crear' : 'editar') ==
        false) {
      return;
    }
    final datos = widget.datos;
    final i = widget.indice;
    final tabla = {2: 1, 3: 2, 4: 0, 5: 2, 6: 4}[i];
    final opciones = datos?.opciones[tabla];
    final campoReferencia = {
      2: 'productor_id',
      3: 'parcela_id',
      4: 'unidad_medida_id',
      5: 'parcela_id'
    }[i];
    final anteriorReferencia = anterior?.campos[campoReferencia] as String?;
    String? referencia = opciones?.containsKey(anteriorReferencia) == true
        ? anteriorReferencia
        : opciones?.keys.firstOrNull;
    final atributos = switch (i) {
      1 => ['nombre_completo', 'comunidad', 'telefono'],
      2 => ['nombre', 'ubicacion', 'superficie_ha'],
      3 => ['cultivo', 'variedad', 'fecha_siembra'],
      4 => ['nombre', 'categoria', 'stock_minimo'],
      5 => ['titulo', 'descripcion', 'fecha_programada'],
      _ => ['', '', ''],
    };
    String? editar(int posicion) =>
        anterior?.campos[atributos[posicion]]?.toString();
    final titleController = TextEditingController(text: editar(0));
    final subtitleController = TextEditingController(text: editar(1));
    final detailController = TextEditingController(text: editar(2));
    final campos = datos == null
        ? null
        : const {
            1: ['Nombre completo', 'Comunidad', 'Teléfono'],
            2: ['Nombre', 'Ubicación', 'Superficie (ha)'],
            3: ['Cultivo', 'Variedad', 'Siembra (AAAA-MM-DD, por defecto hoy)'],
            4: ['Nombre', 'Categoría', 'Stock mínimo'],
            5: ['Título', 'Descripción', 'Fecha (AAAA-MM-DD, por defecto hoy)'],
            6: ['Tipo (entrada o salida)', 'Cantidad', 'Motivo'],
            7: ['Nombre completo', 'Correo', 'Rol local de productor'],
          }[i];
    final shouldAdd = await mostrarDialogoCompleto<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title:
            Text(anterior == null ? widget.module.addLabel : 'Editar registro'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (opciones != null)
                DropdownButtonFormField<String>(
                    initialValue: referencia,
                    isExpanded: true,
                    decoration: InputDecoration(
                        labelText: const {
                      0: 'Unidad',
                      1: 'Productor',
                      2: 'Parcela',
                      4: 'Insumo'
                    }[tabla]),
                    items: [
                      for (final e in opciones.entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value))
                    ],
                    onChanged: (v) => referencia = v),
              TextField(
                  controller: titleController,
                  autofocus: true,
                  decoration: InputDecoration(
                      labelText: campos?[0] ?? 'Nombre o descripción')),
              const SizedBox(height: 12),
              TextField(
                  controller: subtitleController,
                  decoration: InputDecoration(
                      labelText: campos?[1] ?? 'Responsable / ubicación')),
              const SizedBox(height: 12),
              if (datos == null || i != 7)
                TextField(
                    controller: detailController,
                    decoration: InputDecoration(
                        labelText: campos?[2] ?? 'Detalle adicional')),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar')),
          ElevatedButton(
              onPressed: () => Navigator.pop(
                  dialogContext, titleController.text.trim().isNotEmpty),
              child: Text(anterior == null ? 'Agregar' : 'Guardar cambios')),
        ],
      ),
    );

    if (shouldAdd == true && mounted && datos != null) {
      try {
        if (tabla != null && referencia == null) {
          throw StateError('Falta una referencia');
        }
        await datos.agregar(
            i,
            titleController.text.trim(),
            subtitleController.text.trim(),
            detailController.text.trim(),
            referencia,
            anterior: anterior);
        if (mounted) widget.onItemAdded();
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'No se pudo guardar. Revise los campos, las referencias y el saldo.')));
        }
      }
    } else if (shouldAdd == true && mounted) {
      setState(() {
        _items.insert(
          0,
          CatalogItem(
            title: titleController.text.trim(),
            subtitle: subtitleController.text.trim().isEmpty
                ? 'Registro local de demostración'
                : subtitleController.text.trim(),
            detail: detailController.text.trim().isEmpty
                ? 'Creado en este dispositivo.'
                : detailController.text.trim(),
            tag: 'Nuevo registro',
            state: SyncState.pending,
            icon: widget.module.icon,
          ),
        );
      });
      widget.onItemAdded();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                'Registro agregado localmente · Pendiente de sincronización')),
      );
    }
    titleController.dispose();
    subtitleController.dispose();
    detailController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visibleItems = _visibleItems;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeading(
                title: widget.module.title,
                subtitle: widget.module.description,
                action:
                    widget.datos?.puedeGestionarCatalogo(widget.indice) == false
                        ? null
                        : ElevatedButton.icon(
                            onPressed: () => _addItem(),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: Text(widget.module.addLabel),
                          ),
              ),
              if (widget.onRecargar != null) ...[
                TextButton.icon(
                    onPressed: () async {
                      try {
                        await widget.onRecargar!();
                      } catch (_) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                              content: Text(
                                  'No se pudo completar la sincronización. Los datos locales se conservan.')));
                        }
                      }
                    },
                    icon: const Icon(Icons.refresh),
                    label: const Text('Actualizar registros del equipo')),
              ],
              if (widget.indice == 1 && widget.datos?.rolesRemotos == null) ...[
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: () async {
                    await Navigator.of(context).push<void>(MaterialPageRoute(
                      builder: (_) => const FichasProductorScreen(),
                    ));
                    if (mounted) widget.onVolverInicio?.call();
                  },
                  icon: const Icon(Icons.history),
                  label:
                      const Text('Consultar fichas del laboratorio anteriores'),
                ),
              ],
              if (widget.indice == 5 &&
                  widget.datos != null &&
                  widget.datos!.puedeGestionarCatalogo(5)) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                    onPressed: _abrirInspector,
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: const Text('Registrar inspección de campo')),
              ],
              const SizedBox(height: 21),
              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                    color: context.agro.paper,
                    borderRadius: BorderRadius.circular(17),
                    border: Border.all(color: context.agro.line)),
                child: Column(
                  children: [
                    TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        hintText: widget.module.searchHint,
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        suffixIcon: _searchController.text.isNotEmpty
                            ? IconButton(
                                onPressed: _searchController.clear,
                                icon: const Icon(Icons.close_rounded, size: 18))
                            : null,
                      ),
                    ),
                    const SizedBox(height: 13),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _FilterChip(
                              label: 'Todos',
                              selected: _filter == 'Todos',
                              onTap: () => setState(() => _filter = 'Todos')),
                          const SizedBox(width: 7),
                          if (widget.datos?.puedeConsultarArchivados == true &&
                              widget.indice <= 5) ...[
                            _FilterChip(
                                label:
                                    'Dados de baja (${widget.datos?.archivados[widget.indice]?.length ?? 0})',
                                selected: _filter == 'Dados de baja',
                                onTap: () =>
                                    setState(() => _filter = 'Dados de baja')),
                            const SizedBox(width: 7),
                          ],
                          _FilterChip(
                              label: 'Pendientes',
                              selected: _filter == 'Pendientes',
                              onTap: () =>
                                  setState(() => _filter = 'Pendientes')),
                          const SizedBox(width: 7),
                          _FilterChip(
                              label: 'Sincronizados',
                              selected: _filter == 'Sincronizados',
                              onTap: () =>
                                  setState(() => _filter = 'Sincronizados')),
                          const SizedBox(width: 7),
                          _FilterChip(
                              label: 'Locales',
                              selected: _filter == 'Locales',
                              onTap: () => setState(() => _filter = 'Locales')),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 13),
              Row(
                children: [
                  Text('${visibleItems.length} registros',
                      style: TextStyle(
                          fontSize: 12,
                          color: context.agro.muted,
                          fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Icon(Icons.sort_rounded, size: 15, color: context.agro.muted),
                  const SizedBox(width: 5),
                  Text('Más recientes',
                      style:
                          TextStyle(fontSize: 11, color: context.agro.muted)),
                ],
              ),
              const SizedBox(height: 11),
              if (visibleItems.isEmpty)
                const EmptyState(
                    title: 'No encontramos registros',
                    description:
                        'Prueba con otra búsqueda o cambia el filtro seleccionado.')
              else
                ...visibleItems.map((item) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _CatalogCard(
                          item: item,
                          editar: _filter != 'Dados de baja' &&
                                  widget.indice >= 1 &&
                                  widget.indice <= 5 &&
                                  widget.datos?.puedeGestionarCatalogo(
                                          widget.indice,
                                          accion: 'editar') ==
                                      true &&
                                  item.id != null
                              ? () => _addItem(item)
                              : null,
                          eliminar: _filter != 'Dados de baja' &&
                                  widget.indice >= 1 &&
                                  widget.indice <= 5 &&
                                  widget.datos?.puedeGestionarCatalogo(
                                          widget.indice,
                                          accion: 'eliminar') ==
                                      true &&
                                  item.id != null
                              ? () => _eliminarRegistro(item)
                              : null,
                          revertir: widget.datos?.puedeGestionarCatalogo(6) ==
                                      true &&
                                  widget.datos?.reversibles.containsKey(item) ==
                                      true
                              ? () => _revertir(item)
                              : null),
                    )),
            ],
          ),
        ),
      ),
    );
  }
}

class _CatalogCard extends StatelessWidget {
  const _CatalogCard(
      {required this.item, this.revertir, this.editar, this.eliminar});
  final VoidCallback? eliminar;
  final VoidCallback? editar;
  final VoidCallback? revertir;

  final CatalogItem item;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: context.agro.paper,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: context.agro.line)),
      child: Row(
        children: [
          Container(
            width: 43,
            height: 43,
            decoration: BoxDecoration(
                color: context.agro.soft,
                borderRadius: BorderRadius.circular(13)),
            child: Icon(item.icon, color: context.agro.forestSoft, size: 21),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(item.title,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: context.agro.ink)),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                          color: context.agro.soft,
                          borderRadius: BorderRadius.circular(99)),
                      child: Text(item.tag,
                          style: TextStyle(
                              color: context.agro.muted,
                              fontSize: 9,
                              fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(item.subtitle,
                    style: TextStyle(fontSize: 11, color: context.agro.muted)),
                const SizedBox(height: 3),
                Text(item.detail,
                    style: TextStyle(
                        fontSize: 12, color: context.agro.muted, height: 1.4)),
                const SizedBox(height: 8),
                AppStatusChip(state: item.state, compact: true),
              ],
            ),
          ),
          if (editar != null || eliminar != null)
            PopupMenuButton<String>(
              tooltip: 'Opciones del registro',
              onSelected: (accion) =>
                  accion == 'editar' ? editar!() : eliminar?.call(),
              itemBuilder: (_) => [
                if (editar != null)
                  const PopupMenuItem(
                      value: 'editar', child: Text('Editar registro')),
                if (eliminar != null)
                  const PopupMenuItem(
                      value: 'eliminar', child: Text('Dar de baja')),
              ],
            )
          else if (revertir != null)
            IconButton(
              tooltip: 'Revertir movimiento',
              onPressed: revertir,
              icon:
                  Icon(Icons.undo_rounded, size: 19, color: context.agro.muted),
            ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip(
      {required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(99),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? context.agro.forest : context.agro.soft,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
              color: selected ? context.agro.forest : context.agro.line),
        ),
        child: Text(label,
            style: TextStyle(
                color: selected ? context.agro.onForest : context.agro.muted,
                fontSize: 10,
                fontWeight: FontWeight.w700)),
      ),
    );
  }
}
