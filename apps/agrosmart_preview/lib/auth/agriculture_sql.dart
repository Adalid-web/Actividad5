// SQL vocabulary for isolated agricultural QA. No user-supplied SQL.
const farmGlobalActor =
    '''SELECT m.id FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id JOIN role_permissions p ON p.role_code=mr.role_code AND p.permission_code=? JOIN role_permissions rd ON rd.role_code=mr.role_code AND rd.permission_code=? WHERE m.organization_id=? AND u.id=? AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local' AND m.status='active' AND mr.role_code IN ('Owner','Administrator') LIMIT 1''';
const farmResourceActor =
    '''SELECT m.id FROM resource_catalog_v4 r JOIN organization_members m ON m.organization_id=r.organization_id JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id JOIN role_permissions p ON p.role_code=mr.role_code AND p.permission_code=? JOIN role_permissions rd ON rd.role_code=mr.role_code AND rd.permission_code=r.permission_code JOIN role_permissions target_read ON target_read.role_code=mr.role_code AND target_read.permission_code=? WHERE r.organization_id=? AND r.kind=? AND r.id=? AND u.id=? AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local' AND m.status='active' AND (mr.role_code IN ('Owner','Administrator') OR (mr.role_code IN ('AgriculturalTechnician','Worker','Viewer') AND EXISTS(SELECT 1 FROM role_permissions base WHERE base.role_code=mr.role_code AND base.permission_code=CASE r.scope_kind WHEN 'producer' THEN 'producer.read' WHEN 'plot' THEN 'plot.read' ELSE '' END) AND EXISTS(SELECT 1 FROM resource_assignments s WHERE s.organization_id=m.organization_id AND s.member_id=m.id AND s.role_code=mr.role_code AND s.scope_kind=r.scope_kind AND s.resource_id=r.scope_id))) LIMIT 1''';
const farmProducerImportDuplicate =
    '''SELECT 1 FROM producers WHERE organization_id=? AND lower(trim(full_name))=lower(trim(?)) AND lower(trim(community))=lower(trim(?)) LIMIT 1''';
const farmPlotImportDuplicate =
    '''SELECT 1 FROM plots WHERE organization_id=? AND producer_id=? AND lower(trim(name))=lower(trim(?)) LIMIT 1''';
const farmCropImportDuplicate =
    '''SELECT 1 FROM crop_batches WHERE organization_id=? AND plot_id=? AND lower(trim(crop_name))=lower(trim(?)) AND lower(trim(coalesce(variety,'')))=lower(trim(coalesce(?,''))) AND planting_date=? LIMIT 1''';
const farmActivityImportDuplicate =
    '''SELECT 1 FROM agricultural_activities WHERE organization_id=? AND crop_batch_id=? AND activity_type=? AND performed_at=? AND coalesce(description,'')=coalesce(?,'') AND coalesce(harvest_quantity_milli,0)=CAST(? AS INTEGER) AND coalesce(harvest_unit,'')=? LIMIT 1''';
const farmInputImportDuplicate =
    '''SELECT 1 FROM agricultural_inputs WHERE organization_id=? AND lower(trim(name))=lower(trim(?)) LIMIT 1''';
const farmProducerCreate =
    '''INSERT INTO producers(id,organization_id,full_name,community,created_at,updated_at) VALUES(?,?,?,?,?,?)''';
const farmProducerUpdate =
    '''UPDATE producers SET full_name=?,community=?,updated_at=?,local_revision=local_revision+1,sync_status='pending' WHERE organization_id=? AND id=? AND local_revision=? AND is_deleted=0''';
const farmProducerArchive =
    '''UPDATE producers SET is_deleted=1,updated_at=?,local_revision=local_revision+1,sync_status='pending' WHERE organization_id=? AND id=? AND local_revision=? AND is_deleted=0 AND NOT EXISTS(SELECT 1 FROM plots c WHERE c.organization_id=producers.organization_id AND c.producer_id=producers.id AND c.is_deleted=0)''';
