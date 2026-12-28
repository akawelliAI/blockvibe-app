// BlockVibe — a glossy neon block-puzzle game (Block Blast style).
// Single file, zero dependencies: only Flutter Material + Dart core libraries.
//
// Run:  flutter create blockvibe && replace lib/main.dart with this file && flutter run

import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Constants, palette & helpers
// ─────────────────────────────────────────────────────────────────────────────

const int kN = 8;
const double kBoardPad = 8;

const Color kNavy = Color(0xFF0F172A);
const Color kIndigo = Color(0xFF1E1B4B);
const Color kGold = Color(0xFFFFC83D);

/// Electric Cyan, Neon Coral, Emerald Green, Amber Gold, Vivid Violet, Hot Pink
const List<Color> kColors = [
  Color(0xFF22D3EE),
  Color(0xFFFF5A6E),
  Color(0xFF10D98B),
  Color(0xFFFFB81C),
  Color(0xFF8B5CF6),
  Color(0xFFFF4DA6),
];

/// Multiply the alpha of [c] by [o].
Color al(Color c, double o) {
  final int a = (c.alpha * o).round();
  return c.withAlpha(a < 0 ? 0 : (a > 255 ? 255 : a));
}

/// Lighten / darken a colour by [amt] (-1..1) in HSL lightness.
Color shade(Color c, double amt) {
  final HSLColor h = HSLColor.fromColor(c);
  final double l = math.min(1.0, math.max(0.0, h.lightness + amt));
  return h.withLightness(l).toColor();
}

TextStyle arcade(double size,
    {Color color = Colors.white, double spacing = 1.2, bool glow = true}) {
  return TextStyle(
    fontSize: size,
    fontWeight: FontWeight.w900,
    letterSpacing: spacing,
    color: color,
    height: 1.05,
    shadows: glow
        ? [
            Shadow(
                color: al(Colors.black, 0.45),
                offset: const Offset(0, 2),
                blurRadius: 4),
          ]
        : null,
  );
}

/// App-wide (in-memory) settings. High score lives for the app session.
class AppSettings {
  static final ValueNotifier<int> highScore = ValueNotifier<int>(0);
  static final ValueNotifier<bool> soundOn = ValueNotifier<bool>(true);
}

/// Sound + haptic feedback using only built-in platform services.
class Fx {
  static bool get on => AppSettings.soundOn.value;

  static void tap() {
    if (!on) return;
    HapticFeedback.selectionClick();
    SystemSound.play(SystemSoundType.click);
  }

  static void place() {
    if (!on) return;
    HapticFeedback.lightImpact();
    SystemSound.play(SystemSoundType.click);
  }

  static void clear(int lines) {
    if (!on) return;
    if (lines >= 3) {
      HapticFeedback.heavyImpact();
    } else {
      HapticFeedback.mediumImpact();
    }
    SystemSound.play(SystemSoundType.click);
  }

