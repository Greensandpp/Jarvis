import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../jarvis_v3/neon_theme.dart';
import 'architecture_script.dart';

/// Draws the illustrative architecture from eight per-stage progress values
/// (0..1). Purely visual: it shows how work flows, never live status.
class ArchitecturePainter extends CustomPainter {
  ArchitecturePainter({required this.progress, required this.landscape, required Listenable repaint})
      : super(repaint: repaint);

  /// One value per stage, read at paint time.
  final List<double> Function() progress;
  final bool landscape;

  static const _arbiter = NeonColors.gold;
  static const _cyan = NeonColors.cyan;
  static const _bull = Color(0xFF3DFF8F);
  static const _bear = Color(0xFFFF8A5C);

  Offset _user(Size s) => landscape ? Offset(s.width * .06, s.height * .5) : Offset(s.width * .5, s.height * .06);
  Offset _cic(Size s) => landscape ? Offset(s.width * .22, s.height * .5) : Offset(s.width * .5, s.height * .22);
  Offset _arb(Size s) => landscape ? Offset(s.width * .78, s.height * .5) : Offset(s.width * .5, s.height * .80);
  Offset _out(Size s) => landscape ? Offset(s.width * .94, s.height * .5) : Offset(s.width * .5, s.height * .94);

  Offset _agent(Size s, int i) {
    final n = demoAgents.length;
    final t = n == 1 ? .5 : i / (n - 1);
    if (landscape) {
      // A gentle arc in the middle column.
      final y = s.height * (.08 + .84 * t);
      final x = s.width * (.5 + .06 * math.sin(t * math.pi * 2));
      return Offset(x, y);
    }
    // Two-row arc band across the middle.
    final x = s.width * (.08 + .84 * t);
    final y = s.height * (i.isEven ? .46 : .58);
    return Offset(x, y);
  }

  Path _curve(Offset a, Offset b) {
    final mid = Offset.lerp(a, b, .5)!;
    final d = b - a;
    final normal = Offset(-d.dy, d.dx) / (d.distance == 0 ? 1 : d.distance);
    final c = mid + normal * (d.distance * .12);
    return Path()
      ..moveTo(a.dx, a.dy)
      ..quadraticBezierTo(c.dx, c.dy, b.dx, b.dy);
  }