const farmProducerSnapshot =
    '''SELECT id,local_revision,server_version,json_object('id',id,'full_name',full_name,'community',community,'created_at',created_at,'updated_at',updated_at,'is_deleted',is_deleted) AS payload FROM producers WHERE organization_id=? AND id=?''';
const farmPlotCreate =
    '''INSERT INTO plots(id,organization_id,producer_id,name,location,area_hectares,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?)''';
const farmPlotUpdate =
    '''UPDATE plots SET name=?,location=?,area_hectares=?,updated_at=?,local_revision=local_revision+1,sync_status='pending' WHERE organization_id=? AND id=? AND local_revision=? AND is_deleted=0''';
const farmPlotArchive =
    '''UPDATE plots SET is_deleted=1,updated_at=?,local_revision=local_revision+1,sync_status='pending' WHERE organization_id=? AND id=? AND local_revision=? AND is_deleted=0 AND NOT EXISTS(SELECT 1 FROM crop_batches c WHERE c.organization_id=plots.organization_id AND c.plot_id=plots.id AND c.is_deleted=0 AND c.status<>'archived')''';
const farmPlotSnapshot =
    '''SELECT id,local_revision,server_version,json_object('id',id,'producer_id',producer_id,'name',name,'location',location,'area_hectares',area_hectares,'created_at',created_at,'updated_at',updated_at,'is_deleted',is_deleted) AS payload FROM plots WHERE organization_id=? AND id=?''';
const farmCropCreate =
    '''INSERT INTO crop_batches(id,organization_id,plot_id,crop_name,variety,planting_date,estimated_harvest_date,created_at,updated_at,status) VALUES(?,?,?,?,?,?,?,?,?,'planned')''';
const farmCropUpdate =
    '''UPDATE crop_batches SET crop_name=?,variety=?,planting_date=?,estimated_harvest_date=?,updated_at=?,local_revision=local_revision+1,sync_status='pending' WHERE organization_id=? AND id=? AND local_revision=? AND is_deleted=0 AND status IN ('planned','active')''';
const farmCropArchive =
    '''UPDATE crop_batches SET is_deleted=1,updated_at=?,local_revision=local_revision+1,sync_status='pending' WHERE organization_id=? AND id=? AND local_revision=? AND is_deleted=0 AND NOT EXISTS(SELECT 1 FROM agricultural_activities c WHERE c.organization_id=crop_batches.organization_id AND c.crop_batch_id=crop_batches.id AND c.is_deleted=0)''';
const farmCropSnapshot =
    '''SELECT id,local_revision,server_version,json_object('id',id,'plot_id',plot_id,'crop_name',crop_name,'variety',variety,'planting_date',planting_date,'estimated_harvest_date',estimated_harvest_date,'status',status,'created_at',created_at,'updated_at',updated_at,'is_deleted',is_deleted) AS payload FROM crop_batches WHERE organization_id=? AND id=?''';
const farmActivityCreate =
    '''INSERT INTO agricultural_activities(id,organization_id,crop_batch_id,activity_type,description,performed_at,harvest_quantity_milli,harvest_unit,created_at,updated_at) SELECT ?,?,?,?,?,?,?,?,?,? WHERE EXISTS(SELECT 1 FROM crop_batches c WHERE c.organization_id=?2 AND c.id=?3 AND c.is_deleted=0 AND c.status IN ('planned','active'))''';
const farmActivityUpdate =
    '''UPDATE agricultural_activities SET activity_type=?,description=?,performed_at=?,harvest_quantity_milli=?,harvest_unit=?,updated_at=?,local_revision=local_revision+1,sync_status='pending' WHERE organization_id=? AND id=? AND local_revision=? AND is_deleted=0 AND NOT EXISTS(SELECT 1 FROM activity_inputs c WHERE c.organization_id=agricultural_activities.organization_id AND c.activity_id=agricultural_activities.id AND c.is_deleted=0) AND NOT EXISTS(SELECT 1 FROM crop_batches c WHERE c.organization_id=agricultural_activities.organization_id AND c.id=agricultural_activities.crop_batch_id AND c.status='harvested')''';
