import 'package:flutter/material.dart';

/// Resolution-independent bespoke vector illustration tailored to each ERP vertical.
/// Uses `RepaintBoundary` and custom geometric `CustomPainter` scenes so cards
/// scale cleanly from mobile phones to high-DPI tablets with zero bitmap blur.
class VerticalVectorIllustration extends StatelessWidget {
  final String industry;
  final Color accentColor;
  final bool isDark;
  final double width;
  final double height;

  const VerticalVectorIllustration({
    super.key,
    required this.industry,
    required this.accentColor,
    required this.isDark,
    this.width = 160,
    this.height = 88,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: width,
        height: height,
        child: CustomPaint(
          painter: _VerticalVectorPainter(
            industry: industry,
            accentColor: accentColor,
            isDark: isDark,
          ),
        ),
      ),
    );
  }
}

/// Architectural multi-entity blueprint backdrop connecting Cafe POS,
/// 20L Packaged Water, and Bulk Water Tankers to a unified holding ledger.
class WorkspaceHeroVectorArt extends StatelessWidget {
  final bool isDark;
  final double width;
  final double height;

  const WorkspaceHeroVectorArt({
    super.key,
    required this.isDark,
    this.width = 230,
    this.height = 96,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: width,
        height: height,
        child: CustomPaint(
          painter: _WorkspaceHeroVectorPainter(isDark: isDark),
        ),
      ),
    );
  }
}

class _VerticalVectorPainter extends CustomPainter {
  final String industry;
  final Color accentColor;
  final bool isDark;

  const _VerticalVectorPainter({
    required this.industry,
    required this.accentColor,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = accentColor.withValues(alpha: isDark ? 0.85 : 0.78)
      ..strokeWidth = 1.7;

    final softFill = Paint()
      ..style = PaintingStyle.fill
      ..color = accentColor.withValues(alpha: isDark ? 0.16 : 0.11);

    final paperFill = Paint()
      ..style = PaintingStyle.fill
      ..color = (isDark ? const Color(0xFF182230) : Colors.white)
          .withValues(alpha: isDark ? 0.88 : 0.92);

    switch (industry) {
      case 'cafe_bakery':
        _paintCafeScene(canvas, w, h, strokePaint, softFill, paperFill);
        break;
      case 'packaged_water':
        _paintPackagedWaterScene(canvas, w, h, strokePaint, softFill, paperFill);
        break;
      case 'bulk_water':
        _paintBulkTankerScene(canvas, w, h, strokePaint, softFill, paperFill);
        break;
      default:
        _paintGeneralErpScene(canvas, w, h, strokePaint, softFill, paperFill);
        break;
    }
  }

  void _paintCafeScene(
    Canvas canvas,
    double w,
    double h,
    Paint stroke,
    Paint softFill,
    Paint paperFill,
  ) {
    // Warm sunlit halo & contour waves
    canvas.drawCircle(Offset(w * 0.76, h * 0.54), h * 0.42, softFill);
    final contour = Path()
      ..moveTo(w * 0.08, h * 0.90)
      ..quadraticBezierTo(w * 0.48, h * 0.56, w * 0.94, h * 0.84);
    canvas.drawPath(
      contour,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = accentColor.withValues(alpha: 0.25),
    );

    // Thermal POS Receipt Card (Left)
    final ticketRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.16, h * 0.18, w * 0.28, h * 0.62),
      const Radius.circular(6),
    );
    canvas.drawRRect(ticketRect, paperFill);
    canvas.drawRRect(ticketRect, stroke..strokeWidth = 1.3);
    for (var i = 0; i < 3; i++) {
      final y = h * (0.34 + i * 0.12);
      canvas.drawLine(
        Offset(w * 0.21, y),
        Offset(w * (0.38 - i * 0.03), y),
        Paint()
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round
          ..color = accentColor.withValues(alpha: 0.5),
      );
    }

