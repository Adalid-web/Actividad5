// Candidate owner-only atomic inventory feed. Never adjust balances directly.
const inventoryNext =
    '''SELECT * FROM sync_outbox WHERE organization_id=? AND entity_type IN ('input','activityInput','inventoryMovement') AND status<>'synced' AND NOT (status='failed' AND entity_type='input' AND operation_type='update' AND COALESCE(last_error_code,'')='accepted_remote_stale_input' AND EXISTS(SELECT 1 FROM sync_conflicts c WHERE c.organization_id=sync_outbox.organization_id AND c.operation_id=sync_outbox.operation_id AND c.resolved_at IS NOT NULL AND c.local_payload=sync_outbox.payload)) ORDER BY rowid LIMIT 1''';
const inventoryPair =
    r'''SELECT * FROM sync_outbox WHERE organization_id=? AND entity_type='inventoryMovement' AND operation_type='create' AND json_extract(payload,'$.activity_input_id')=? AND json_extract(payload,'$.kind')='consume' AND status<>'synced' ''';
const inventoryOutboxById =
    '''SELECT * FROM sync_outbox WHERE organization_id=? AND operation_id=?''';
const inventoryInputAck =
    '''UPDATE agricultural_inputs SET server_version=?,sync_status=CASE WHEN local_revision=? THEN 'synced' ELSE 'pending' END WHERE organization_id=? AND id=? AND server_version=? AND local_revision>=?''';
const inventoryUsageAck =
    '''UPDATE activity_inputs SET server_version=1,sync_status='synced' WHERE organization_id=? AND id=? AND server_version=0 AND local_revision=1''';
const inventoryMovementAck =
    '''UPDATE inventory_movements SET sync_status='synced' WHERE organization_id=? AND id=? AND operation_id=? AND sync_status<>'synced' ''';
const inventoryInputInsert =
    '''INSERT INTO agricultural_inputs(id,organization_id,name,category,unit_of_measure,created_at,updated_at,server_version,sync_status) VALUES(?,?,?,?,?,?,?,1,'synced')''';
const inventoryInputUpdate =
    '''UPDATE agricultural_inputs SET name=?,category=?,updated_at=?,server_version=server_version+1,local_revision=local_revision+1,sync_status='synced' WHERE organization_id=? AND id=? AND server_version=? AND sync_status='synced' AND is_deleted=0''';
const inventoryUsageInsert =
    '''INSERT INTO activity_inputs(id,organization_id,activity_id,input_id,quantity_milli,unit_of_measure,created_at,updated_at,server_version,sync_status) VALUES(?,?,?,?,?,?,?,?,1,'synced')''';
const inventoryMovementInsert =
    '''INSERT INTO inventory_movements(id,organization_id,input_id,member_id,activity_input_id,kind,quantity_milli,unit_of_measure,performed_at,operation_id,reverses_id,reason,sync_status) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,'synced')''';
const inventoryCursor =
    '''SELECT cursor FROM sync_checkpoints WHERE organization_id=? AND stream='inventory.sync.cursor.v1' ''';
const inventoryAdvance =
    '''INSERT INTO sync_checkpoints(organization_id,stream,cursor) VALUES(?,'inventory.sync.cursor.v1',?) ON CONFLICT(organization_id,stream) DO UPDATE SET cursor=excluded.cursor''';
const inventoryUntracked =
    '''SELECT 1 FROM (SELECT 'input' AS kind,id,organization_id,sync_status,local_revision FROM agricultural_inputs UNION ALL SELECT 'activityInput',id,organization_id,sync_status,local_revision FROM activity_inputs UNION ALL SELECT 'inventoryMovement',id,organization_id,sync_status,1 FROM inventory_movements) r WHERE r.organization_id=? AND r.sync_status<>'synced' AND NOT EXISTS(SELECT 1 FROM sync_outbox o WHERE o.organization_id=r.organization_id AND o.entity_type=r.kind AND o.entity_id=r.id AND o.local_revision=r.local_revision AND o.status<>'synced') LIMIT 1''';
const inventoryPreviouslySent =
    '''SELECT 1 FROM sync_outbox WHERE organization_id=?1 AND entity_type IN ('input','activityInput','inventoryMovement') AND status<>'pending' UNION ALL SELECT 1 FROM agricultural_inputs WHERE organization_id=?1 AND server_version>0 UNION ALL SELECT 1 FROM activity_inputs WHERE organization_id=?1 AND server_version>0 UNION ALL SELECT 1 FROM inventory_movements WHERE organization_id=?1 AND sync_status='synced' LIMIT 1''';