const farmActivityArchive =
    '''UPDATE agricultural_activities SET is_deleted=1,updated_at=?,local_revision=local_revision+1,sync_status='pending' WHERE organization_id=? AND id=? AND local_revision=? AND is_deleted=0 AND NOT EXISTS(SELECT 1 FROM activity_inputs c WHERE c.organization_id=agricultural_activities.organization_id AND c.activity_id=agricultural_activities.id AND c.is_deleted=0) AND NOT EXISTS(SELECT 1 FROM crop_batches c WHERE c.organization_id=agricultural_activities.organization_id AND c.id=agricultural_activities.crop_batch_id AND c.status='harvested')''';
const farmActivitySnapshot =
    '''SELECT id,local_revision,server_version,json_object('id',id,'crop_batch_id',crop_batch_id,'activity_type',activity_type,'description',description,'performed_at',performed_at,'harvest_quantity_milli',harvest_quantity_milli,'harvest_unit',harvest_unit,'created_at',created_at,'updated_at',updated_at,'is_deleted',is_deleted) AS payload FROM agricultural_activities WHERE organization_id=? AND id=?''';
const farmInputCreate =
    '''INSERT INTO agricultural_inputs(id,organization_id,name,category,unit_of_measure,created_at,updated_at) VALUES(?,?,?,?,?,?,?)''';
const farmInputUpdate =
    '''UPDATE agricultural_inputs SET name=?,category=?,updated_at=?,local_revision=local_revision+1,sync_status='pending' WHERE organization_id=? AND id=? AND local_revision=? AND is_deleted=0''';
const farmInputSnapshot =
    '''SELECT id,local_revision,server_version,json_object('id',id,'name',name,'category',category,'unit_of_measure',unit_of_measure,'created_at',created_at,'updated_at',updated_at,'is_deleted',is_deleted) AS payload FROM agricultural_inputs WHERE organization_id=? AND id=?''';
const farmCropActivate =
    """UPDATE crop_batches SET status='active',updated_at=?,local_revision=local_revision+1,sync_status='pending' WHERE organization_id=? AND id=? AND local_revision=? AND is_deleted=0 AND status='planned'""";
const farmCropHarvest =
    '''UPDATE crop_batches SET status='harvested',updated_at=?,local_revision=local_revision+1,sync_status='pending' WHERE organization_id=? AND id=? AND local_revision=? AND is_deleted=0 AND status='active' AND EXISTS(SELECT 1 FROM agricultural_activities a WHERE a.organization_id=crop_batches.organization_id AND a.crop_batch_id=crop_batches.id AND a.activity_type='harvest' AND a.is_deleted=0 AND a.harvest_quantity_milli IS NOT NULL)''';
const farmInputUnit =
    '''SELECT unit_of_measure FROM agricultural_inputs WHERE organization_id=? AND id=? AND is_deleted=0''';
const farmActivityInputCreate =
    '''INSERT INTO activity_inputs(id,organization_id,activity_id,input_id,quantity_milli,unit_of_measure,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?)''';
const farmActivityInputSnapshot =
    '''SELECT id,local_revision,server_version,json_object('id',id,'activity_id',activity_id,'input_id',input_id,'quantity_milli',quantity_milli,'unit_of_measure',unit_of_measure,'created_at',created_at,'updated_at',updated_at,'is_deleted',is_deleted) AS payload FROM activity_inputs WHERE organization_id=? AND id=?''';
const farmMovementCreate =
    '''INSERT INTO inventory_movements(id,organization_id,input_id,member_id,activity_input_id,kind,quantity_milli,unit_of_measure,performed_at,operation_id,reverses_id,reason) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)''';
const farmMovementSnapshot =
    '''SELECT id,1 AS local_revision,0 AS server_version,json_object('id',id,'input_id',input_id,'activity_input_id',activity_input_id,'kind',kind,'quantity_milli',quantity_milli,'unit_of_measure',unit_of_measure,'performed_at',performed_at,'reverses_id',reverses_id,'reason',reason) AS payload FROM inventory_movements WHERE organization_id=? AND id=?''';
const farmMovementOriginal =
    '''SELECT input_id,kind,quantity_milli,unit_of_measure FROM inventory_movements WHERE organization_id=? AND id=?''';
