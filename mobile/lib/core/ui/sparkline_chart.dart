import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Lightweight, 60fps/120fps native Flutter sparkline chart with smooth cubic bezier curve,
/// gradient area fill, interactive scrubber pin, and floating tooltip callout.
class SparklineChart extends StatefulWidget {
  final List<num> data;
  final List<String>? labels;
  final Color lineColor;
  final double height;
  final double? width;
  final bool showEndDot;
  final bool fillGradient;
  final ValueChanged<int>? onPointSelected;

  const SparklineChart({
    super.key,
    required this.data,
    this.labels,
    required this.lineColor,
    this.height = 36,
    this.width,
    this.showEndDot = true,
    this.fillGradient = true,
    this.onPointSelected,
  });

  @override
  State<SparklineChart> createState() => _SparklineChartState();
}

class _SparklineChartState extends State<SparklineChart> {
  int? _selectedIdx;

  void _selectAt(double dx, double width) {
    if (widget.data.isEmpty || width <= 0) return;
    final idx = widget.data.length == 1
        ? 0
        : ((dx.clamp(0.0, width) / width) * (widget.data.length - 1))
            .round()
            .clamp(0, widget.data.length - 1);
    if (_selectedIdx != idx) {
      setState(() => _selectedIdx = idx);
      widget.onPointSelected?.call(idx);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.data.isEmpty) {
      return SizedBox(
        height: widget.height,
        width: widget.width,
        child: Center(
          child: Container(
            height: 2,
            color: widget.lineColor.withValues(alpha: 0.2),
          ),
        ),
      );
    }

    final selIdx = (_selectedIdx != null && _selectedIdx! < widget.data.length)
        ? _selectedIdx
        : null;
    final selVal = selIdx != null ? widget.data[selIdx] : null;
    final selLabel = (selIdx != null &&
            widget.labels != null &&
            selIdx < widget.labels!.length)
        ? '${widget.labels![selIdx]}: '
        : '';

    return SizedBox(
      height: widget.height,
      width: widget.width,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth.isFinite ? constraints.maxWidth : (widget.width ?? 120.0);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _selectAt(d.localPosition.dx, w),
            onHorizontalDragUpdate: (d) => _selectAt(d.localPosition.dx, w),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _SparklinePainter(
                      points: widget.data.map((e) => e.toDouble()).toList(),
                      lineColor: widget.lineColor,
                      showEndDot: widget.showEndDot,
                      fillGradient: widget.fillGradient,
                      selectedIndex: selIdx,
                    ),
                  ),
                ),
                if (selVal != null)
                  Positioned(
                    top: 0,
                    right: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A).withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '$selLabel${selVal.toDouble().toStringAsFixed(selVal == selVal.roundToDouble() ? 0 : 1)}',
                        style: const TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  final List<double> points;
  final Color lineColor;
  final bool showEndDot;
  final bool fillGradient;
  final int? selectedIndex;

  _SparklinePainter({
    required this.points,
    required this.lineColor,
    required this.showEndDot,
    required this.fillGradient,
    this.selectedIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    if (points.length == 1) {
      final center = Offset(size.width / 2, size.height / 2);
      final paint = Paint()
        ..color = lineColor
        ..style = PaintingStyle.fill;
      canvas.drawCircle(center, 3, paint);
      return;
    }

    double minY = points.reduce(math.min);
    double maxY = points.reduce(math.max);
    if ((maxY - minY).abs() < 0.001) {
      // Flat line when all points are identical
      minY -= 1.0;
      maxY += 1.0;
    }

    final double rangeY = maxY - minY;
    final double stepX = size.width / (points.length - 1);
    const double paddingV = 4.0;
    final double usableHeight = math.max(0.0, size.height - (paddingV * 2));

    final List<Offset> computedOffsets = [];
    for (int i = 0; i < points.length; i++) {
      final x = i * stepX;
      final normalized = (points[i] - minY) / rangeY;
      final y = (size.height - paddingV) - (normalized * usableHeight);
      computedOffsets.add(Offset(x, y));
    }

    // Build smooth cubic bezier curve
    final path = Path();
    path.moveTo(computedOffsets.first.dx, computedOffsets.first.dy);

    for (int i = 0; i < computedOffsets.length - 1; i++) {
      final p0 = computedOffsets[i];
      final p1 = computedOffsets[i + 1];
      final controlX = (p0.dx + p1.dx) / 2;
      path.cubicTo(controlX, p0.dy, controlX, p1.dy, p1.dx, p1.dy);
    }

    // 1. Fill gradient under the curve
    if (fillGradient) {
      final fillPath = Path.from(path)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();

      final fillPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            lineColor.withOpacity(0.28),
            lineColor.withOpacity(0.02),
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height))
        ..style = PaintingStyle.fill;

      canvas.drawPath(fillPath, fillPaint);
    }

    // 2. Stroke line
    final strokePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(path, strokePaint);

    // 3. Highlight active scrubber or final data point with glowing pin
    final activeIdx = (selectedIndex != null && selectedIndex! < computedOffsets.length)
        ? selectedIndex
        : (showEndDot && computedOffsets.isNotEmpty ? computedOffsets.length - 1 : null);
    if (activeIdx != null) {
      final pt = computedOffsets[activeIdx];
      if (selectedIndex != null) {
        final guidePaint = Paint()
          ..color = lineColor.withValues(alpha: 0.45)
          ..strokeWidth = 1.2;
        canvas.drawLine(Offset(pt.dx, 0), Offset(pt.dx, size.height), guidePaint);
      }

      final glowPaint = Paint()
        ..color = lineColor.withValues(alpha: 0.35)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(pt, 6, glowPaint);

      final dotPaint = Paint()
        ..color = lineColor
        ..style = PaintingStyle.fill;
      canvas.drawCircle(pt, 3.5, dotPaint);

      final innerPaint = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.fill;
      canvas.drawCircle(pt, 1.5, innerPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) {
    if (oldDelegate.points.length != points.length ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.showEndDot != showEndDot ||
        oldDelegate.selectedIndex != selectedIndex) {
      return true;
    }
    for (int i = 0; i < points.length; i++) {
      if (oldDelegate.points[i] != points[i]) return true;
    }
    return false;
  }
}