  static void over() {
    if (!on) return;
    HapticFeedback.heavyImpact();
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Shapes
// ─────────────────────────────────────────────────────────────────────────────

class BlockShape {
  final List<List<int>> cells; // [row, col]
  final int w;
  final int h;
  const BlockShape._(this.cells, this.w, this.h);

  factory BlockShape.parse(List<String> rows) {
    final List<List<int>> cells = <List<int>>[];
    int w = 0;
    for (int r = 0; r < rows.length; r++) {
      w = math.max(w, rows[r].length);
      for (int c = 0; c < rows[r].length; c++) {
        if (rows[r][c] == '#') cells.add(<int>[r, c]);
      }
    }
    return BlockShape._(cells, w, rows.length);
  }
}

const List<List<String>> _rawShapes = [
  // singles & dominoes
  ['#'],
  ['##'],
  ['#', '#'],
  // lines
  ['###'],
  ['#', '#', '#'],
  ['####'],
  ['#', '#', '#', '#'],
  ['#####'],
  ['#', '#', '#', '#', '#'],
  // squares / rectangles
  ['##', '##'],
  ['###', '###', '###'],
  ['##', '##', '##'],
  ['###', '###'],
  // small corners
  ['#.', '##'],
  ['.#', '##'],
  ['##', '#.'],
  ['##', '.#'],
  // big corners
  ['#..', '#..', '###'],
  ['..#', '..#', '###'],
  ['###', '#..', '#..'],
  ['###', '..#', '..#'],
  // L shapes
  ['#.', '#.', '##'],
  ['.#', '.#', '##'],
  ['##', '#.', '#.'],
  ['##', '.#', '.#'],
  ['###', '#..'],
  ['###', '..#'],
  ['#..', '###'],
  ['..#', '###'],
  // T shapes
  ['###', '.#.'],
  ['.#.', '###'],
  ['#.', '##', '#.'],
  ['.#', '##', '.#'],
  // S / Z shapes
  ['.##', '##.'],
  ['##.', '.##'],
  ['#.', '##', '.#'],
  ['.#', '##', '#.'],
];

final List<BlockShape> kShapes =
    _rawShapes.map((List<String> r) => BlockShape.parse(r)).toList();

class Piece {
  final BlockShape shape;
  final int color;
  const Piece(this.shape, this.color);
}

class _Lines {
  final List<int> rows;
  final List<int> cols;
  const _Lines(this.rows, this.cols);
}

class _Msg {
  final int id;
  final String title;
  final String sub;
  final Color color;
  const _Msg(this.id, this.title, this.sub, this.color);
}

class _BoardMetrics {
  final Offset origin; // global top-left of cell (0,0)
  final double cs; // cell size
  const _BoardMetrics(this.origin, this.cs);
}

// ─────────────────────────────────────────────────────────────────────────────
// Block rendering (glossy 3D look)
// ─────────────────────────────────────────────────────────────────────────────

void drawBlock(Canvas canvas, Rect rect, Color color, {double alpha = 1.0}) {
  final double r = rect.width * 0.24;
  final RRect rr = RRect.fromRectAndRadius(rect, Radius.circular(r));

  // drop shadow
  canvas.drawRRect(
    rr.shift(Offset(0, rect.height * 0.07)),
    Paint()..color = al(Colors.black, 0.32 * alpha),
  );

  // outer bevel body
  canvas.drawRRect(
    rr,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [al(shade(color, 0.12), alpha), al(shade(color, -0.22), alpha)],
      ).createShader(rect),
  );

  // inner face
  final Rect inner = rect.deflate(rect.width * 0.09);
  final RRect irr = RRect.fromRectAndRadius(inner, Radius.circular(r * 0.75));
  canvas.drawRRect(
    irr,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          al(shade(color, 0.14), alpha),
          al(color, alpha),
          al(shade(color, -0.08), alpha),
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(inner),
  );

  // top gloss
  final Rect gloss = Rect.fromLTWH(
    inner.left + inner.width * 0.07,
    inner.top + inner.height * 0.06,
    inner.width * 0.86,
    inner.height * 0.40,
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(gloss, Radius.circular(r * 0.6)),
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          al(Colors.white, 0.55 * alpha),
          al(Colors.white, 0.06 * alpha),
        ],
      ).createShader(gloss),
  );

  // specular dot
  canvas.drawCircle(
    Offset(inner.left + inner.width * 0.2, inner.top + inner.height * 0.2),
    math.max(1.0, inner.width * 0.055),
    Paint()..color = al(Colors.white, 0.85 * alpha),
  );

  // thin rim light
  canvas.drawRRect(
    rr,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = al(Colors.white, 0.2 * alpha),
  );
}

Rect _scaledRect(Rect r, double s) =>
    Rect.fromCenter(center: r.center, width: r.width * s, height: r.height * s);

class PiecePainter extends CustomPainter {
  final BlockShape shape;
  final Color color;
  final double cs;
  const PiecePainter(this.shape, this.color, this.cs);

  @override
  void paint(Canvas canvas, Size size) {
    for (final List<int> cell in shape.cells) {
      final Rect rect =
          Rect.fromLTWH(cell[1] * cs, cell[0] * cs, cs, cs).deflate(cs * 0.04);
      drawBlock(canvas, rect, color);
    }
  }

  @override
  bool shouldRepaint(covariant PiecePainter old) =>
      old.shape != shape || old.color != color || old.cs != cs;
}

class BlockTilePainter extends CustomPainter {
  final Color color;
  const BlockTilePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    drawBlock(canvas, (Offset.zero & size).deflate(size.width * 0.04), color);
  }

  @override
  bool shouldRepaint(covariant BlockTilePainter old) => old.color != color;
}

class CrownPainter extends CustomPainter {
  const CrownPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Path path = Path()
      ..moveTo(w * 0.08, h * 0.82)
      ..lineTo(w * 0.02, h * 0.28)
      ..lineTo(w * 0.27, h * 0.52)
      ..lineTo(w * 0.5, h * 0.10)
      ..lineTo(w * 0.73, h * 0.52)
      ..lineTo(w * 0.98, h * 0.28)
      ..lineTo(w * 0.92, h * 0.82)
      ..close();
    final Rect bounds = Offset.zero & size;
    canvas.drawPath(
      path.shift(Offset(0, h * 0.04)),
      Paint()..color = al(Colors.black, 0.35),
    );
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFE680), Color(0xFFF5A00B)],
        ).createShader(bounds),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, w * 0.045)
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFFB45309),
    );
    final RRect band = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.08, h * 0.80, w * 0.84, h * 0.14),
      Radius.circular(h * 0.06),
    );
    canvas.drawRRect(
      band,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFD24D), Color(0xFFD97706)],
        ).createShader(bounds),
    );
    final Paint jewel = Paint()..color = const Color(0xFFFFF7D6);
    final double jr = w * 0.07;
    canvas.drawCircle(Offset(w * 0.02, h * 0.28), jr, jewel);
    canvas.drawCircle(Offset(w * 0.5, h * 0.10), jr, jewel);
    canvas.drawCircle(Offset(w * 0.98, h * 0.28), jr, jewel);
    canvas.drawCircle(
        Offset(w * 0.5, h * 0.62), w * 0.06, Paint()..color = const Color(0xFFFF4D6D));
  }

  @override
  bool shouldRepaint(covariant CrownPainter old) => false;
}