const farmOutbox =
    '''INSERT INTO sync_outbox(operation_id,organization_id,entity_type,entity_id,operation_type,base_version,local_revision,payload,created_at) VALUES(?,?,?,?,?,?,?,?,?)''';
const farmAudit =
    '''INSERT INTO audit_events(id,organization_id,member_id,event_code,resource_id,occurred_at) VALUES(?,?,?,?,?,?)''';
const farmReport =
    '''SELECT (SELECT count(*) FROM producers WHERE organization_id=?1 AND is_deleted=0) AS producers,(SELECT count(*) FROM resource_catalog_v4 WHERE organization_id=?1 AND kind='plot') AS plots,(SELECT count(*) FROM resource_catalog_v4 WHERE organization_id=?1 AND kind='cropBatch') AS crops,(SELECT count(*) FROM resource_catalog_v4 WHERE organization_id=?1 AND kind='activity') AS activities,(SELECT count(*) FROM agricultural_activities a JOIN resource_catalog_v4 r ON r.organization_id=a.organization_id AND r.kind='activity' AND r.id=a.id WHERE a.organization_id=?1 AND a.activity_type='harvest') AS harvests''';
const farmStockPage =
    '''SELECT i.id,i.name,i.unit_of_measure,coalesce(b.balance_milli,0) AS balance_milli FROM agricultural_inputs i LEFT JOIN inventory_balances b ON b.organization_id=i.organization_id AND b.input_id=i.id WHERE i.organization_id=? AND i.is_deleted=0 AND i.id>? ORDER BY i.id LIMIT 50''';
const farmReportActor =
    '''SELECT m.id FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id WHERE m.organization_id=? AND u.id=? AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local' AND m.status='active' AND mr.role_code IN ('Owner','Administrator') AND (SELECT count(*) FROM role_permissions p WHERE p.role_code=mr.role_code AND p.permission_code IN ('report.read','producer.read','plot.read','crop.read','activity.read'))=5 LIMIT 1''';
const farmConsumeActor =
    '''SELECT m.id FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id WHERE m.organization_id=? AND u.id=? AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local' AND m.status='active' AND mr.role_code IN ('Owner','Administrator') AND (SELECT count(*) FROM role_permissions p WHERE p.role_code=mr.role_code AND p.permission_code IN ('inventory.consume','inventory.read','activity.read'))=3 AND EXISTS(SELECT 1 FROM resource_catalog_v4 r WHERE r.organization_id=m.organization_id AND r.kind='input' AND r.id=?) AND EXISTS(SELECT 1 FROM resource_catalog_v4 r JOIN agricultural_activities a ON a.organization_id=r.organization_id AND a.id=r.id JOIN crop_batches c ON c.organization_id=a.organization_id AND c.id=a.crop_batch_id WHERE r.organization_id=m.organization_id AND r.kind='activity' AND r.id=? AND c.status IN ('planned','active')) LIMIT 1''';
const farmHarvestTotalsSql =
    '''SELECT a.harvest_unit AS unit,sum(a.harvest_quantity_milli) AS milli FROM agricultural_activities a JOIN resource_catalog_v4 r ON r.organization_id=a.organization_id AND r.kind='activity' AND r.id=a.id WHERE a.organization_id=? AND a.activity_type='harvest' AND a.harvest_quantity_milli IS NOT NULL GROUP BY a.harvest_unit ORDER BY a.harvest_unit''';

