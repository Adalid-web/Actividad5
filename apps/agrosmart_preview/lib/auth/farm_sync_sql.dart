// Only constant statements; sync state is stored inside the encrypted identity DB.
const syncOwnerOnly =
    '''SELECT count(*) AS n FROM organization_members WHERE organization_id=? AND status='active' ''';
const syncOwnerRole =
    '''SELECT count(*) AS n FROM member_roles WHERE organization_id=?1 AND member_id=?2 AND role_code='Owner' AND (SELECT count(*) FROM member_roles WHERE organization_id=?1 AND member_id=?2)=1 ''';
const syncInventoryBlock =
    '''SELECT 1 FROM activity_inputs WHERE organization_id=?1 UNION ALL SELECT 1 FROM inventory_movements WHERE organization_id=?1 LIMIT 1''';
const syncBinding =
    '''SELECT cursor FROM sync_checkpoints WHERE organization_id=? AND stream='farm.sync.binding.v1' ''';
const syncBind =
    '''INSERT INTO sync_checkpoints(organization_id,stream,cursor) VALUES(?,'farm.sync.binding.v1',?) ON CONFLICT(organization_id,stream) DO NOTHING''';
const syncCursor =
    '''SELECT cursor FROM sync_checkpoints WHERE organization_id=? AND stream='farm.sync.cursor.v1' ''';
const syncAdvance =
    '''INSERT INTO sync_checkpoints(organization_id,stream,cursor) VALUES(?,'farm.sync.cursor.v1',?) ON CONFLICT(organization_id,stream) DO UPDATE SET cursor=excluded.cursor''';
const syncNext =
    '''SELECT * FROM sync_outbox WHERE organization_id=? AND entity_type IN ('producer','plot','cropBatch','activity') AND status<>'synced' AND NOT (status='failed' AND entity_type IN ('producer','plot') AND operation_type='update' AND COALESCE(last_error_code,'')='accepted_remote_stale_'||entity_type AND EXISTS(SELECT 1 FROM sync_conflicts c WHERE c.organization_id=sync_outbox.organization_id AND c.operation_id=sync_outbox.operation_id AND c.resolved_at IS NOT NULL AND c.local_payload=sync_outbox.payload)) ORDER BY rowid LIMIT 1''';
const syncPrevious =
    '''SELECT base_version,payload FROM sync_outbox WHERE organization_id=? AND entity_type=? AND entity_id=? AND local_revision=? AND status='synced' ''';
const syncPrepare =
    '''UPDATE sync_outbox SET status='syncing',base_version=?,next_attempt_at=NULL,last_error_code=NULL WHERE organization_id=? AND operation_id=? AND status='pending' ''';
const syncRetry =
    '''UPDATE sync_outbox SET retry_count=retry_count+1,next_attempt_at=?,last_error_code='transport_retry' WHERE organization_id=? AND operation_id=? AND status='syncing' ''';
const syncAck =
    '''UPDATE sync_outbox SET status='synced',next_attempt_at=NULL,last_error_code=NULL WHERE organization_id=? AND operation_id=? AND status='syncing' AND base_version=?''';
const syncReject =
    '''UPDATE sync_outbox SET status=?,next_attempt_at=NULL,last_error_code=? WHERE organization_id=? AND operation_id=? AND status='syncing' ''';
const syncConflict =
    '''INSERT INTO sync_conflicts(id,organization_id,operation_id,local_payload,remote_payload,created_at) VALUES(?,?,?,?,?,?) ON CONFLICT(operation_id) DO NOTHING''';
const syncReceiptHistory =
    '''SELECT payload FROM sync_outbox WHERE organization_id=? AND entity_type=? AND entity_id=? AND status='synced' AND base_version+1=?''';
const syncUntracked =
    '''SELECT 1 FROM (SELECT 'producer' AS kind,id,organization_id,server_version,local_revision,sync_status FROM producers UNION ALL SELECT 'plot',id,organization_id,server_version,local_revision,sync_status FROM plots UNION ALL SELECT 'cropBatch',id,organization_id,server_version,local_revision,sync_status FROM crop_batches UNION ALL SELECT 'activity',id,organization_id,server_version,local_revision,sync_status FROM agricultural_activities) r WHERE r.organization_id=? AND (r.server_version=0 OR r.sync_status<>'synced') AND NOT EXISTS(SELECT 1 FROM sync_outbox o WHERE o.organization_id=r.organization_id AND o.entity_type=r.kind AND o.entity_id=r.id AND o.local_revision=r.local_revision AND o.status<>'synced') LIMIT 1''';
