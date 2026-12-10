// Repository rechecks scoped resource authorization for every operation.
const mlRunAdd =
    '''INSERT INTO private_ml_runs SELECT ?1,?2,?3,?4,?5,?6,?7,?8,?9 WHERE EXISTS(SELECT 1 FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id WHERE m.organization_id=?1 AND m.user_id=?2 AND m.status='active' AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local')''';
const mlRunList =
    '''SELECT id,created_at,dataset_sha,report_sha,payload FROM private_ml_runs WHERE organization_id=?1 AND user_id=?2 AND kind=?3 AND resource_id=?4 AND EXISTS(SELECT 1 FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id WHERE m.organization_id=?1 AND m.user_id=?2 AND m.status='active' AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local') ORDER BY created_at DESC,id DESC LIMIT 10''';
const mlRunDelete =
    '''DELETE FROM private_ml_runs WHERE organization_id=?1 AND user_id=?2 AND kind=?3 AND resource_id=?4 AND id=?5 AND EXISTS(SELECT 1 FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id WHERE m.organization_id=?1 AND m.user_id=?2 AND m.status='active' AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local')''';

const mlRunById =
    '''SELECT id,created_at,dataset_sha,report_sha,payload FROM private_ml_runs WHERE organization_id=?1 AND user_id=?2 AND kind=?3 AND resource_id=?4 AND id=?5 AND EXISTS(SELECT 1 FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id WHERE m.organization_id=?1 AND m.user_id=?2 AND m.status='active' AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local')''';

// Current roles, grants and assignments; no stored grant authorizes a read.
const mlScopeStamp =
    '''SELECT mr.role_code,p.permission_code,coalesce(a.scope_kind,'') AS scope_kind,coalesce(a.resource_id,'') AS resource_id FROM organization_members m JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id JOIN role_permissions p ON p.role_code=mr.role_code LEFT JOIN resource_assignments a ON a.organization_id=m.organization_id AND a.member_id=m.id AND a.role_code=mr.role_code WHERE m.organization_id=? AND m.user_id=? AND m.status='active' ORDER BY mr.role_code,p.permission_code,scope_kind,resource_id''';
const mlActiveSet =
    '''INSERT INTO private_ml_active SELECT ?1,?2,?3,?4,?5,?6,?7 WHERE EXISTS(SELECT 1 FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id WHERE m.organization_id=?1 AND m.user_id=?2 AND m.status='active' AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local') ON CONFLICT(organization_id,user_id,kind,resource_id) DO UPDATE SET run_id=excluded.run_id,scope_sha=excluded.scope_sha,activated_at=excluded.activated_at''';
const mlActiveGet =
    '''SELECT a.run_id,a.scope_sha,a.activated_at,r.dataset_sha,r.report_sha FROM private_ml_active a JOIN private_ml_runs r ON r.organization_id=a.organization_id AND r.user_id=a.user_id AND r.id=a.run_id WHERE a.organization_id=?1 AND a.user_id=?2 AND a.kind=?3 AND a.resource_id=?4 AND EXISTS(SELECT 1 FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id WHERE m.organization_id=?1 AND m.user_id=?2 AND m.status='active' AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local')''';
const mlActiveClear =
    '''DELETE FROM private_ml_active WHERE organization_id=?1 AND user_id=?2 AND kind=?3 AND resource_id=?4 AND EXISTS(SELECT 1 FROM organization_members m JOIN users u ON u.id=m.user_id WHERE m.organization_id=?1 AND m.user_id=?2 AND m.status='active' AND u.disabled=0)''';