enum FarmAction {
  producerCreate(
    'producer',
    'producer.create',
    'producer.read',
    '',
    'create',
    ['text', 'text'],
    farmProducerCreate,
    farmProducerSnapshot,
  ),
  producerUpdate(
    'producer',
    'producer.update',
    'producer.read',
    'producer',
    'update',
    ['text', 'text'],
    farmProducerUpdate,
    farmProducerSnapshot,
  ),
  producerArchive(
    'producer',
    'producer.archive',
    'producer.read',
    'producer',
    'archive',
    [],
    farmProducerArchive,
    farmProducerSnapshot,
  ),
  plotCreate(
    'plot',
    'plot.create',
    'plot.read',
    'producer',
    'create',
    ['text', 'text', 'area'],
    farmPlotCreate,
    farmPlotSnapshot,
  ),
  plotUpdate(
    'plot',
    'plot.update',
    'plot.read',
    'plot',
    'update',
    ['text', 'text', 'area'],
    farmPlotUpdate,
    farmPlotSnapshot,
  ),
  plotArchive(
    'plot',
    'plot.archive',
    'plot.read',
    'plot',
    'archive',
    [],
    farmPlotArchive,
    farmPlotSnapshot,
  ),
  cropCreate(
    'cropBatch',
    'crop.create',
    'crop.read',
    'plot',
    'create',
    ['text', 'optional', 'date', 'optionalDate'],
    farmCropCreate,
    farmCropSnapshot,
  ),
  cropUpdate(
    'cropBatch',
    'crop.update',
    'crop.read',
    'cropBatch',
    'update',
    ['text', 'optional', 'date', 'optionalDate'],
    farmCropUpdate,
    farmCropSnapshot,
  ),
  cropArchive(
    'cropBatch',
    'crop.archive',
    'crop.read',
    'cropBatch',
    'archive',
    [],
    farmCropArchive,
    farmCropSnapshot,
  ),
  activityCreate(
    'activity',
    'activity.create',
    'activity.read',
    'cropBatch',
    'create',
    ['activity', 'optional', 'timestamp', 'optionalQuantity', 'optionalUnit'],
    farmActivityCreate,
    farmActivitySnapshot,
  ),
  activityUpdate(
    'activity',
    'activity.update',
    'activity.read',
    'activity',
    'update',
    ['activity', 'optional', 'timestamp', 'optionalQuantity', 'optionalUnit'],
    farmActivityUpdate,
    farmActivitySnapshot,
  ),
  activityArchive(
    'activity',
    'activity.cancel',
    'activity.read',
    'activity',
    'archive',
    [],
    farmActivityArchive,
    farmActivitySnapshot,
  ),
  inputCreate(
    'input',
    'inventory.receive',
    'inventory.read',
    '',
    'create',
    ['text', 'text', 'unit'],
    farmInputCreate,
    farmInputSnapshot,
  ),
  inputUpdate(
    'input',
    'inventory.adjust',
    'inventory.read',
    'input',
    'update',
    ['text', 'text'],
    farmInputUpdate,
    farmInputSnapshot,
  ),
  cropActivate(
    'cropBatch',
    'crop.update',
    'crop.read',
    'cropBatch',
    'update',
    [],
    farmCropActivate,
    farmCropSnapshot,
  ),
  cropHarvest(
    'cropBatch',
    'crop.update',
    'crop.read',
    'cropBatch',
    'update',
    [],
    farmCropHarvest,
    farmCropSnapshot,
  );

  final String entity,
      permission,
      readPermission,
      guardKind,
      operation,
      sql,
      snapshot;
  final List<String> types;
  const FarmAction(
    this.entity,
    this.permission,
    this.readPermission,
    this.guardKind,
    this.operation,
    this.types,
    this.sql,
    this.snapshot,
  );
}

// Scoped read models. Same-role permission + explicit assignment for every row.
const farmScopedCounts =
    '''SELECT r.kind,count(*) AS n FROM resource_catalog_v4 r WHERE r.organization_id=?1 AND EXISTS(SELECT 1 FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id WHERE m.organization_id=r.organization_id AND u.id=?2 AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local' AND m.status='active' AND EXISTS(SELECT 1 FROM role_permissions p WHERE p.role_code=mr.role_code AND p.permission_code=?3) AND EXISTS(SELECT 1 FROM role_permissions p WHERE p.role_code=mr.role_code AND p.permission_code=r.permission_code) AND (mr.role_code IN ('Owner','Administrator') OR (mr.role_code IN ('AgriculturalTechnician','Worker','Viewer') AND EXISTS(SELECT 1 FROM role_permissions p WHERE p.role_code=mr.role_code AND p.permission_code=CASE r.scope_kind WHEN 'producer' THEN 'producer.read' WHEN 'plot' THEN 'plot.read' ELSE '' END) AND EXISTS(SELECT 1 FROM resource_assignments a WHERE a.organization_id=r.organization_id AND a.member_id=m.id AND a.role_code=mr.role_code AND a.scope_kind=r.scope_kind AND a.resource_id=r.scope_id)))) AND r.kind IN ('producer','plot','cropBatch','activity') GROUP BY r.kind''';