const syncPullBlocked =
    '''SELECT 1 FROM sync_outbox WHERE organization_id=? AND entity_type IN ('producer','plot','cropBatch','activity') AND status<>'synced' AND NOT (status='failed' AND entity_type IN ('producer','plot') AND operation_type='update' AND COALESCE(last_error_code,'')='accepted_remote_stale_'||entity_type AND EXISTS(SELECT 1 FROM sync_conflicts c WHERE c.organization_id=sync_outbox.organization_id AND c.operation_id=sync_outbox.operation_id AND c.resolved_at IS NOT NULL AND c.local_payload=sync_outbox.payload)) LIMIT 1''';
const syncLocalOnly =
    '''SELECT count(*) AS n FROM sync_outbox WHERE organization_id=? AND entity_type IN ('input','activityInput','inventoryMovement') AND status<>'synced' AND NOT (status='failed' AND entity_type='input' AND operation_type='update' AND COALESCE(last_error_code,'')='accepted_remote_stale_input' AND EXISTS(SELECT 1 FROM sync_conflicts c WHERE c.organization_id=sync_outbox.organization_id AND c.operation_id=sync_outbox.operation_id AND c.resolved_at IS NOT NULL AND c.local_payload=sync_outbox.payload)) ''';
const syncProducerAck =
    '''UPDATE producers SET server_version=?,sync_status=CASE WHEN local_revision=? THEN 'synced' ELSE 'pending' END WHERE organization_id=? AND id=? AND server_version=? AND local_revision>=?''';
const syncPlotAck =
    '''UPDATE plots SET server_version=?,sync_status=CASE WHEN local_revision=? THEN 'synced' ELSE 'pending' END WHERE organization_id=? AND id=? AND server_version=? AND local_revision>=?''';
const syncCropAck =
    '''UPDATE crop_batches SET server_version=?,sync_status=CASE WHEN local_revision=? THEN 'synced' ELSE 'pending' END WHERE organization_id=? AND id=? AND server_version=? AND local_revision>=?''';
const syncActivityAck =
    '''UPDATE agricultural_activities SET server_version=?,sync_status=CASE WHEN local_revision=? THEN 'synced' ELSE 'pending' END WHERE organization_id=? AND id=? AND server_version=? AND local_revision>=?''';
const syncProducerInsert =
    '''INSERT INTO producers(id,organization_id,full_name,community,created_at,updated_at,is_deleted,server_version,sync_status) VALUES(?,?,?,?,?,?,?,?,'synced')''';
const syncPlotInsert =
    '''INSERT INTO plots(id,organization_id,producer_id,name,location,area_hectares,created_at,updated_at,is_deleted,server_version,sync_status) VALUES(?,?,?,?,?,?,?,?,?,?,'synced')''';
const syncCropInsert =
    '''INSERT INTO crop_batches(id,organization_id,plot_id,crop_name,variety,planting_date,estimated_harvest_date,status,created_at,updated_at,is_deleted,server_version,sync_status) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,'synced')''';
const syncActivityInsert =
    '''INSERT INTO agricultural_activities(id,organization_id,crop_batch_id,activity_type,description,performed_at,harvest_quantity_milli,harvest_unit,created_at,updated_at,is_deleted,server_version,sync_status) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,'synced')''';
const syncProducerUpdate =
    '''UPDATE producers SET full_name=?,community=?,updated_at=?,is_deleted=?,server_version=?,local_revision=local_revision+1,sync_status='synced' WHERE organization_id=? AND id=? AND server_version=? AND sync_status='synced' AND is_deleted=0''';
const syncPlotUpdate =
    '''UPDATE plots SET name=?,location=?,area_hectares=?,updated_at=?,is_deleted=?,server_version=?,local_revision=local_revision+1,sync_status='synced' WHERE organization_id=? AND id=? AND server_version=? AND sync_status='synced' AND is_deleted=0''';
