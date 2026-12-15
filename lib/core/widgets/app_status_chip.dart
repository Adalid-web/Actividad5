import 'package:material_ui/material_ui.dart';

import '../models/agro_models.dart';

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
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 5 : 7,
      ),
      decoration: BoxDecoration(
        color: state.background,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(state.icon, color: state.color, size: compact ? 12 : 14),
          const SizedBox(width: 5),
          Text(
            state.label,
            style: TextStyle(
              color: state.color,
              fontSize: compact ? 10 : 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
