import 'package:material_ui/material_ui.dart';

import '../models/agro_models.dart';

abstract final class MockData {
  static const producerCount = 128;
  static const parcelCount = 86;
  static const lotCount = 214;
  static const pendingCount = 12;

  static final modules = <int, CatalogModule>{
    1: const CatalogModule(
      title: 'Productores',
      description: 'Personas y organizaciones que trabajan la tierra.',
      icon: Icons.groups_2_outlined,
      addLabel: 'Nuevo productor',
      searchHint: 'Buscar por nombre o comunidad...',
      items: [
        CatalogItem(
            title: 'María Fernanda Ruiz',
            subtitle: 'San Lorenzo · Asociación El Molino',
            detail: '18,5 ha registradas · 4 parcelas',
            tag: 'Productora activa',
            state: SyncState.synced,
            icon: Icons.person_outline),
        CatalogItem(
            title: 'José Luis Vargas',
            subtitle: 'Uriondo · La Compañía',
            detail: '12 ha registradas · 3 parcelas',
            tag: 'Productor activo',
            state: SyncState.pending,
            icon: Icons.person_outline),
        CatalogItem(
            title: 'Ana Belén Flores',
            subtitle: 'Padcaya · Cañas',
            detail: '7,2 ha registradas · 2 parcelas',
            tag: 'Productora activa',
            state: SyncState.synced,
            icon: Icons.person_outline),
        CatalogItem(
            title: 'Cooperativa Los Viñedos',
            subtitle: 'Uriondo · Calamuchita',
            detail: '42 ha registradas · 9 parcelas',
            tag: 'Organización',
            state: SyncState.localOnly,
            icon: Icons.business_outlined),
        CatalogItem(
            title: 'Carlos Méndez',
            subtitle: 'Tarija · Tolomosa',
            detail: '5,8 ha registradas · 1 parcela',
            tag: 'Productor activo',
            state: SyncState.synced,
            icon: Icons.person_outline),
      ],
    ),
    2: const CatalogModule(
      title: 'Parcelas',
      description: 'Superficie, ubicación y datos productivos de cada terreno.',
      icon: Icons.terrain_outlined,
      addLabel: 'Nueva parcela',
      searchHint: 'Buscar parcela, productor o comunidad...',
      items: [
        CatalogItem(
            title: 'Viñedo La Esperanza',
            subtitle: 'María Fernanda Ruiz · San Lorenzo',
            detail: '4,5 ha · Uva Moscatel · Riego por goteo',
            tag: 'En producción',
            state: SyncState.synced,
            icon: Icons.landscape_outlined),
        CatalogItem(
            title: 'Parcela El Nogal',
            subtitle: 'José Luis Vargas · Uriondo',
            detail: '3,2 ha · Durazno · Riego tradicional',
            tag: 'En producción',
            state: SyncState.pending,
            icon: Icons.landscape_outlined),
        CatalogItem(
            title: 'Ladera Norte',
            subtitle: 'Ana Belén Flores · Padcaya',
            detail: '2,1 ha · Maíz · Temporal',
            tag: 'En preparación',
            state: SyncState.localOnly,
            icon: Icons.landscape_outlined),
        CatalogItem(
            title: 'El Mirador',
            subtitle: 'Cooperativa Los Viñedos · Calamuchita',
            detail: '8 ha · Uva Tannat · Goteo',
            tag: 'En producción',
            state: SyncState.synced,
            icon: Icons.landscape_outlined),
      ],
    ),
    3: const CatalogModule(
      title: 'Lotes',
      description: 'Cultivos, variedades, ciclos y seguimiento por lote.',
      icon: Icons.grid_view_rounded,
      addLabel: 'Nuevo lote',
      searchHint: 'Buscar cultivo o código de lote...',
      items: [
        CatalogItem(
            title: 'LO-2026-041 · Moscatel',
            subtitle: 'Viñedo La Esperanza',
            detail: 'Ciclo 2026 · 1,8 ha · Floración',
            tag: 'En seguimiento',
            state: SyncState.synced,
            icon: Icons.grass_outlined),
        CatalogItem(
            title: 'LO-2026-038 · Durazno',
            subtitle: 'Parcela El Nogal',
            detail: 'Ciclo 2026 · 1,2 ha · Fructificación',
            tag: 'En seguimiento',
            state: SyncState.pending,
            icon: Icons.spa_outlined),
        CatalogItem(
            title: 'LO-2026-029 · Maíz amarillo',
            subtitle: 'Ladera Norte',
            detail: 'Ciclo 2026 · 2,1 ha · Desarrollo vegetativo',
            tag: 'En crecimiento',
            state: SyncState.synced,
            icon: Icons.grass_outlined),
        CatalogItem(
            title: 'LO-2025-112 · Tannat',
            subtitle: 'El Mirador',
            detail: 'Ciclo 2025 · 2,4 ha · Cosechado',
            tag: 'Finalizado',
            state: SyncState.localOnly,
            icon: Icons.grass_outlined),
      ],
    ),
    4: const CatalogModule(
      title: 'Insumos',
      description: 'Catálogo de semillas, fertilizantes y productos agrícolas.',
      icon: Icons.inventory_2_outlined,
      addLabel: 'Nuevo insumo',
      searchHint: 'Buscar insumo o categoría...',
      items: [
        CatalogItem(
            title: 'Fertilizante NPK 15-15-15',
            subtitle: 'Fertilizante · Bolsa 50 kg',
            detail: 'Proveedor: AgroTarija · Stock referencial: 24 bolsas',
            tag: 'Disponible',
            state: SyncState.synced,
            icon: Icons.science_outlined),
        CatalogItem(
            title: 'Semilla de maíz INIAF',
            subtitle: 'Semilla · Bolsa 20 kg',
            detail: 'Proveedor: Semillas del Sur · Stock: 16 bolsas',
            tag: 'Disponible',
            state: SyncState.pending,
            icon: Icons.grass_outlined),
        CatalogItem(
            title: 'Compost orgánico',
            subtitle: 'Enmienda · Saco 25 kg',
            detail: 'Producción local · Stock: 8 sacos',
            tag: 'Stock bajo',
            state: SyncState.localOnly,
            icon: Icons.spa_outlined),
        CatalogItem(
            title: 'Cinta de riego 16 mm',
            subtitle: 'Riego · Rollo 500 m',
            detail: 'Proveedor: HidroCampo · Stock: 11 rollos',
            tag: 'Disponible',
            state: SyncState.synced,
            icon: Icons.water_drop_outlined),
      ],
    ),
    5: const CatalogModule(
      title: 'Actividades',
      description: 'Labores agrícolas planificadas y ejecutadas en campo.',
      icon: Icons.event_note_outlined,
      addLabel: 'Nueva actividad',
      searchHint: 'Buscar actividad o responsable...',
      items: [
        CatalogItem(
            title: 'Riego programado',
            subtitle: 'Viñedo La Esperanza · Hoy, 08:00',
            detail: 'Responsable: María Fernanda · Duración estimada: 2 h',
            tag: 'Planificada',
            state: SyncState.pending,
            icon: Icons.water_drop_outlined),
        CatalogItem(
            title: 'Control de malezas',
            subtitle: 'Parcela El Nogal · Ayer, 15:30',
            detail: 'Responsable: José Luis · Aplicación manual',
            tag: 'Completada',
            state: SyncState.synced,
            icon: Icons.grass_outlined),
        CatalogItem(
            title: 'Fertilización de cobertura',
            subtitle: 'Ladera Norte · 16 dic 2026',
            detail: 'Responsable: Ana Belén · Insumo: NPK 15-15-15',
            tag: 'Programada',
            state: SyncState.localOnly,
            icon: Icons.grass_outlined),
        CatalogItem(
            title: 'Monitoreo sanitario',
            subtitle: 'El Mirador · 12 dic 2026',
            detail: 'Responsable: Equipo técnico · 3 observaciones',
            tag: 'Completada',
            state: SyncState.synced,
            icon: Icons.health_and_safety_outlined),
      ],
    ),
    6: const CatalogModule(
      title: 'Inventario',
      description: 'Existencias, movimientos y alertas de stock.',
      icon: Icons.warehouse_outlined,
      addLabel: 'Registrar movimiento',
      searchHint: 'Buscar producto o movimiento...',
      items: [
        CatalogItem(
            title: 'NPK 15-15-15',
            subtitle: 'Bodega principal · Fertilizantes',
            detail: '24 bolsas · Unidad: 50 kg · Mínimo: 10',
            tag: 'Stock normal',
            state: SyncState.synced,
            icon: Icons.inventory_2_outlined),
        CatalogItem(
            title: 'Compost orgánico',
            subtitle: 'Depósito San Lorenzo · Enmiendas',
            detail: '8 sacos · Unidad: 25 kg · Mínimo: 12',
            tag: 'Reponer stock',
            state: SyncState.pending,
            icon: Icons.spa_outlined),
        CatalogItem(
            title: 'Semilla de maíz INIAF',
            subtitle: 'Bodega principal · Semillas',
            detail: '16 bolsas · Unidad: 20 kg · Mínimo: 5',
            tag: 'Stock normal',
            state: SyncState.synced,
            icon: Icons.grass_outlined),
        CatalogItem(
            title: 'Cinta de riego 16 mm',
            subtitle: 'Depósito Uriondo · Riego',
            detail: '11 rollos · Unidad: 500 m · Mínimo: 4',
            tag: 'Stock normal',
            state: SyncState.localOnly,
            icon: Icons.water_drop_outlined),
      ],
    ),
    7: const CatalogModule(
      title: 'Usuarios y roles',
      description: 'Accesos de demostración y permisos por perfil.',
      icon: Icons.admin_panel_settings_outlined,
      addLabel: 'Invitar usuario',
      searchHint: 'Buscar usuario o rol...',
      items: [
        CatalogItem(
            title: 'María Fernanda Ruiz',
            subtitle: 'maria.ruiz@agrosmart.demo',
            detail:
                'Puede administrar productores, parcelas, inventario y usuarios.',
            tag: 'Administradora',
            state: SyncState.synced,
            icon: Icons.shield_outlined),
        CatalogItem(
            title: 'José Luis Vargas',
            subtitle: 'jose.vargas@agrosmart.demo',
            detail: 'Puede registrar actividades y actualizar lotes asignados.',
            tag: 'Técnico de campo',
            state: SyncState.synced,
            icon: Icons.engineering_outlined),
        CatalogItem(
            title: 'Ana Belén Flores',
            subtitle: 'ana.flores@agrosmart.demo',
            detail: 'Puede consultar datos y registrar actividades propias.',
            tag: 'Productora',
            state: SyncState.pending,
            icon: Icons.person_outline),
        CatalogItem(
            title: 'Soporte AgroSmart',
            subtitle: 'soporte@agrosmart.demo',
            detail: 'Acceso de solo lectura para soporte de demostración.',
            tag: 'Visualizador',
            state: SyncState.localOnly,
            icon: Icons.visibility_outlined),
      ],
    ),
  };
}