  void _glowPath(Canvas c, Path p, Color color, double t, {double width = 2}) {
    if (t <= 0) return;
    for (final m in p.computeMetrics()) {
      final part = m.extractPath(0, m.length * t.clamp(0.0, 1.0));
      c.drawPath(part, Paint()
        ..color = color.withValues(alpha: .25)
        ..strokeWidth = width * 4
        ..style = PaintingStyle.stroke
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
      c.drawPath(part, Paint()
        ..color = color.withValues(alpha: .9)
        ..strokeWidth = width
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round);
    }
  }

  void _pulse(Canvas c, Path p, double t, Color color) {
    if (t <= 0 || t >= 1) return;
    for (final m in p.computeMetrics()) {
      final tan = m.getTangentForOffset(m.length * t);
      if (tan == null) continue;
      c.drawCircle(tan.position, 7, Paint()
        ..color = color.withValues(alpha: .5)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
      c.drawCircle(tan.position, 3, Paint()..color = Colors.white);
    }
  }

  void _node(Canvas c, Offset at, double r, Color color, double on, String label, {double fontSize = 10}) {
    if (on <= 0) return;
    final a = on.clamp(0.0, 1.0);
    c.drawCircle(at, r * 2.2, Paint()
      ..color = color.withValues(alpha: .22 * a)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r));
    c.drawCircle(at, r, Paint()..color = const Color(0xFF06161B).withValues(alpha: a));
    c.drawCircle(at, r, Paint()
      ..color = color.withValues(alpha: a)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2);
    final tp = TextPainter(
      text: TextSpan(text: label, style: TextStyle(color: Colors.white.withValues(alpha: a), fontSize: fontSize, fontWeight: FontWeight.w700)),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout(maxWidth: math.max(40, r * 4));
    tp.paint(c, at + Offset(-tp.width / 2, r + 3));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress();
    final unit = math.min(size.width, size.height);
    final r = (unit * .045).clamp(8.0, 22.0);
    final user = _user(size), cic = _cic(size), arb = _arb(size), out = _out(size);
    final agents = [for (var i = 0; i < demoAgents.length; i++) _agent(size, i)];

    // Background grid shimmer.
    final grid = Paint()..color = _cyan.withValues(alpha: .05)..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 28) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }

    // 1 User request: user appears, request travels to the core.
    final req = _curve(user, cic);
    _node(canvas, user, r * .8, Colors.white, p[0] * 2, 'USER');
    _glowPath(canvas, req, Colors.white, p[0]);
    _pulse(canvas, req, p[0], Colors.white);

    // 2 CIC receives: the core ignites.
    if (p[1] > 0) {
      final pulse = 1 + .15 * math.sin(p[1] * math.pi * 4);
      _node(canvas, cic, r * 1.4 * pulse, _cyan, p[1] * 2, 'JARVIS · CIC', fontSize: 11);
    }

    // 3 Branching connections draw from the core to every specialist.
    final edges = [for (final a in agents) _curve(cic, a)];
    for (final e in edges) {
      _glowPath(canvas, e, _cyan, p[2], width: 1.4);
    }

    // 4 Specialists appear one by one.
    for (var i = 0; i < agents.length; i++) {
      final on = (p[3] * agents.length - i).clamp(0.0, 1.0);
      final side = demoAgents[i].side;
      final color = p[5] > 0 && side != null ? (side == 'bull' ? _bull : _bear) : _cyan;
      _node(canvas, agents[i], r, color, on, demoAgents[i].code);
    }

    // 5 Task routing: pulses travel out to each specialist.
    for (var i = 0; i < edges.length; i++) {
      final t = (p[4] * 1.4 - i * .045).clamp(0.0, 1.0);
      _pulse(canvas, edges[i], t, _cyan);
    }

    // 6 Debate and rebuttal between the bull and bear sides.
    if (p[5] > 0) {
      final bulls = [for (var i = 0; i < agents.length; i++) if (demoAgents[i].side == 'bull') i];
      final bears = [for (var i = 0; i < agents.length; i++) if (demoAgents[i].side == 'bear') i];
      for (final b in bulls) {
        for (final s in bears) {
          final arc = _curve(agents[b], agents[s]);
          _glowPath(canvas, arc, _bull.withValues(alpha: .6), math.min(1, p[5] * 2), width: 1);
          // First half: argument (bull -> bear); second half: rebuttal back.
          if (p[5] < .5) {
            _pulse(canvas, arc, p[5] * 2, _bull);
          } else {
            _pulse(canvas, arc, 1 - (p[5] - .5) * 2, _bear);
          }
        }
      }
    }

    // 7 Neutral arbiter: every specialist reports in; the arbiter lights.
    for (final a in agents) {
      _glowPath(canvas, _curve(a, arb), _arbiter.withValues(alpha: .7), p[6], width: 1);
    }
    _node(canvas, arb, r * 1.2, _arbiter, p[6] * 2, 'NEUTRAL ARBITER');

    // 8 Output.
    final last = _curve(arb, out);
    _glowPath(canvas, last, _arbiter, p[7]);
    if (p[7] > 0) {
      final a = p[7].clamp(0.0, 1.0);
      final rect = RRect.fromRectAndRadius(Rect.fromCenter(center: out, width: r * 5, height: r * 1.8), const Radius.circular(10));
      canvas.drawRRect(rect, Paint()
        ..color = _arbiter.withValues(alpha: .25 * a)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
      canvas.drawRRect(rect, Paint()..color = const Color(0xFF1A1405).withValues(alpha: a));
      canvas.drawRRect(rect, Paint()
        ..color = _arbiter.withValues(alpha: a)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5);
      final tp = TextPainter(
        text: TextSpan(text: 'OUTPUT', style: TextStyle(color: Colors.white.withValues(alpha: a), fontSize: 11, fontWeight: FontWeight.w800)),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      tp.paint(canvas, out - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(ArchitecturePainter old) => old.landscape != landscape;
}
