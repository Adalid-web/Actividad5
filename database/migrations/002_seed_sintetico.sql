-- Fixtures sintéticos para desarrollo/QA. No crea usuarios ni credenciales.
INSERT INTO organizaciones(id, nombre)
VALUES ('00000000-0000-4000-8000-000000000001', 'Organización sintética QA')
ON CONFLICT (id) DO NOTHING;

INSERT INTO unidades_medida(id, nombre, abreviatura) VALUES
    ('00000000-0000-4000-8000-000000000101', 'Kilogramo', 'kg'),
    ('00000000-0000-4000-8000-000000000102', 'Litro', 'l'),
    ('00000000-0000-4000-8000-000000000103', 'Unidad', 'un')
ON CONFLICT (id) DO NOTHING;

INSERT INTO roles(organizacion_id, id, codigo, nombre, descripcion) VALUES
    ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000201', 'administrador', 'Administrador sintético', 'Rol QA sin miembros asignados')
ON CONFLICT (organizacion_id, id) DO NOTHING;

INSERT INTO permisos(organizacion_id, id, codigo, nombre) VALUES
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001', 'productores.leer', 'Leer productores'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000002', 'productores.crear', 'Crear productores'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000003', 'productores.editar', 'Editar productores'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000004', 'productores.eliminar', 'Eliminar productores'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000005', 'parcelas.leer', 'Leer parcelas'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000006', 'parcelas.crear', 'Crear parcelas'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000007', 'parcelas.editar', 'Editar parcelas'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000008', 'parcelas.eliminar', 'Eliminar parcelas'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000009', 'lotes_cultivo.leer', 'Leer lotes de cultivo'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000010', 'lotes_cultivo.crear', 'Crear lotes de cultivo'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000011', 'lotes_cultivo.editar', 'Editar lotes de cultivo'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000012', 'lotes_cultivo.eliminar', 'Eliminar lotes de cultivo'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000013', 'insumos_agricolas.leer', 'Leer insumos agrícolas'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000014', 'insumos_agricolas.crear', 'Crear insumos agrícolas'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000015', 'insumos_agricolas.editar', 'Editar insumos agrícolas'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000016', 'insumos_agricolas.eliminar', 'Eliminar insumos agrícolas'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000017', 'actividades_agricolas.leer', 'Leer actividades agrícolas'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000018', 'actividades_agricolas.crear', 'Crear actividades agrícolas'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000019', 'actividades_agricolas.editar', 'Editar actividades agrícolas'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000020', 'actividades_agricolas.eliminar', 'Eliminar actividades agrícolas'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000021', 'insumos_actividad.leer', 'Leer insumos de actividad'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000022', 'insumos_actividad.crear', 'Crear insumos de actividad'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000023', 'insumos_actividad.editar', 'Editar insumos de actividad'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000024', 'insumos_actividad.eliminar', 'Eliminar insumos de actividad'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000025', 'inventario.leer', 'Leer inventario'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000026', 'inventario.escribir', 'Registrar movimientos de inventario'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000027', 'roles.gestionar', 'Gestionar roles y permisos'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000028', 'auditoria.leer', 'Leer auditoría'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000029', 'sincronizacion.usar', 'Usar sincronización'),
    ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000030', 'diagnosticos.simular', 'Ejecutar diagnóstico simulado')
ON CONFLICT (organizacion_id, id) DO NOTHING;

INSERT INTO roles_permisos(organizacion_id, rol_id, permiso_id)
SELECT '00000000-0000-4000-8000-000000000001',
       '00000000-0000-4000-8000-000000000201', id
FROM permisos
WHERE organizacion_id='00000000-0000-4000-8000-000000000001'
ON CONFLICT DO NOTHING;

INSERT INTO productores(organizacion_id, id, nombre_completo, telefono, comunidad, estado_sincronizacion)
VALUES ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000301',
        'Productor Sintético QA', NULL, 'Comunidad de prueba', 'sincronizado')
ON CONFLICT (organizacion_id, id) DO NOTHING;