const inventorySyncSummary =
    '''SELECT status,count(*) AS n FROM sync_outbox WHERE organization_id=? AND entity_type IN ('input','activityInput','inventoryMovement') GROUP BY status''';

// Compensation may only follow an actual synchronized original, on a clean
// inventory feed. No mutation of the original movement or current balance.
const inventoryCompensationCandidate =
    '''SELECT m.id,m.input_id,m.kind,m.quantity_milli,m.unit_of_measure,m.operation_id,coalesce(b.balance_milli,0) AS balance_milli FROM inventory_movements m JOIN agricultural_inputs i ON i.organization_id=m.organization_id AND i.id=m.input_id LEFT JOIN inventory_balances b ON b.organization_id=m.organization_id AND b.input_id=m.input_id WHERE m.organization_id=? AND m.id=? AND m.sync_status='synced' AND i.is_deleted=0 AND i.sync_status='synced' AND m.kind IN ('receive','consume','adjustIn','adjustOut') AND NOT EXISTS(SELECT 1 FROM inventory_movements x WHERE x.organization_id=m.organization_id AND x.reverses_id=m.id) AND NOT EXISTS(SELECT 1 FROM sync_outbox o WHERE o.organization_id=m.organization_id AND o.entity_type IN ('input','activityInput','inventoryMovement') AND o.status<>'synced' AND NOT (o.status='failed' AND o.entity_type='input' AND o.operation_type='update' AND COALESCE(o.last_error_code,'')='accepted_remote_stale_input' AND EXISTS(SELECT 1 FROM sync_conflicts c WHERE c.organization_id=o.organization_id AND c.operation_id=o.operation_id AND c.resolved_at IS NOT NULL AND c.local_payload=o.payload))) AND (m.kind IN ('consume','adjustOut') OR coalesce(b.balance_milli,0)>=m.quantity_milli)''';

// Only metadata can be abandoned. Never alter inventory movements or usage.
const inventoryMetadataPending =
    '''SELECT * FROM sync_outbox WHERE organization_id=? AND entity_type IN ('input','activityInput','inventoryMovement') AND status<>'synced' AND NOT (status='failed' AND entity_type='input' AND operation_type='update' AND COALESCE(last_error_code,'')='accepted_remote_stale_input' AND EXISTS(SELECT 1 FROM sync_conflicts c WHERE c.organization_id=sync_outbox.organization_id AND c.operation_id=sync_outbox.operation_id AND c.resolved_at IS NOT NULL AND c.local_payload=sync_outbox.payload)) ORDER BY rowid LIMIT 9''';
const inventoryMetadataRestore =
    '''UPDATE agricultural_inputs SET name=?,category=?,updated_at=?,sync_status='synced' WHERE organization_id=? AND id=? AND server_version=? AND local_revision=? AND sync_status='pending' AND is_deleted=0''';
const inventoryMetadataReject =
    '''UPDATE sync_outbox SET status='failed',last_error_code='accepted_remote_stale_input',next_attempt_at=NULL WHERE organization_id=? AND operation_id=? AND entity_type='input' AND operation_type='update' AND status IN ('pending','conflict') AND base_version>0 AND EXISTS(SELECT 1 FROM sync_conflicts c WHERE c.organization_id=sync_outbox.organization_id AND c.operation_id=sync_outbox.operation_id AND c.resolved_at IS NULL AND c.local_payload=sync_outbox.payload)''';
const inventoryMetadataClose =
    '''UPDATE sync_conflicts SET resolved_at=? WHERE organization_id=? AND operation_id=? AND resolved_at IS NULL AND EXISTS(SELECT 1 FROM sync_outbox o WHERE o.organization_id=sync_conflicts.organization_id AND o.operation_id=sync_conflicts.operation_id AND o.entity_type='input' AND o.operation_type='update' AND o.status='failed' AND COALESCE(o.last_error_code,'')='accepted_remote_stale_input' AND o.payload=sync_conflicts.local_payload)''';
const inventoryMetadataEvidence =
    '''SELECT local_payload,resolved_at FROM sync_conflicts WHERE organization_id=? AND operation_id=?''';
