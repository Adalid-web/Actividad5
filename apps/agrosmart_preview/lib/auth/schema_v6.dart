// Additive migration for the agricultural QA only. Existing unmeasured harvests
// remain explicitly unknown. No migration touches identity or credentials.
const schemaV6 = <String>[
  '''ALTER TABLE agricultural_activities ADD COLUMN harvest_quantity_milli INTEGER CHECK(harvest_quantity_milli IS NULL OR harvest_quantity_milli BETWEEN 1 AND 1000000000000)''',
  '''ALTER TABLE agricultural_activities ADD COLUMN harvest_unit TEXT CHECK(harvest_unit IS NULL OR harvest_unit IN ('kg','l','unit'))''',
  '''CREATE TRIGGER harvest_insert_valid BEFORE INSERT ON agricultural_activities WHEN (NEW.activity_type='harvest' AND (NEW.harvest_quantity_milli IS NULL OR NEW.harvest_unit IS NULL OR (NEW.harvest_unit='unit' AND NEW.harvest_quantity_milli%1000<>0))) OR (NEW.activity_type<>'harvest' AND (NEW.harvest_quantity_milli IS NOT NULL OR NEW.harvest_unit IS NOT NULL)) BEGIN SELECT RAISE(ABORT,'Invalid harvest measurement'); END''',
  '''CREATE TRIGGER harvest_update_valid BEFORE UPDATE OF activity_type,harvest_quantity_milli,harvest_unit ON agricultural_activities WHEN (NEW.activity_type='harvest' AND (NEW.harvest_quantity_milli IS NULL OR NEW.harvest_unit IS NULL OR (NEW.harvest_unit='unit' AND NEW.harvest_quantity_milli%1000<>0))) OR (NEW.activity_type<>'harvest' AND (NEW.harvest_quantity_milli IS NOT NULL OR NEW.harvest_unit IS NOT NULL)) BEGIN SELECT RAISE(ABORT,'Invalid harvest measurement'); END''',
];
const harvestDefinitionsSql =
    "SELECT sql FROM sqlite_master WHERE type='trigger' AND name IN ('harvest_insert_valid','harvest_update_valid')";
const harvestColumnsSql =
    "SELECT count(*) AS n FROM pragma_table_info('agricultural_activities') WHERE (name='harvest_quantity_milli' AND type='INTEGER' AND [notnull]=0) OR (name='harvest_unit' AND type='TEXT' AND [notnull]=0)";
const harvestIntegritySql =
    "SELECT 1 FROM agricultural_activities WHERE (harvest_quantity_milli IS NULL)<>(harvest_unit IS NULL) OR (activity_type<>'harvest' AND harvest_quantity_milli IS NOT NULL) OR (harvest_quantity_milli IS NOT NULL AND (harvest_quantity_milli NOT BETWEEN 1 AND 1000000000000 OR harvest_unit NOT IN ('kg','l','unit') OR (harvest_unit='unit' AND harvest_quantity_milli%1000<>0))) LIMIT 1";
bool harvestDefinitionsMatch(Iterable<String?> definitions) {
  final seen = definitions.toSet();
  return seen.length == 2 && seen.containsAll(schemaV6.skip(2));
}