const farmScopedHarvests =
    '''SELECT a.harvest_unit AS unit,sum(a.harvest_quantity_milli) AS milli FROM agricultural_activities a JOIN resource_catalog_v4 r ON r.organization_id=a.organization_id AND r.kind='activity' AND r.id=a.id WHERE r.organization_id=?1 AND EXISTS(SELECT 1 FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id WHERE m.organization_id=r.organization_id AND u.id=?2 AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local' AND m.status='active' AND EXISTS(SELECT 1 FROM role_permissions p WHERE p.role_code=mr.role_code AND p.permission_code=?3) AND EXISTS(SELECT 1 FROM role_permissions p WHERE p.role_code=mr.role_code AND p.permission_code=r.permission_code) AND (mr.role_code IN ('Owner','Administrator') OR (mr.role_code IN ('AgriculturalTechnician','Worker','Viewer') AND EXISTS(SELECT 1 FROM role_permissions p WHERE p.role_code=mr.role_code AND p.permission_code=CASE r.scope_kind WHEN 'producer' THEN 'producer.read' WHEN 'plot' THEN 'plot.read' ELSE '' END) AND EXISTS(SELECT 1 FROM resource_assignments a WHERE a.organization_id=r.organization_id AND a.member_id=m.id AND a.role_code=mr.role_code AND a.scope_kind=r.scope_kind AND a.resource_id=r.scope_id)))) AND a.activity_type='harvest' AND a.harvest_quantity_milli IS NOT NULL GROUP BY a.harvest_unit ORDER BY a.harvest_unit''';
const farmCalendar =
    '''SELECT c.id,c.crop_name,c.estimated_harvest_date,c.status FROM crop_batches c JOIN resource_catalog_v4 r ON r.organization_id=c.organization_id AND r.kind='cropBatch' AND r.id=c.id WHERE r.organization_id=?1 AND EXISTS(SELECT 1 FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id WHERE m.organization_id=r.organization_id AND u.id=?2 AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local' AND m.status='active' AND EXISTS(SELECT 1 FROM role_permissions p WHERE p.role_code=mr.role_code AND p.permission_code=?3) AND EXISTS(SELECT 1 FROM role_permissions p WHERE p.role_code=mr.role_code AND p.permission_code=r.permission_code) AND (mr.role_code IN ('Owner','Administrator') OR (mr.role_code IN ('AgriculturalTechnician','Worker','Viewer') AND EXISTS(SELECT 1 FROM role_permissions p WHERE p.role_code=mr.role_code AND p.permission_code=CASE r.scope_kind WHEN 'producer' THEN 'producer.read' WHEN 'plot' THEN 'plot.read' ELSE '' END) AND EXISTS(SELECT 1 FROM resource_assignments a WHERE a.organization_id=r.organization_id AND a.member_id=m.id AND a.role_code=mr.role_code AND a.scope_kind=r.scope_kind AND a.resource_id=r.scope_id)))) AND c.status IN ('planned','active') AND c.estimated_harvest_date IS NOT NULL AND (c.estimated_harvest_date>?4 OR (c.estimated_harvest_date=?4 AND c.id>?5)) ORDER BY c.estimated_harvest_date,c.id LIMIT 50''';