const syncCropUpdate =
    '''UPDATE crop_batches SET crop_name=?,variety=?,planting_date=?,estimated_harvest_date=?,status=?,updated_at=?,is_deleted=?,server_version=?,local_revision=local_revision+1,sync_status='synced' WHERE organization_id=? AND id=? AND server_version=? AND sync_status='synced' AND is_deleted=0''';
const syncActivityUpdate =
    '''UPDATE agricultural_activities SET activity_type=?,description=?,performed_at=?,harvest_quantity_milli=?,harvest_unit=?,updated_at=?,is_deleted=?,server_version=?,local_revision=local_revision+1,sync_status='synced' WHERE organization_id=? AND id=? AND server_version=? AND sync_status='synced' AND is_deleted=0''';
const syncProducerChildren =
    '''SELECT 1 FROM plots WHERE organization_id=? AND producer_id=? AND is_deleted=0 LIMIT 1''';
const syncPlotChildren =
    '''SELECT 1 FROM crop_batches WHERE organization_id=? AND plot_id=? AND is_deleted=0 LIMIT 1''';
const syncCropChildren =
    '''SELECT 1 FROM agricultural_activities WHERE organization_id=? AND crop_batch_id=? AND is_deleted=0 LIMIT 1''';
const syncProducerPhone =
    '''SELECT 1 FROM producers WHERE organization_id=? AND id=? AND phone IS NOT NULL LIMIT 1''';
const syncCropHasHarvest =
    '''SELECT 1 FROM agricultural_activities WHERE organization_id=? AND crop_batch_id=? AND activity_type='harvest' AND is_deleted=0 AND harvest_quantity_milli IS NOT NULL LIMIT 1''';
const syncBindingDuplicate =
    r'''SELECT 1 FROM sync_checkpoints WHERE organization_id<>? AND stream='farm.sync.binding.v1' AND json_valid(cursor) AND json_extract(cursor,'$.origin')=? AND json_extract(cursor,'$.remoteOrg')=? LIMIT 1''';
const syncPreviouslySent =
    '''SELECT 1 FROM sync_outbox WHERE organization_id=?1 AND entity_type IN ('producer','plot','cropBatch','activity') AND status<>'pending' UNION ALL SELECT 1 FROM producers WHERE organization_id=?1 AND server_version>0 UNION ALL SELECT 1 FROM plots WHERE organization_id=?1 AND server_version>0 UNION ALL SELECT 1 FROM crop_batches WHERE organization_id=?1 AND server_version>0 UNION ALL SELECT 1 FROM agricultural_activities WHERE organization_id=?1 AND server_version>0 LIMIT 1''';
// Read-only review of locally retained rejection evidence. Never expose payloads
// to non-owners or pretend an error-code receipt is a remote record.
const syncReviewRows =
    '''SELECT o.operation_id,o.entity_type,o.entity_id,o.operation_type,o.base_version,o.local_revision,o.status,o.last_error_code,o.payload,o.created_at,c.remote_payload,c.resolved_at,(SELECT MAX(a.occurred_at) FROM audit_events a WHERE a.organization_id=o.organization_id AND a.event_code='local.sync.reviewed' AND a.resource_id=o.operation_id) AS reviewed_at FROM sync_outbox o LEFT JOIN sync_conflicts c ON c.organization_id=o.organization_id AND c.operation_id=o.operation_id WHERE o.organization_id=?1 AND o.status IN ('failed','conflict') AND o.operation_id>?3 AND EXISTS(SELECT 1 FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations g ON g.id=m.organization_id JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id WHERE m.organization_id=o.organization_id AND m.user_id=?2 AND m.status='active' AND u.disabled=0 AND u.identity_kind='local' AND g.kind='local' AND mr.role_code='Owner' AND (SELECT count(*) FROM role_permissions p WHERE p.role_code=mr.role_code AND p.permission_code IN ('producer.read','plot.read','crop.read','activity.read','inventory.read','report.export'))=6) ORDER BY o.operation_id LIMIT 25''';
const syncReviewOne =
    '''SELECT operation_id FROM sync_outbox WHERE organization_id=? AND operation_id=? AND status IN ('failed','conflict')''';