    // Artisanal Ceramic Cup & Saucer (Right)
    final cupRect = Rect.fromLTWH(w * 0.52, h * 0.36, w * 0.30, h * 0.34);
    final cupPath = Path()
      ..moveTo(cupRect.left, cupRect.top)
      ..lineTo(cupRect.right, cupRect.top)
      ..lineTo(cupRect.right, cupRect.top + cupRect.height * 0.36)
      ..arcToPoint(
        Offset(cupRect.left, cupRect.top + cupRect.height * 0.36),
        radius: Radius.circular(cupRect.width * 0.5),
      )
      ..close();
    canvas.drawPath(cupPath, paperFill);
    canvas.drawPath(cupPath, stroke..strokeWidth = 1.75);

    // Cup Handle
    canvas.drawArc(
      Rect.fromLTWH(cupRect.right - 3, cupRect.top + 4, 12, 14),
      -1.4,
      2.8,
      false,
      stroke,
    );

    // Saucer & Rising Steam Curves
    canvas.drawLine(
      Offset(w * 0.45, h * 0.76),
      Offset(w * 0.89, h * 0.76),
      stroke..strokeWidth = 2.0,
    );
    for (final dx in [0.61, 0.70, 0.77]) {
      final steam = Path()
        ..moveTo(w * dx, h * 0.30)
        ..cubicTo(w * dx - 3, h * 0.22, w * dx + 4, h * 0.16, w * dx + 1, h * 0.09);
      canvas.drawPath(
        steam,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.4
          ..color = accentColor.withValues(alpha: 0.7),
      );
    }
  }

  void _paintPackagedWaterScene(
    Canvas canvas,
    double w,
    double h,
    Paint stroke,
    Paint softFill,
    Paint paperFill,
  ) {
    // Concentric Hydro Ripples
    final center = Offset(w * 0.72, h * 0.56);
    canvas.drawCircle(
      center,
      h * 0.42,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = accentColor.withValues(alpha: 0.18),
    );
    canvas.drawCircle(center, h * 0.29, softFill);

    // Route Beat Trajectory Line & Delivery Nodes
    final routePath = Path()
      ..moveTo(w * 0.08, h * 0.76)
      ..cubicTo(w * 0.24, h * 0.76, w * 0.28, h * 0.42, w * 0.45, h * 0.42);
    canvas.drawPath(
      routePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = accentColor.withValues(alpha: 0.55),
    );
    canvas.drawCircle(Offset(w * 0.08, h * 0.76), 4, paperFill);
    canvas.drawCircle(Offset(w * 0.08, h * 0.76), 4, stroke..strokeWidth = 1.5);
    canvas.drawCircle(Offset(w * 0.45, h * 0.42), 4, Paint()..color = accentColor);

    // 20L Polycarbonate Jar Silhouette
    final jarBody = RRect.fromRectAndCorners(
      Rect.fromLTWH(w * 0.54, h * 0.24, w * 0.31, h * 0.62),
      topLeft: const Radius.circular(8),
      topRight: const Radius.circular(8),
      bottomLeft: const Radius.circular(6),
      bottomRight: const Radius.circular(6),
    );
    // Cap & Neck
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.63, h * 0.11, w * 0.13, h * 0.08),
        const Radius.circular(2.5),
      ),
      Paint()..color = accentColor,
    );
    canvas.drawRRect(jarBody, paperFill);
    // Water Wave Inside Jar
    final waveRect = RRect.fromRectAndCorners(
      Rect.fromLTWH(w * 0.55, h * 0.56, w * 0.29, h * 0.29),
      bottomLeft: const Radius.circular(5),
      bottomRight: const Radius.circular(5),
    );
    canvas.drawRRect(waveRect, softFill);
    canvas.drawRRect(jarBody, stroke..strokeWidth = 1.8);
    // Structural Ribs
    for (final yRatio in [0.42, 0.54, 0.66]) {
      canvas.drawLine(
        Offset(w * 0.55, h * yRatio),
        Offset(w * 0.84, h * yRatio),
        Paint()
          ..strokeWidth = 1.2
          ..color = accentColor.withValues(alpha: 0.38),
      );
    }

    // Purity Droplet Accent
    final drop = Path()
      ..moveTo(w * 0.90, h * 0.18)
      ..quadraticBezierTo(w * 0.96, h * 0.30, w * 0.90, h * 0.35)
      ..quadraticBezierTo(w * 0.84, h * 0.30, w * 0.90, h * 0.18);
    canvas.drawPath(drop, softFill);
    canvas.drawPath(drop, stroke..strokeWidth = 1.4);
  }

  void _paintBulkTankerScene(
    Canvas canvas,
    double w,
    double h,
    Paint stroke,
    Paint softFill,
    Paint paperFill,
  ) {
    // Borewell Flow Horizon Waves
    final wave1 = Path()
      ..moveTo(w * 0.04, h * 0.85)
      ..quadraticBezierTo(w * 0.28, h * 0.78, w * 0.52, h * 0.85)
      ..quadraticBezierTo(w * 0.74, h * 0.92, w * 0.96, h * 0.83);
    canvas.drawPath(
      wave1,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = accentColor.withValues(alpha: 0.35),
    );

    // 3-Compartment Cylindrical Tank
    final tankRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.12, h * 0.26, w * 0.54, h * 0.34),
      const Radius.circular(14),
    );
    canvas.drawRRect(tankRect, paperFill);
    // Fluid Fill inside tank
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTWH(w * 0.13, h * 0.44, w * 0.52, h * 0.15),
        bottomLeft: const Radius.circular(12),
        bottomRight: const Radius.circular(12),
      ),
      softFill,
    );
    canvas.drawRRect(tankRect, stroke..strokeWidth = 1.8);
    // Compartment Baffles & Top Hatches
    for (final bx in [0.30, 0.48]) {
      canvas.drawLine(
        Offset(w * bx, h * 0.28),
        Offset(w * bx, h * 0.58),
        Paint()
          ..strokeWidth = 1.2
          ..color = accentColor.withValues(alpha: 0.38),
      );
    }
    for (final hx in [0.22, 0.38, 0.53]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * hx, h * 0.19, w * 0.06, h * 0.06),
          const Radius.circular(2),
        ),
        Paint()..color = accentColor,
      );
    }

    // Cab Profile
    final cab = Path()
      ..moveTo(w * 0.68, h * 0.32)
      ..lineTo(w * 0.80, h * 0.32)
      ..lineTo(w * 0.89, h * 0.45)
      ..lineTo(w * 0.89, h * 0.60)
      ..lineTo(w * 0.68, h * 0.60)
      ..close();
    canvas.drawPath(cab, softFill);
    canvas.drawPath(cab, stroke..strokeWidth = 1.7);

    // Chassis Line
    canvas.drawLine(
      Offset(w * 0.14, h * 0.62),
      Offset(w * 0.89, h * 0.62),
      Paint()
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..color = isDark ? Colors.white70 : const Color(0xFF18181B),
    );

    // Multi-Axle Wheels
    for (final wx in [0.24, 0.54, 0.80]) {
      final center = Offset(w * wx, h * 0.68);
      canvas.drawCircle(
        center,
        6.2,
        Paint()..color = isDark ? const Color(0xFF0F172A) : const Color(0xFF18181B),
      );
      canvas.drawCircle(center, 6.2, stroke..strokeWidth = 1.5);
      canvas.drawCircle(center, 2.1, Paint()..color = Colors.white);
    }

    // Flow Meter Gauge (Top Right)
    final gaugeCenter = Offset(w * 0.89, h * 0.22);
    canvas.drawCircle(gaugeCenter, 10, paperFill);
    canvas.drawCircle(gaugeCenter, 10, stroke..strokeWidth = 1.4);
    canvas.drawLine(gaugeCenter, Offset(w * 0.925, h * 0.16), stroke);
  }

  void _paintGeneralErpScene(
    Canvas canvas,
    double w,
    double h,
    Paint stroke,
    Paint softFill,
    Paint paperFill,
  ) {
    canvas.drawCircle(Offset(w * 0.68, h * 0.50), h * 0.40, softFill);
    final ledger = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.18, h * 0.16, w * 0.36, h * 0.66),
      const Radius.circular(8),
    );
    canvas.drawRRect(ledger, paperFill);
    canvas.drawRRect(ledger, stroke..strokeWidth = 1.5);

    // Isometric Inventory Cube (Right)
    final cx = w * 0.72;
    final cy = h * 0.48;
    final hex = Path()
      ..moveTo(cx, cy - 22)
      ..lineTo(cx + 22, cy - 10)
      ..lineTo(cx + 22, cy + 14)
      ..lineTo(cx, cy + 26)
      ..lineTo(cx - 22, cy + 14)
      ..lineTo(cx - 22, cy - 10)
      ..close();
    canvas.drawPath(hex, paperFill);
    canvas.drawPath(hex, stroke..strokeWidth = 1.6);
    canvas.drawLine(Offset(cx - 22, cy - 10), Offset(cx, cy + 2), stroke);
    canvas.drawLine(Offset(cx + 22, cy - 10), Offset(cx, cy + 2), stroke);
    canvas.drawLine(Offset(cx, cy + 2), Offset(cx, cy + 26), stroke);
  }

  @override
  bool shouldRepaint(covariant _VerticalVectorPainter oldDelegate) {
    return oldDelegate.industry != industry ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.isDark != isDark;
  }
}

