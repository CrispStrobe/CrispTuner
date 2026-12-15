import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'note_intonation.dart';
import 'theme.dart';

/// Pitch deviation during the isolated portion of a note. Unmeasured gaps
/// leave breaks in the trace and the green band shows the selected tolerance.
class PracticePitchContour extends StatelessWidget {
  const PracticePitchContour({
    super.key,
    required this.points,
    required this.start,
    required this.end,
    required this.hopSamples,
    required this.windowSamples,
    required this.tolerance,
    required this.title,
    required this.durationLabel,
  });

  final List<PitchObservation> points;
  final int start;
  final int end;
  final int hopSamples;
  final int windowSamples;
  final int tolerance;
  final String title;
  final String durationLabel;

  @override
  Widget build(BuildContext context) {
    final palette = TunerPalette.of(context);
    var extreme = tolerance.toDouble();
    for (final point in points) {
      extreme = math.max(extreme, point.cents.abs());
    }
    final limit = math.max(10, (extreme / 5).ceil() * 5);
    final label = TextStyle(fontSize: 11, color: palette.textSecondary);
    return Semantics(
      image: true,
      label: title,
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 8),
              SizedBox(
                height: 96,
                child: Row(
                  children: [
                    SizedBox(
                      width: 42,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('+$limit¢', style: label),
                          Text('0¢', style: label),
                          Text('−$limit¢', style: label),
                        ],
                      ),
                    ),
                    Expanded(
                      child: CustomPaint(
                        painter: _ContourPainter(this, palette, limit),
                        size: Size.infinite,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 42, top: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('0', style: label),
                    Text(durationLabel, style: label),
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

class _ContourPainter extends CustomPainter {
  _ContourPainter(this.chart, this.palette, this.limit);

  final PracticePitchContour chart;
  final TunerPalette palette;
  final int limit;

  @override
  void paint(Canvas canvas, Size size) {
    double y(double cents) => size.height * (1 - cents / limit) / 2;
    final start = chart.start;
    final duration = chart.end - start;
    if (duration <= 0) return;
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = palette.surfaceStrong);
    canvas.drawRect(
        Rect.fromLTRB(0, y(chart.tolerance.toDouble()), size.width,
            y(-chart.tolerance.toDouble())),
        Paint()..color = palette.inTune.withValues(alpha: 0.17));
    canvas.drawLine(Offset(0, y(0)), Offset(size.width, y(0)),
        Paint()..color = palette.outline);

    final paint = Paint()
      ..color = palette.textPrimary
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    Offset? previous;
    int? previousEnd;
    for (final point in chart.points) {
      final center = point.end - chart.windowSamples / 2;
      final position =
          Offset((center - start) * size.width / duration, y(point.cents));
      if (previous != null && point.end - previousEnd! == chart.hopSamples) {
        canvas.drawLine(previous, position, paint);
      } else {
        canvas.drawCircle(position, 1.5, paint);
      }
      previous = position;
      previousEnd = point.end;
    }
  }

  @override
  bool shouldRepaint(covariant _ContourPainter oldDelegate) =>
      oldDelegate.chart != chart ||
      oldDelegate.palette != palette ||
      oldDelegate.limit != limit;
}