// ─────────────────────────────────────────────────────────────────────────────
// Board painter
// ─────────────────────────────────────────────────────────────────────────────

class BoardPainter extends CustomPainter {
  final List<List<int>> board;
  final Set<int> ghost;
  final int ghostColor;
  final Set<int> preview;
  final Set<int> clearing;
  final Set<int> pop;
  final Animation<double> clearAnim;
  final Animation<double> popAnim;

  BoardPainter({
    required this.board,
    required this.ghost,
    required this.ghostColor,
    required this.preview,
    required this.clearing,
    required this.pop,
    required this.clearAnim,
    required this.popAnim,
  }) : super(repaint: Listenable.merge(<Listenable>[clearAnim, popAnim]));

  Rect _cell(double cs, int r, int c) =>
      Rect.fromLTWH(kBoardPad + c * cs, kBoardPad + r * cs, cs, cs);

  @override
  void paint(Canvas canvas, Size size) {
    final double cs = (size.width - 2 * kBoardPad) / kN;
    final Rect full = Offset.zero & size;
    final RRect panel = RRect.fromRectAndRadius(full, const Radius.circular(22));

    // panel shadow, body & border
    canvas.drawRRect(
      panel.shift(const Offset(0, 6)),
      Paint()
        ..color = al(Colors.black, 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );
    canvas.drawRRect(
      panel,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1C2352), Color(0xFF111638)],
        ).createShader(full),
    );
    canvas.drawRRect(
      panel,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = al(Colors.white, 0.14),
    );

    // empty cells
    final Paint emptyFill = Paint()..color = const Color(0xFF0B1033);
    final Paint emptyLine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = al(Colors.white, 0.06);
    for (int r = 0; r < kN; r++) {
      for (int c = 0; c < kN; c++) {
        final RRect rr = RRect.fromRectAndRadius(
          _cell(cs, r, c).deflate(cs * 0.04),
          Radius.circular(cs * 0.22),
        );
        canvas.drawRRect(rr, emptyFill);
        canvas.drawRRect(rr, emptyLine);
      }
    }

    // placed blocks
    final double popT = popAnim.value;
    for (int r = 0; r < kN; r++) {
      for (int c = 0; c < kN; c++) {
        final int v = board[r][c];
        if (v < 0) continue;
        final int idx = r * kN + c;
        if (clearing.contains(idx)) continue;
        double scale = 1.0;
        if (pop.contains(idx)) {
          scale = 1.0 + 0.2 * (1 - Curves.easeOut.transform(popT));
        }
        final Rect rect = _cell(cs, r, c).deflate(cs * 0.04);
        drawBlock(canvas, _scaledRect(rect, scale), kColors[v]);
      }
    }

    // lines that would complete
    if (preview.isNotEmpty) {
      for (final int idx in preview) {
        final int r = idx ~/ kN;
        final int c = idx % kN;
        if (board[r][c] < 0 || clearing.contains(idx)) continue;
        final Rect rect = _cell(cs, r, c).deflate(cs * 0.04);
        final RRect rr =
            RRect.fromRectAndRadius(rect, Radius.circular(cs * 0.24));
        canvas.drawRRect(rr, Paint()..color = al(Colors.white, 0.28));
        canvas.drawRRect(
          rr,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = al(Colors.white, 0.9),
        );
      }
    }

    // ghost preview
    if (ghost.isNotEmpty) {
      final Color gc = kColors[ghostColor];
      for (final int idx in ghost) {
        final int r = idx ~/ kN;
        final int c = idx % kN;
        final Rect rect = _cell(cs, r, c).deflate(cs * 0.04);
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect.inflate(2), Radius.circular(cs * 0.28)),
          Paint()
            ..color = al(gc, 0.35)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
        );
        drawBlock(canvas, rect, gc, alpha: 0.55);
      }
    }

    // clearing animation
    if (clearing.isNotEmpty) {
      final double t = clearAnim.value;
      for (final int idx in clearing) {
        final int r = idx ~/ kN;
        final int c = idx % kN;
        final int v = board[r][c];
        if (v < 0) continue;
        final Color color = kColors[v];
        final Rect base = _cell(cs, r, c).deflate(cs * 0.04);
        final double scale = t < 0.25
            ? 1.0 + 0.15 * (t / 0.25)
            : math.max(0.0, 1.0 - math.pow((t - 0.25) / 0.75, 2).toDouble()) *
                1.15;
        if (scale > 0.03) {
          final Rect sr = _scaledRect(base, scale);
          drawBlock(canvas, sr, color);
          final double flash =
              t < 0.2 ? t / 0.2 : math.max(0.0, 1.0 - (t - 0.2) / 0.4);
          if (flash > 0) {
            canvas.drawRRect(
              RRect.fromRectAndRadius(sr, Radius.circular(sr.width * 0.24)),
              Paint()..color = al(Colors.white, 0.85 * flash),
            );
          }
        }
        // sparkle particles
        if (t > 0.12) {
          final double pt = (t - 0.12) / 0.88;
          final math.Random rnd = math.Random(idx * 31 + 7);
          for (int k = 0; k < 5; k++) {
            final double ang = rnd.nextDouble() * math.pi * 2;
            final double dist =
                (0.5 + rnd.nextDouble() * 1.3) * cs * Curves.easeOut.transform(pt);
            final Offset p = base.center + Offset(math.cos(ang), math.sin(ang)) * dist;
            canvas.drawCircle(
              p,
              cs * 0.11 * (1 - pt) + 0.5,
              Paint()..color = al(shade(color, 0.25), 1 - pt),
            );
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant BoardPainter old) => true;
}

// ─────────────────────────────────────────────────────────────────────────────
// Floating background blocks (menu)
// ─────────────────────────────────────────────────────────────────────────────

class _FloatSpec {
  final double x;
  final double size;
  final double phase;
  final int speed;
  final int spin;
  final double dir;
  final double angle;
  final int color;
  final double alpha;
  const _FloatSpec(this.x, this.size, this.phase, this.speed, this.spin,
      this.dir, this.angle, this.color, this.alpha);
}

final List<_FloatSpec> _floatSpecs = List<_FloatSpec>.generate(18, (int i) {
  final math.Random r = math.Random(i * 97 + 13);
  return _FloatSpec(
    r.nextDouble(),
    22 + r.nextDouble() * 30,
    r.nextDouble(),
    1 + r.nextInt(2),
    1 + r.nextInt(2),
    r.nextBool() ? 1.0 : -1.0,
    r.nextDouble() * math.pi * 2,
    r.nextInt(kColors.length),
    0.22 + r.nextDouble() * 0.2,
  );
});

class FloatingBlocksPainter extends CustomPainter {
  final Animation<double> anim;
  FloatingBlocksPainter(this.anim) : super(repaint: anim);

  @override
  void paint(Canvas canvas, Size size) {
    final double t = anim.value;
    for (final _FloatSpec s in _floatSpecs) {
      final double yf = (s.phase + t * s.speed) % 1.0;
      final double y = size.height + s.size - yf * (size.height + s.size * 2);
      final double x = s.x * size.width +
          math.sin((t * s.speed + s.phase) * 2 * math.pi) * 14;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(s.angle + t * 2 * math.pi * s.spin * s.dir);
      drawBlock(
        canvas,
        Rect.fromCenter(center: Offset.zero, width: s.size, height: s.size),
        kColors[s.color],
        alpha: s.alpha,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant FloatingBlocksPainter old) => false;
}

// ─────────────────────────────────────────────────────────────────────────────
// Reusable UI widgets
// ─────────────────────────────────────────────────────────────────────────────

class Backdrop extends StatelessWidget {
  final Widget child;
  const Backdrop({super.key, required this.child});

  Widget _glow(Color c, double size) => IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [al(c, 0.20), al(c, 0.0)]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [kNavy, kIndigo],
              ),
            ),
          ),
        ),
        Positioned(top: -140, left: -120, child: _glow(kColors[0], 380)),
        Positioned(bottom: -160, right: -140, child: _glow(kColors[4], 420)),
        Positioned(
            top: 260, right: -200, child: _glow(kColors[5], 320)),
        Positioned.fill(child: child),
      ],
    );
  }
}

class GlassPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  const GlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.radius = 28,
  });

  @override
  Widget build(BuildContext context) {
    final BorderRadius br = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: br,
        boxShadow: [
          BoxShadow(
              color: al(Colors.black, 0.45),
              blurRadius: 30,
              offset: const Offset(0, 12)),
        ],
      ),
      child: ClipRRect(
        borderRadius: br,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sig