class _WorkspaceHeroVectorPainter extends CustomPainter {
  final bool isDark;

  const _WorkspaceHeroVectorPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final gridColor = (isDark ? Colors.white : const Color(0xFF64748B)).withValues(alpha: 0.12);
    final gridPaint = Paint()..strokeWidth = 0.8..color = gridColor;
    for (double x = 16; x < w; x += 24) {
      canvas.drawLine(Offset(x, 6), Offset(x, h - 6), gridPaint);
    }
    for (double y = 14; y < h; y += 22) {
      canvas.drawLine(Offset(8, y), Offset(w - 8, y), gridPaint);
    }

    // Center Hub
    final hubRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.34, h * 0.22, w * 0.32, h * 0.56),
      const Radius.circular(12),
    );
    canvas.drawRRect(
      hubRect,
      Paint()..color = isDark ? const Color(0xFF1F2937) : const Color(0xFF18181B),
    );
    // Hub 3-vertical telemetry bars
    const colors = [Color(0xFFC2542D), Color(0xFF0090D8), Color(0xFF7AB443)];
    for (var i = 0; i < 3; i++) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * (0.39 + i * 0.08), h * 0.52, w * 0.06, h * 0.14),
          const Radius.circular(3),
        ),
        Paint()..color = colors[i],
      );
    }

    // Spoke connectors
    void drawNode(Offset hubAnchor, Offset nodeCenter, Color color) {
      final path = Path()
        ..moveTo(hubAnchor.dx, hubAnchor.dy)
        ..quadraticBezierTo(
          (hubAnchor.dx + nodeCenter.dx) / 2,
          nodeCenter.dy,
          nodeCenter.dx,
          nodeCenter.dy,
        );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = color.withValues(alpha: 0.65),
      );
      canvas.drawCircle(
        nodeCenter,
        14,
        Paint()..color = color.withValues(alpha: isDark ? 0.22 : 0.14),
      );
      canvas.drawCircle(
        nodeCenter,
        14,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = color,
      );
      canvas.drawCircle(nodeCenter, 4.5, Paint()..color = color);
    }

    drawNode(Offset(w * 0.34, h * 0.38), Offset(w * 0.13, h * 0.26), colors[0]);
    drawNode(Offset(w * 0.66, h * 0.36), Offset(w * 0.87, h * 0.26), colors[1]);
    drawNode(Offset(w * 0.66, h * 0.64), Offset(w * 0.87, h * 0.74), colors[2]);
    drawNode(Offset(w * 0.34, h * 0.66), Offset(w * 0.13, h * 0.74), const Color(0xFF0F766E));
  }

  @override
  bool shouldRepaint(covariant _WorkspaceHeroVectorPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}
