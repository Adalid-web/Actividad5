import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Avatar vectorial inspirado directamente en `kxBot` de **Kortex**:
/// insignia lima metálica (`#E6FF92 → #A6D419`) + cabeza grafito + ojos `#C6F23A`.
class KortexBotAvatar extends StatelessWidget {
  const KortexBotAvatar({
    this.size = 44,
    this.showOnlineDot = true,
    super.key,
  });

  final double size;
  final bool showOnlineDot;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(size * 0.32),
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [AppColors.limeSoft, AppColors.limeDeep],
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.lime.withValues(alpha: 0.24),
                  blurRadius: 12,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            padding: EdgeInsets.all(size * 0.14),
            child: CustomPaint(
              painter: _KortexBotPainter(),
            ),
          ),
          if (showOnlineDot)
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: size * 0.26,
                height: size * 0.26,
                decoration: BoxDecoration(
                  color: AppColors.signal,
                  shape: BoxShape.circle,
                  border: Border.all(color: context.agro.paper, width: 2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _KortexBotPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 132.0;
    final sy = size.height / 112.0;
    canvas.scale(sx, sy);
    canvas.translate(-14, -4);

    // Antena
    final antPaint = Paint()
      ..color = const Color(0xFF111514)
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(80, 36), const Offset(80, 18), antPaint);
    canvas.drawCircle(
      const Offset(80, 14),
      6.5,
      Paint()..color = const Color(0xFFF5F7F8),
    );

    // Orejas
    final darkPaint = Paint()..color = const Color(0xFF111514);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(17, 57, 17, 36),
        const Radius.circular(8.5),
      ),
      darkPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(126, 57, 17, 36),
        const Radius.circular(8.5),
      ),
      darkPaint,
    );

    // Cabeza metálica degradada
    const headRect = Rect.fromLTWH(28, 32, 104, 82);
    final headPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF545C5E), Color(0xFF202625)],
      ).createShader(headRect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(headRect, const Radius.circular(32)),
      headPaint,
    );

    // Visor
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(40, 50, 80, 47),
        const Radius.circular(19),
      ),
      darkPaint,
    );

    // Ojos lima Kortex
    final eyePaint = Paint()..color = AppColors.lime;
    canvas.drawOval(const Rect.fromLTWH(58.5, 65, 11, 16), eyePaint);
    canvas.drawOval(const Rect.fromLTWH(90.5, 65, 11, 16), eyePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Punto de estado con halo estilo `.k-ringdot` de Kortex / HUD de Construct.
class LiveRingDot extends StatelessWidget {
  const LiveRingDot({
    this.color = AppColors.signal,
    this.size = 8,
    super.key,
  });

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size + 8,
      height: size + 8,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        shape: BoxShape.circle,
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}

/// Etiqueta de telemetría compacta inspirada en el HUD de **Construct**.
class HudTelemetryChip extends StatelessWidget {
  const HudTelemetryChip({
    required this.label,
    this.icon,
    this.color,
    super.key,
  });

  final String label;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? context.agro.forest;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: tint.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: tint),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: tint,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tarjeta oscura con resplandor radial lima/esmeralda estilo Kortex `.k-breath`.
class KortexSpotlightCard extends StatelessWidget {
  const KortexSpotlightCard({
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.borderRadius = 22,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: const Color(0xFF0A1411),
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(
            color: AppColors.signal.withValues(alpha: 0.22),
          ),
          gradient: RadialGradient(
            center: const Alignment(0.92, -0.95),
            radius: 1.35,
            colors: [
              AppColors.lime.withValues(alpha: 0.18),
              AppColors.signal.withValues(alpha: 0.08),
              const Color(0xFF07110E),
            ],
          ),
        ),
        padding: padding,
        child: child,
      ),
    );
  }
}

/// Tarjeta interactiva tipo abanico/giro inspirada en `.k-fan` de **Kortex**
/// para explorar los especialistas agrícolas de AgroSmart IA.
class AgentFlipCard extends StatefulWidget {
  const AgentFlipCard({
    required this.title,
    required this.role,
    required this.detail,
    required this.icon,
    required this.accent,
    required this.onQuery,
    super.key,
  });

  final String title;
  final String role;
  final String detail;
  final IconData icon;
  final Color accent;
  final VoidCallback onQuery;

  @override
  State<AgentFlipCard> createState() => _AgentFlipCardState();
}

class _AgentFlipCardState extends State<AgentFlipCard> {
  bool _flipped = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.agro;
    return SizedBox(
      width: 176,
      child: Material(
        color: _flipped ? const Color(0xFF0A1713) : palette.paper,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => setState(() => _flipped = !_flipped),
          child: Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: _flipped
                    ? AppColors.lime.withValues(alpha: 0.55)
                    : palette.line,
              ),
            ),
            child: _flipped
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.lime,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const Icon(Icons.flip_to_front_rounded,
                              size: 14, color: Colors.white54),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.detail,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 8),
                      InkWell(
                        onTap: widget.onQuery,
                        borderRadius: BorderRadius.circular(99),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: AppColors.lime,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: const Text(
                            'Consultar →',
                            style: TextStyle(
                              color: AppColors.obsidian,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: widget.accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child:
                                Icon(widget.icon, size: 16, color: widget.accent),
                          ),
                          const Spacer(),
                          Icon(Icons.touch_app_outlined,
                              size: 13, color: palette.muted),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.role,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.muted,
                          fontSize: 11,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
