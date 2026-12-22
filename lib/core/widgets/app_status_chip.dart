import 'package:material_ui/material_ui.dart';

import '../models/agro_models.dart';
import '../theme/app_theme.dart';

class AppStatusChip extends StatelessWidget {
  const AppStatusChip({
    required this.state,
    super.key,
    this.compact = false,
  });

  final SyncState state;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tint = switch (state) {
      SyncState.synced => context.agro.leaf,
      SyncState.pending => context.agro.amber,
      SyncState.localOnly => context.agro.blue,
    };
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 5 : 7,
      ),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(state.icon, color: tint, size: compact ? 12 : 14),
          const SizedBox(width: 5),
          Flexible(
              child: Text(
            state.label,
            style: TextStyle(
              color: tint,
              fontSize: compact ? 10 : 11,
              fontWeight: FontWeight.w700,
            ),
          )),
        ],
      ),
    );
  }
}
