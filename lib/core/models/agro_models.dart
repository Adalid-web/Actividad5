import 'package:material_ui/material_ui.dart';

enum SyncState { synced, pending, localOnly }

extension SyncStatePresentation on SyncState {
  String get label => switch (this) {
        SyncState.synced => 'Sincronizado',
        SyncState.pending => 'Pendiente',
        SyncState.localOnly => 'Solo en dispositivo',
      };

  Color get color => switch (this) {
        SyncState.synced => const Color(0xFF34765A),
        SyncState.pending => const Color(0xFFB77825),
        SyncState.localOnly => const Color(0xFF547E9B),
      };

  Color get background => switch (this) {
        SyncState.synced => const Color(0xFFE8F3EB),
        SyncState.pending => const Color(0xFFFFF2DD),
        SyncState.localOnly => const Color(0xFFEAF2F7),
      };

  IconData get icon => switch (this) {
        SyncState.synced => Icons.cloud_done_outlined,
        SyncState.pending => Icons.schedule_rounded,
        SyncState.localOnly => Icons.phone_android_rounded,
      };
}

class CatalogItem {
  const CatalogItem({
    required this.title,
    required this.subtitle,
    required this.detail,
    required this.tag,
    required this.state,
    required this.icon,
    this.id,
    this.version,
    this.campos = const {},
  });

  final String? id;
  final int? version;
  final Map<String, Object?> campos;
  final String title;
  final String subtitle;
  final String detail;
  final String tag;
  final SyncState state;
  final IconData icon;
}

class CatalogModule {
  const CatalogModule({
    required this.title,
    required this.description,
    required this.icon,
    required this.addLabel,
    required this.items,
    this.searchHint = 'Buscar registros...',
  });

  final String title;
  final String description;
  final IconData icon;
  final String addLabel;
  final List<CatalogItem> items;
  final String searchHint;
}
