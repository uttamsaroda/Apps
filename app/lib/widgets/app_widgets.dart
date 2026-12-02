import 'package:flutter/material.dart';
import '../services/r2_service.dart';
import '../theme/app_theme.dart';

/// Web-style black floating pill toast matching Team Drive.
void showMsg(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            error ? Icons.error_outline : Icons.check_circle,
            color: error ? AppColors.dangerLight : AppColors.okLight,
            size: 18,
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              msg,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ),
        ],
      ),
      backgroundColor: Colors.black,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      margin: const EdgeInsets.only(left: 24, right: 24, bottom: 26),
    ),
  );
}

/// Circular ring indicator (lifted from Team Drive StorageRing).
class QueueRing extends StatelessWidget {
  final double fraction;
  final String centerLabel;
  final double size;
  final double stroke;

  const QueueRing({
    super.key,
    required this.fraction,
    required this.centerLabel,
    this.size = 54,
    this.stroke = 6.5,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final night = theme.brightness == Brightness.dark;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(size, size),
            painter: _RingPainter(
              fraction: fraction.clamp(0, 1),
              track: night ? AppColors.nightLine : AppColors.dayLine,
              fill: theme.colorScheme.primary,
              stroke: stroke,
            ),
          ),
          Text(
            centerLabel,
            style: TextStyle(fontSize: size * 0.22, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double fraction;
  final Color track;
  final Color fill;
  final double stroke;

  _RingPainter({
    required this.fraction,
    required this.track,
    required this.fill,
    required this.stroke,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - stroke) / 2;
    final trackPaint = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, trackPaint);
    if (fraction > 0) {
      final fillPaint = Paint()
        ..color = fill
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -3.14159 / 2,
        2 * 3.14159 * fraction,
        false,
        fillPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.fraction != fraction || old.track != track || old.fill != fill;
}

/// Sidebar R2 storage & queue status card showing exact free GB out of 10 GB.
class QueueStatusCard extends StatelessWidget {
  final int queuedCount;
  final int maxCount;
  final R2StorageStats storageStats;
  final VoidCallback? onTap;

  const QueueStatusCard({
    super.key,
    required this.queuedCount,
    required this.maxCount,
    required this.storageStats,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final night = Theme.of(context).brightness == Brightness.dark;
    final muted = night ? AppColors.nightMuted : AppColors.dayMuted;
    final frac = maxCount > 0 ? queuedCount / maxCount : 0.0;
    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              QueueRing(
                fraction: frac,
                centerLabel: '$queuedCount/$maxCount',
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.storage_outlined, size: 13, color: muted),
                        const SizedBox(width: 4),
                        Text(
                          'STORAGE',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.8,
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      storageStats.freeLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${storageStats.usedMB.toStringAsFixed(1)} MB used / ${storageStats.totalGB.toStringAsFixed(0)} GB',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