// Only reopen a previously frozen, unresolved exact envelope. No rebasing,
// replacement operation, cursor update, or stock mutation is permitted here.
const syncReopenConflict =
    '''UPDATE sync_outbox SET status='syncing',next_attempt_at=NULL,last_error_code=NULL WHERE organization_id=? AND operation_id=? AND status='conflict' AND EXISTS(SELECT 1 FROM sync_conflicts c WHERE c.organization_id=sync_outbox.organization_id AND c.operation_id=sync_outbox.operation_id AND c.resolved_at IS NULL AND c.local_payload=sync_outbox.payload)''';
const syncCloseConfirmedConflict =
    '''UPDATE sync_conflicts SET resolved_at=? WHERE organization_id=? AND operation_id=? AND resolved_at IS NULL AND EXISTS(SELECT 1 FROM sync_outbox o WHERE o.organization_id=sync_conflicts.organization_id AND o.operation_id=sync_conflicts.operation_id AND o.status='synced' AND o.payload=sync_conflicts.local_payload)''';
const syncReopenState =
    '''SELECT status FROM sync_outbox WHERE organization_id=? AND operation_id=?''';

// A narrow terminal rejection, NOT a successful send. Keep original envelope
// and first conflict evidence. All steps must commit with the contiguous feed.
const syncDiscardPending =
    '''SELECT * FROM sync_outbox WHERE organization_id=? AND status<>'synced' AND NOT (status='failed' AND entity_type IN ('producer','plot') AND operation_type='update' AND COALESCE(last_error_code,'')='accepted_remote_stale_'||entity_type AND EXISTS(SELECT 1 FROM sync_conflicts c WHERE c.organization_id=sync_outbox.organization_id AND c.operation_id=sync_outbox.operation_id AND c.resolved_at IS NOT NULL AND c.local_payload=sync_outbox.payload)) AND NOT (status='failed' AND entity_type='input' AND operation_type='update' AND COALESCE(last_error_code,'')='accepted_remote_stale_input' AND EXISTS(SELECT 1 FROM sync_conflicts c WHERE c.organization_id=sync_outbox.organization_id AND c.operation_id=sync_outbox.operation_id AND c.resolved_at IS NOT NULL AND c.local_payload=sync_outbox.payload)) ORDER BY rowid LIMIT 2''';
const syncDiscardRestoreBase =
    '''UPDATE producers SET full_name=?,community=?,updated_at=?,sync_status='synced' WHERE organization_id=? AND id=? AND server_version=? AND local_revision=? AND sync_status='pending' AND is_deleted=0 AND phone IS NULL''';
const syncDiscardReject =
    '''UPDATE sync_outbox SET status='failed',last_error_code='accepted_remote_stale_'||entity_type,next_attempt_at=NULL WHERE organization_id=? AND operation_id=? AND entity_type IN ('producer','plot') AND operation_type='update' AND status='conflict' AND base_version>0 AND EXISTS(SELECT 1 FROM sync_conflicts c WHERE c.organization_id=sync_outbox.organization_id AND c.operation_id=sync_outbox.operation_id AND c.resolved_at IS NULL AND c.local_payload=sync_outbox.payload)''';
const syncDiscardClose =
    '''UPDATE sync_conflicts SET resolved_at=? WHERE organization_id=? AND operation_id=? AND resolved_at IS NULL AND EXISTS(SELECT 1 FROM sync_outbox o WHERE o.organization_id=sync_conflicts.organization_id AND o.operation_id=sync_conflicts.operation_id AND o.entity_type IN ('producer','plot') AND o.operation_type='update' AND o.status='failed' AND o.last_error_code='accepted_remote_stale_'||o.entity_type AND o.payload=sync_conflicts.local_payload)''';

const syncDiscardProducer =
    '''SELECT sync_status FROM producers WHERE organization_id=? AND id=?''';

const syncDiscardRestorePlot =
    '''UPDATE plots SET name=?,location=?,area_hectares=?,updated_at=?,sync_status='synced' WHERE organization_id=? AND id=? AND server_version=? AND local_revision=? AND sync_status='pending' AND is_deleted=0 AND producer_id=?''';
const syncDiscardPlot =
    '''SELECT sync_status FROM plots WHERE organization_id=? AND id=?''';