const farmMovementPageSql =
    '''SELECT m.id,m.kind,m.quantity_milli,m.unit_of_measure,m.performed_at,i.name FROM inventory_movements m JOIN agricultural_inputs i ON i.organization_id=m.organization_id AND i.id=m.input_id JOIN resource_catalog_v4 r ON r.organization_id=m.organization_id AND r.kind='inventoryMovement' AND r.id=m.id WHERE r.organization_id=?1 AND EXISTS(SELECT 1 FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id WHERE m.organization_id=r.organization_id AND u.id=?2 AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local' AND m.status='active' AND EXISTS(SELECT 1 FROM role_permissions p WHERE p.role_code=mr.role_code AND p.permission_code=?3) AND EXISTS(SELECT 1 FROM role_permissions p WHERE p.role_code=mr.role_code AND p.permission_code=r.permission_code) AND (mr.role_code IN ('Owner','Administrator') OR (mr.role_code IN ('AgriculturalTechnician','Worker','Viewer') AND EXISTS(SELECT 1 FROM role_permissions p WHERE p.role_code=mr.role_code AND p.permission_code=CASE r.scope_kind WHEN 'producer' THEN 'producer.read' WHEN 'plot' THEN 'plot.read' ELSE '' END) AND EXISTS(SELECT 1 FROM resource_assignments a WHERE a.organization_id=r.organization_id AND a.member_id=m.id AND a.role_code=mr.role_code AND a.scope_kind=r.scope_kind AND a.resource_id=r.scope_id)))) AND m.id>?4 ORDER BY m.id LIMIT 50''';

const farmBrowseSql =
    '''SELECT r.id,r.label FROM resource_catalog_v4 r WHERE r.organization_id=? AND r.kind=? AND r.id>? AND EXISTS(SELECT 1 FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id JOIN role_permissions rp ON rp.role_code=mr.role_code AND rp.permission_code=r.permission_code WHERE m.organization_id=r.organization_id AND u.id=? AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local' AND m.status='active' AND (mr.role_code IN ('Owner','Administrator') OR (mr.role_code IN ('AgriculturalTechnician','Worker','Viewer') AND EXISTS(SELECT 1 FROM role_permissions base WHERE base.role_code=mr.role_code AND base.permission_code=CASE r.scope_kind WHEN 'producer' THEN 'producer.read' WHEN 'plot' THEN 'plot.read' ELSE '' END) AND EXISTS(SELECT 1 FROM resource_assignments s WHERE s.organization_id=m.organization_id AND s.member_id=m.id AND s.role_code=mr.role_code AND s.scope_kind=r.scope_kind AND s.resource_id=r.scope_id)))) AND instr(lower(r.label),lower(?))>0 AND (CAST(? AS INTEGER)=0 OR (r.kind='activity' AND EXISTS(SELECT 1 FROM agricultural_activities a WHERE a.organization_id=r.organization_id AND a.id=r.id AND a.activity_type='harvest'))) ORDER BY r.id LIMIT 50''';

// Specialized keyset page for the high-volume activity branch; same scope and filter as resource_catalog_v4.
const farmActivityBrowseSql =
    '''SELECT a.id,a.activity_type AS label FROM agricultural_activities a JOIN crop_batches c ON c.organization_id=a.organization_id AND c.id=a.crop_batch_id JOIN plots q ON q.organization_id=c.organization_id AND q.id=c.plot_id JOIN producers p ON p.organization_id=q.organization_id AND p.id=q.producer_id WHERE a.organization_id=?1 AND ?2='activity' AND a.id>?3 AND a.is_deleted=0 AND c.is_deleted=0 AND c.status<>'archived' AND q.is_deleted=0 AND p.is_deleted=0 AND EXISTS(SELECT 1 FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id JOIN role_permissions rp ON rp.role_code=mr.role_code AND rp.permission_code='activity.read' WHERE m.organization_id=a.organization_id AND u.id=?4 AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local' AND m.status='active' AND (mr.role_code IN ('Owner','Administrator') OR (mr.role_code IN ('AgriculturalTechnician','Worker','Viewer') AND EXISTS(SELECT 1 FROM role_permissions base WHERE base.role_code=mr.role_code AND base.permission_code='plot.read') AND EXISTS(SELECT 1 FROM resource_assignments s WHERE s.organization_id=m.organization_id AND s.member_id=m.id AND s.role_code=mr.role_code AND s.scope_kind='plot' AND s.resource_id=q.id)))) AND instr(lower(a.activity_type),lower(?5))>0 AND (CAST(?6 AS INTEGER)=0 OR a.activity_type='harvest') ORDER BY a.id LIMIT 50''';
