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
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: br,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  al(const Color(0xFF4F46E5), 0.38),
                  al(const Color(0xFF0F172A), 0.82),
                ],
              ),
              border: Border.all(color: al(Colors.white, 0.22), width: 1.2),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class PressScale extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final double pressedScale;
  const PressScale({
    super.key,
    required this.child,
    required this.onTap,
    this.pressedScale = 0.94,
  });

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: () {
        Fx.tap();
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _down ? widget.pressedScale : 1.0,
        duration: const Duration(milliseconds: 90),
        child: widget.child,
      ),
    );
  }
}

class GlossyButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final List<Color> colors;
  final VoidCallback onTap;
  final double height;
  final double fontSize;
  final bool pulse;
  const GlossyButton({
    super.key,
    required this.label,
    required this.colors,
    required this.onTap,
    this.icon,
    this.height = 56,
    this.fontSize = 19,
    this.pulse = false,
  });

  @override
  State<GlossyButton> createState() => _GlossyButtonState();
}

class _GlossyButtonState extends State<GlossyButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void initState() {
    super.initState();
    if (widget.pulse) _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double h = widget.height;
    return PressScale(
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: _c,
        builder: (BuildContext context, Widget? _) {
          final double p =
              widget.pulse ? Curves.easeInOut.transform(_c.value) : 0.0;
          return Transform.scale(
            scale: 1.0 + 0.03 * p,
            child: Container(
              height: h,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(h * 0.42),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: widget.colors,
                ),
                border: Border.all(color: al(Colors.white, 0.4), width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: al(widget.colors.first, 0.45 + 0.30 * p),
                    blurRadius: 16 + 16 * p,
                    spreadRadius: 1 + 3 * p,
                    offset: const Offset(0, 4),
                  ),
                  BoxShadow(
                    color: al(Colors.black, 0.35),
                    blurRadius: 6,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  Positioned(
                    left: 14,
                    right: 14,
                    top: 4,
                    height: h * 0.40,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(h),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            al(Colors.white, 0.55),
                            al(Colors.white, 0.04),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.icon != null) ...[
                          Icon(widget.icon,
                              color: Colors.white, size: widget.fontSize * 1.35),
                          const SizedBox(width: 8),
                        ],
                        Text(widget.label,
                            style: arcade(widget.fontSize, spacing: 2)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class GlassPillButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color accent;
  final VoidCallback onTap;
  const GlassPillButton({
    super.key,
    required this.icon,
    required this.label,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return PressScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [al(Colors.white, 0.16), al(Colors.white, 0.05)],
          ),
          border: Border.all(color: al(accent, 0.7), width: 1.4),
          boxShadow: [
            BoxShadow(color: al(accent, 0.22), blurRadius: 12),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: accent, size: 22),
            const SizedBox(width: 8),
            Text(label, style: arcade(13.5, spacing: 1.2)),
          ],
        ),
      ),
    );
  }
}

class GlassIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final double size;
  const GlassIconButton(
      {super.key, required this.icon, required this.onTap, this.size = 46});

  @override
  Widget build(BuildContext context) {
    return PressScale(
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.34),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [al(Colors.white, 0.22), al(Colors.white, 0.06)],
          ),
          border: Border.all(color: al(Colors.white, 0.32), width: 1.3),
          boxShadow: [
            BoxShadow(
                color: al(Colors.black, 0.35),
                blurRadius: 8,
                offset: const Offset(0, 4)),
          ],
        ),
        child: Icon(icon, color: Colors.white, size: size * 0.55),
      ),
    );
  }
}

class OverlayShell extends StatelessWidget {
  final Widget child;
  const OverlayShell({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0.0, end: 1.0),
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
        builder: (BuildContext context, double v, Widget? c) {
          return Container(
            color: al(const Color(0xFF050816), 0.62 * v),
            alignment: Alignment.center,
            child: Opacity(
              opacity: v,
              child: Transform.scale(scale: 0.86 + 0.14 * v, child: c),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: SingleChildScrollView(child: child),
          ),
        ),
      ),
    );
  }
}

class PauseOverlay extends StatelessWidget {
  final VoidCallback onResume;
  final VoidCallback onRestart;
  final VoidCallback onMenu;
  const PauseOverlay({
    super.key,
    required this.onResume,
    required this.onRestart,
    required this.onMenu,
  });

  @override
  Widget build(BuildContext context) {
    return OverlayShell(
      child: GlassPanel(
        padding: const EdgeInsets.fromLTRB(24, 26, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('PAUSED', style: arcade(34, spacing: 4)),
            const SizedBox(height: 4),
            Text('Take a breath', style: arcade(13, color: al(Colors.white, 0.6), glow: false)),
            const SizedBox(height: 22),
            GlossyButton(
              label: 'RESUME',
              icon: Icons.play_arrow_rounded,
              colors: const [Color(0xFF34E8B0), Color(0xFF0E9F8E)],
              onTap: onResume,
            ),
            const SizedBox(height: 12),
            GlossyButton(
              label: 'RESTART',
              icon: Icons.replay_rounded,
              colors: const [Color(0xFFFFD25A), Color(0xFFF59E0B)],
              onTap: onRestart,
            ),
            const SizedBox(height: 12),
            GlossyButton(
              label: 'MAIN MENU',
              icon: Icons.home_rounded,
              colors: const [Color(0xFFA78BFA), Color(0xFF6D28D9)],
              onTap: onMenu,
            ),
          ],
        ),
      ),
    );
  }
}

class GameOverOverlay extends StatelessWidget {
  final int score;
  final int best;
  final bool newBest;
  final VoidCallback onReplay;
  final VoidCallback onMenu;
  const GameOverOverlay({
    super.key,
    required this.score,
    required this.best,
    required this.newBest,
    required this.onReplay,
    required this.onMenu,
  });

  @override
  Widget build(BuildContext context) {
    return OverlayShell(
      child: GlassPanel(
        padding: const EdgeInsets.fromLTRB(24, 26, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('GAME OVER',
                style: arcade(34, color: kColors[1], spacing: 3)),
            const SizedBox(height: 16),
            Text('FINAL SCORE',
                style: arcade(12, color: al(Colors.white, 0.6), spacing: 3, glow: false)),
            const SizedBox(height: 2),
            TweenAnimationBuilder<int>(
              tween: IntTween(begin: 0, end: score),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOut,
              builder: (BuildContext c, int v, Widget? _) =>
                  Text('$v', style: arcade(58, spacing: 1)),
            ),
            const SizedBox(height: 10),
            if (newBest)
              const _NewBestBadge()
            else
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(
                      width: 22, height: 20, child: CustomPaint(painter: CrownPainter())),
                  const SizedBox(width: 8),
                  Text('BEST  $best', style: arcade(16, color: kGold)),
                ],
              ),
            const SizedBox(height: 22),
            GlossyButton(
              label: 'PLAY AGAIN',
              icon: Icons.replay_rounded,
              colors: const [Color(0xFF34E8B0), Color(0xFF0E9F8E)],
              pulse: true,
              onTap: onReplay,
            ),
            const SizedBox(height: 12),
            GlossyButton(
              label: 'MAIN MENU',
              icon: Icons.home_rounded,
              colors: const [Color(0xFFA78BFA), Color(0xFF6D28D9)],
              height: 48,
              fontSize: 16,
              onTap: onMenu,
            ),
          ],
        ),
      ),
    );
  }
}

class _NewBestBadge extends StatelessWidget {
  const _NewBestBadge();

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 900),
      curve: Curves.elasticOut,
      builder: (BuildContext context, double v, Widget? c) =>
          Transform.scale(scale: v, child: c),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30),
          gradient: const LinearGradient(
            colors: [Color(0xFFFFE680), Color(0xFFF59E0B)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          border: Border.all(color: Colors.white70, width: 1.5),
          boxShadow: [
            BoxShadow(color: al(kGold, 0.6), blurRadius: 18, spreadRadius: 1),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
                width: 24, height: 22, child: CustomPaint(painter: CrownPainter())),
            const SizedBox(width: 8),
            Text('NEW BEST!',
                style: arcade(18, color: const Color(0xFF5B3200), spacing: 2, glow: false)),
          ],
        ),
      ),
    );
  }
}

class FloatingMessage extends StatefulWidget {
  final String title;
  final String sub;
  final Color color;
  final VoidCallback onDone;
  const FloatingMessage({
    super.key,
    required this.title,
    required this.sub,
    required this.color,
    required this.onDone,
  });

  @override
  State<FloatingMessage> createState() => _FloatingMessageState();
}

class _FloatingMessageState extends State<FloatingMessage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(() {
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (BuildContext context, Widget? _) {
        final double t = _c.value;
        double scale;
        if (t < 0.18) {
          scale = 0.3 + 0.95 * Curves.easeOut.transform(t / 0.18);
        } else if (t < 0.3) {
          scale = 1.25 - 0.25 * ((t - 0.18) / 0.12);
        } else {
          scale = 1.0;
        }
        final double opacity = t < 0.7 ? 1.0 : math.max(0.0, 1.0 - (t - 0.7) / 0.3);
        final double dy = -90 * Curves.easeOut.transform(t);
        return Transform.translate(
          offset: Offset(0, dy),
          child: Transform.scale(
            scale: scale,
            child: Opacity(
              opacity: opacity,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Stack(
                        alignment: Alignment.center,
                        children: [
                          Text(
                            widget.title,
                            style: TextStyle(
                              fontSize: 40,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.5,
                              foreground: Paint()
                                ..style = PaintingStyle.stroke
                                ..strokeWidth = 8
                                ..strokeJoin = StrokeJoin.round
                                ..color = kNavy,
                            ),
                          ),
                          Text(
                            widget.title,
                            style: TextStyle(
                              fontSize: 40,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.5,
                              color: widget.color,
                              shadows: [
                                Shadow(color: al(widget.color, 0.85), blurRadius: 20),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Stack(
                        alignment: Alignment.center,
                        children: [
                          Text(
                            widget.sub,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1,
                              foreground: Paint()
                                ..style = PaintingStyle.stroke
                                ..strokeWidth = 6
                                ..strokeJoin = StrokeJoin.round
                                ..color = kNavy,
                            ),
                          ),
                          Text(
                            widget.sub,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

Future<void> showHowToPlay(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierColor: al(const Color(0xFF050816), 0.7),
    builder: (BuildContext ctx) {
      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: GlassPanel(
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('HOW TO PLAY', style: arcade(26, spacing: 3)),
                  const SizedBox(height: 18),
                  const _HowRow(
                    icon: Icons.touch_app_rounded,
                    color: Color(0xFF22D3EE),
                    title: 'Drag & drop',
                    text: 'Drag a piece from the dock onto the 8×8 board. A glowing ghost shows where it will land.',
                  ),
                  const _HowRow(
                    icon: Icons.view_week_rounded,
                    color: Color(0xFF10D98B),
                    title: 'Clear lines',
                    text: 'Fill a complete row or column to make it vanish. Clear several at once for big points.',
                  ),
                  const _HowRow(
                    icon: Icons.bolt_rounded,
                    color: Color(0xFFFFB81C),
                    title: 'Build combos',
                    text: 'Clear lines on consecutive turns to build a streak and multiply your bonus.',
                  ),
                  const _HowRow(
                    icon: Icons.block_rounded,
                    color: Color(0xFFFF5A6E),
                    title: 'Stay alive',
                    text: 'Pieces cannot be rotated. When none of the three pieces fit, the game is over.',
                  ),
                  const SizedBox(height: 14),
                  GlossyButton(
                    label: 'GOT IT!',
                    colors: const [Color(0xFF34E8B0), Color(0xFF0E9F8E)],
                    height: 50,
                    onTap: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _HowRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String text;
  const _HowRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [shade(color, 0.1), shade(color, -0.15)],
              ),
              boxShadow: [BoxShadow(color: al(color, 0.5), blurRadius: 10)],
              border: Border.all(color: al(Colors.white, 0.35)),
            ),
            child: Icon(icon, color: Colors.white, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: arcade(15, color: color, glow: false)),
                const SizedBox(height: 3),
                Text(
                  text,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.3,
                    fontWeight: FontWeight.w500,
                    color: al(Colors.white, 0.82),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// App & Menu
// ─────────────────────────────────────────────────────────────────────────────

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
  ));
  runApp(const BlockVibeApp());
}

class BlockVibeApp extends StatelessWidget {
  const BlockVibeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BlockVibe',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: kNavy,
        colorScheme: const ColorScheme.dark(primary: Color(0xFF22D3EE)),
      ),
      home: const MenuScreen(),
    );
  }
}

class MenuScreen extends StatefulWidget {
  const MenuScreen({super.key});

  @override
  State<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends State<MenuScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  )..repeat();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _play() {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (BuildContext c, Animation<double> a, Animation<double> s) =>
            const GameScreen(),
        transitionsBuilder: (BuildContext c, Animation<double> a,
                Animation<double> s, Widget child) =>
            FadeTransition(opacity: a, child: child),
      ),
    );
  }

  Widget _logoRow(String word, double tile, int offset) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (BuildContext context, Widget? _) {
        final double phase = _ctrl.value * 2 * math.pi * 12;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List<Widget>.generate(word.length, (int i) {
            final double dy = math.sin(phase + (i + offset) * 0.7) * 5;
            return Transform.translate(
              offset: Offset(0, dy),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2.5),
                child: SizedBox(
                  width: tile,
                  height: tile,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: BlockTilePainter(
                              kColors[(i + offset) % kColors.length]),
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.only(bottom: tile * 0.04),
                        child: Text(
                          word[i],
                          style: TextStyle(
                            fontSize: tile * 0.56,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                            shadows: [
                              Shadow(
                                  color: al(Colors.black, 0.45),
                                  offset: const Offset(0, 2),
                                  blurRadius: 3),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    final double tile = math.min(60.0, (w - 40) / 5.4);
    final double btnW = math.min(300.0, w * 0.78);

    return Scaffold(
      backgroundColor: kNavy,
      body: Backdrop(
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: FloatingBlocksPainter(_ctrl)),
              ),
            ),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _logoRow('BLOCK', tile, 0),
                      const SizedBox(height: 6),
                      _logoRow('VIBE', tile, 5),
                      const SizedBox(height: 16),
                      Text('DROP  •  FILL  •  CLEAR',
                          style: arcade(13, color: al(Colors.white, 0.65), spacing: 4, glow: false)),
                      const SizedBox(height: 34),
                      GlassPanel(
                        radius: 24,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 26, vertical: 14),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedBuilder(
                              animation: _ctrl,
                              builder: (BuildContext c, Widget? _) {
                                final double dy =
                                    math.sin(_ctrl.value * 2 * math.pi * 12) * 2.5;
                                return Transform.translate(
                                  offset: Offset(0, dy),
                                  child: const SizedBox(
                                    width: 40,
                                    height: 36,
                                    child: CustomPaint(painter: CrownPainter()),
                                  ),
                                );
                              },
                            ),
                            const SizedBox(width: 16),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('HIGH SCORE',
                                    style: arcade(11,
                                        color: kGold, spacing: 2.5, glow: false)),
                                ValueListenableBuilder<int>(
                                  valueListenable: AppSettings.highScore,
                                  builder: (BuildContext c, int v, Widget? _) =>
                                      Text('$v', style: arcade(32)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 30),
                      SizedBox(
                        width: btnW,
                        child: GlossyButton(
                          label: 'PLAY',
                          icon: Icons.play_arrow_rounded,
                          colors: const [Color(0xFF34E8B0), Color(0xFF0E9F8E)],
                          height: 70,
                          fontSize: 30,
                          pulse: true,
                          onTap: _play,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          GlassPillButton(
                            icon: Icons.help_outline_rounded,
                            label: 'HOW TO PLAY',
                            accent: kColors[0],
                            onTap: () => showHowToPlay(context),
                          ),
                          ValueListenableBuilder<bool>(
                            valueListenable: AppSettings.soundOn,
                            builder: (BuildContext c, bool on, Widget? _) {
                              return GlassPillButton(
                                icon: on
                                    ? Icons.volume_up_rounded
                                    : Icons.volume_off_rounded,
                                label: on ? 'SOUND ON' : 'SOUND OFF',
                                accent: on ? kColors[2] : const Color(0xFF94A3B8),
                                onTap: () {
                                  AppSettings.soundOn.value = !on;
                                  if (!on) Fx.tap();
                                },
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Game screen
// ─────────────────────────────────────────────────────────────────────────────

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with TickerProviderStateMixin {
  final math.Random _rng = math.Random();

  late List<List<int>> _board;
  late List<Piece?> _dock;
  int _score = 0;
  int _streak = 0;
  int _bestAtStart = 0;
  int _gen = 0;
  int _msgId = 0;

  bool _paused = false;
  bool _gameOver = false;
  bool _showGameOver = false;
  bool _newBest = false;
  bool _locked = false;

  int? _dragIndex;
  int? _dragPointer;
  Offset _dragPos = Offset.zero;
  int? _ghostRow;
  int? _ghostCol;
  Set<int> _ghostCells = <int>{};
  Set<int> _preview = <int>{};
  Set<int> _clearing = <int>{};
  Set<int> _pop = <int>{};
  final List<_Msg> _msgs = <_Msg>[];

  final GlobalKey _boardKey = GlobalKey();
  final GlobalKey _stackKey = GlobalKey();
  final List<GlobalKey> _slotKeys =
      List<GlobalKey>.generate(3, (_) => GlobalKey());

  late final AnimationController _clearCtrl;
  late final AnimationController _popCtrl;
  late final AnimationController _dockCtrl;
  late final Animation<double> _dockAnim;

  @override
  void initState() {
    super.initState();
    _clearCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 540));
    _popCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 260), value: 1.0);
    _dockCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 750));
    _dockAnim = CurvedAnimation(parent: _dockCtrl, curve: Curves.elasticOut);
    _resetState();
  }

  @override
  void dispose() {
    _clearCtrl.dispose();
    _popCtrl.dispose();
    _dockCtrl.dispose();
    super.dispose();
  }

  // ── State management ──────────────────────────────────────────────────────

  void _resetState() {
    _gen++;
    _board = List<List<int>>.generate(kN, (_) => List<int>.filled(kN, -1));
    _score = 0;
    _streak = 0;
    _bestAtStart = AppSettings.highScore.value;
    _paused = false;
    _gameOver = false;
    _showGameOver = false;
    _newBest = false;
    _locked = false;
    _dragIndex = null;
    _dragPointer = null;
    _ghostRow = null;
    _ghostCol = null;
    _ghostCells = <int>{};
    _preview = <int>{};
    _clearing = <int>{};
    _pop = <int>{};
    _msgs.clear();
    _dock = _generateDock();
    _clearCtrl.value = 0;
    _popCtrl.value = 1;
    _dockCtrl.forward(from: 0);
  }

  void _restart() => setState(_resetState);

  void _syncHigh() {
    if (_score > AppSettings.highScore.value) {
      AppSettings.highScore.value = _score;
    }
  }

  // ── Piece generation & rules ──────────────────────────────────────────────

  List<Piece?> _generateDock() {
    List<Piece?> result = <Piece?>[];
    for (int attempt = 0; attempt < 40; attempt++) {
      final List<int> colors = List<int>.generate(kColors.length, (int i) => i)
        ..shuffle(_rng);
      final List<Piece?> set = List<Piece?>.generate(3, (int i) {
        BlockShape s = kShapes[_rng.nextInt(kShapes.length)];
        // big pieces are rarer
        if (s.cells.length >= 8 && _rng.nextBool()) {
          s = kShapes[_rng.nextInt(kShapes.length)];
        }
        return Piece(s, colors[i]);
      });
      result = set;
      bool anyFits = false;
      for (final Piece? p in set) {
        if (p != null && _fitsAnywhere(p.shape)) anyFits = true;
      }
      if (anyFits) return set;
    }
    return result;
  }

  bool _canPlace(BlockShape s, int row, int col) {
    for (final List<int> cell in s.cells) {
      final int r = row + cell[0];
      final int c = col + cell[1];
      if (r < 0 || r >= kN || c < 0 || c >= kN) return false;
      if (_board[r][c] >= 0) return false;
    }
    return true;
  }

  bool _fitsAnywhere(BlockShape s) {
    for (int r = 0; r <= kN - s.h; r++) {
      for (int c = 0; c <= kN - s.w; c++) {
        if (_canPlace(s, r, c)) return true;
      }
    }
    return false;
  }

  bool _hasAnyMove() {
    for (final Piece? p in _dock) {
      if (p != null && _fitsAnywhere(p.shape)) return true;
    }
    return false;
  }

  _Lines _findFullLines() {
    final List<int> rows = <int>[];
    final List<int> cols = <int>[];
    for (int r = 0; r < kN; r++) {
      bool full = true;
      for (int c = 0; c < kN; c++) {
        if (_board[r][c] < 0) {
          full = false;
          break;
        }
      }
      if (full) rows.add(r);
    }
    for (int c = 0; c < kN; c++) {
      bool full = true;
      for (int r = 0; r < kN; r++) {
        if (_board[r][c] < 0) {
          full = false;
          break;
        }
      }
      if (full) cols.add(c);
    }
    return _Lines(rows, cols);
  }

  // ── Drag & drop ───────────────────────────────────────────────────────────

  _BoardMetrics? _metrics() {
    final BuildContext? ctx = _boardKey.currentContext;
    if (ctx == null) return null;
    final RenderBox box = ctx.findRenderObject() as RenderBox;
    if (!box.hasSize) return null;
    final Offset origin = box.localToGlobal(Offset.zero);
    final double cs = (box.size.width - 2 * kBoardPad) / kN;
    return _BoardMetrics(origin + const Offset(kBoardPad, kBoardPad), cs);
  }

  Offset _dragTopLeft(BlockShape s, double cs) {
    return Offset(
      _dragPos.dx - s.w * cs / 2,
      _dragPos.dy - s.h * cs - cs * 1.25,
    );
  }

  void _onDown(PointerDownEvent e) {
    if (_locked || _paused || _gameOver || _dragIndex != null) return;
    for (int i = 0; i < 3; i++) {
      if (_dock[i] == null) continue;
      final BuildContext? ctx = _slotKeys[i].currentContext;
      if (ctx == null) continue;
      final RenderBox box = ctx.findRenderObject() as RenderBox;
      if (!box.hasSize) continue;
      final Rect rect = (box.localToGlobal(Offset.zero) & box.size).inflate(4);
      if (rect.contains(e.position)) {
        Fx.tap();
        setState(() {
          _dragIndex = i;
          _dragPointer = e.pointer;
          _dragPos = e.position;
          _updateGhost();
        });
        return;
      }
    }
  }

  void _onMove(PointerMoveEvent e) {
    if (_dragIndex == null || e.pointer != _dragPointer) return;
    setState(() {
      _dragPos = e.position;
      _updateGhost();
    });
  }

  void _onUp(PointerUpEvent e) {
    if (_dragIndex == null || e.pointer != _dragPointer) return;
    final int idx = _dragIndex!;
    final int? r = _ghostRow;
    final int? c = _ghostCol;
    if (r != null && c != null) {
      _commitMove(idx, r, c);
    } else {
      setState(_endDrag);
    }
  }

  void _onCancel(PointerCancelEvent e) {
    if (_dragIndex == null || e.pointer != _dragPointer) return;
    setState(_endDrag);
  }

  void _endDrag() {
    _dragIndex = null;
    _dragPointer = null;
    _ghostRow = null;
    _ghostCol = null;
    _ghostCells = <int>{};
    _preview = <int>{};
  }

  void _updateGhost() {
    final int? idx = _dragIndex;
    _ghostRow = null;
    _ghostCol = null;
    _ghostCells = <int>{};
    _preview = <int>{};
    if (idx == null) return;
    final Piece? piece = _dock[idx];
    final _BoardMetrics? m = _metrics();
    if (piece == null || m == null) return;
    final BlockShape s = piece.shape;
    final Offset tl = _dragTopLeft(s, m.cs);
    final int col = ((tl.dx - m.origin.dx) / m.cs).round();
    final int row = ((tl.dy - m.origin.dy) / m.cs).round();
    if (!_canPlace(s, row, col)) return;

    _ghostRow = row;
    _ghostCol = col;
    final Set<int> cells = <int>{
      for (final List<int> cell in s.cells)
        (row + cell[0]) * kN + (col + cell[1]),
    };
    _ghostCells = cells;

    // which lines would this placement complete?
    final Set<int> prev = <int>{};
    for (int r = 0; r < kN; r++) {
      bool full = true;
      for (int c = 0; c < kN; c++) {
        if (_board[r][c] < 0 && !cells.contains(r * kN + c)) {
          full = false;
          break;
        }
      }
      if (full) {
        for (int c = 0; c < kN; c++) {
          prev.add(r * kN + c);
        }
      }
    }
    for (int c = 0; c < kN; c++) {
      bool full = true;
      for (int r = 0; r < kN; r++) {
        if (_board[r][c] < 0 && !cells.contains(r * kN + c)) {
          full = false;
          break;
        }
      }
      if (full) {
        for (int r = 0; r < kN; r++) {
          prev.add(r * kN + c);
        }
      }
    }
    _preview = prev;
  }

  // ── Move commit, clearing, scoring ────────────────────────────────────────

  Future<void> _commitMove(int index, int row, int col) async {
    final int gen = _gen;
    final Piece piece = _dock[index]!;
    _locked = true;

    setState(() {
      for (final List<int> cell in piece.shape.cells) {
        _board[row + cell[0]][col + cell[1]] = piece.color;
      }
      _pop = <int>{
        for (final List<int> cell in piece.shape.cells)
          (row + cell[0]) * kN + (col + cell[1]),
      };
      _dock[index] = null;
      _score += piece.shape.cells.length;
      _endDrag();
    });
    Fx.place();
    _popCtrl.forward(from: 0);
    _syncHigh();

    final _Lines lines = _findFullLines();
    final int count = lines.rows.length + lines.cols.length;

    if (count > 0) {
      _streak++;
      final Set<int> cells = <int>{};
      for (final int r in lines.rows) {
        for (int c = 0; c < kN; c++) {
          cells.add(r * kN + c);
        }
      }
      for (final int c in lines.cols) {
        for (int r = 0; r < kN; r++) {
          cells.add(r * kN + c);
        }
      }
      setState(() => _clearing = cells);
      Fx.clear(count);
      await _clearCtrl.forward(from: 0);
      if (!mounted || gen != _gen) return;

      bool perfect = false;
      int gain = 0;
      setState(() {
        for (final int idx in cells) {
          _board[idx ~/ kN][idx % kN] = -1;
        }
        _clearing = <int>{};
        _clearCtrl.value = 0;

        final double mult = 1.0 + (_streak - 1) * 0.5;
        gain = (20 * count * count * mult).round();
        perfect = _board.every((List<int> row) => row.every((int v) => v < 0));
        if (perfect) gain += 300;
        _score += gain;

        String title;
        Color color;
        if (perfect) {
          title = 'PERFECT CLEAR!';
          color = kGold;
        } else if (count >= 4 || _streak >= 5) {
          title = 'UNSTOPPABLE!';
          color = kColors[5];
        } else if (count == 3 || _streak == 4) {
          title = 'AMAZING!';
          color = kColors[3];
        } else if (count == 2 || _streak >= 2) {
          title = 'COMBO x${math.max(count, _streak)}!';
          color = kColors[0];
        } else {
          title = 'NICE!';
          color = kColors[2];
        }
        final String sub =
            '+$gain${_streak >= 2 ? '   STREAK x$_streak' : ''}';
        _msgs.add(_Msg(_msgId++, title, sub, color));
      });
      _syncHigh();
    } else {
      _streak = 0;
    }

    if (!mounted || gen != _gen) return;

    setState(() {
      if (_dock.every((Piece? p) => p == null)) {
        _dock = _generateDock();
        _dockCtrl.forward(from: 0);
      }
      _locked = false;
    });

    if (!_hasAnyMove()) {
      _triggerGameOver();
    }
  }

  Future<void> _triggerGameOver() async {
    final int gen = _gen;
    setState(() {
      _gameOver = true;
      _newBest = _score > _bestAtStart && _score > 0;
    });
    Fx.over();
    await Future<void>.delayed(const Duration(milliseconds: 750));
    if (!mounted || gen != _gen || !_gameOver) return;
    setState(() => _showGameOver = true);
  }

  // ── UI ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kNavy,
      body: Backdrop(
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onDown,
          onPointerMove: _onMove,
          onPointerUp: _onUp,
          onPointerCancel: _onCancel,
          child: Stack(
            key: _stackKey,
            children: [
              Positioned.fill(child: SafeArea(child: _buildLayout())),
              Positioned.fill(
                child: IgnorePointer(
                  child: Align(
                    alignment: const Alignment(0, -0.1),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        for (final _Msg m in _msgs)
                          FloatingMessage(
                            key: ValueKey<int>(m.id),
                            title: m.title,
                            sub: m.sub,
                            color: m.color,
                            onDone: () => setState(
                                () => _msgs.removeWhere((_Msg x) => x.id == m.id)),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_dragIndex != null) _buildDragged(),
              if (_paused)
                PauseOverlay(
                  onResume: () => setState(() => _paused = false),
                  onRestart: _restart,
                  onMenu: () => Navigator.of(context).pop(),
                ),
              if (_showGameOver)
                GameOverOverlay(
                  score: _score,
                  best: AppSettings.highScore.value,
                  newBest: _newBest,
                  onReplay: _restart,
                  onMenu: () => Navigator.of(context).pop(),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLayout() {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints cons) {
        final double w = cons.maxWidth;
        final double h = cons.maxHeight;
        final double dockH = (w * 0.34).clamp(96.0, 150.0).toDouble();
        const double topH = 74.0;
        final double avail = h - topH - dockH - 40;
        final double boardSize = math.max(160.0, math.min(w - 24, avail));
        final double boardCs = (boardSize - 2 * kBoardPad) / kN;

        final int? di = _dragIndex;
        final int ghostColor =
            (di != null && _dock[di] != null) ? _dock[di]!.color : 0;

        return Column(
          children: [
            SizedBox(height: topH, child: _buildTopBar()),
            Expanded(
              child: Center(
                child: SizedBox(
                  key: _boardKey,
                  width: boardSize,
                  height: boardSize,
                  child: CustomPaint(
                    painter: BoardPainter(
                      board: _board,
                      ghost: _ghostCells,
                      ghostColor: ghostColor,
                      preview: _preview,
                      clearing: _clearing,
                      pop: _pop,
                      clearAnim: _clearCtrl,
                      popAnim: _popCtrl,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
              child: Container(
                height: dockH,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [al(Colors.white, 0.10), al(Colors.white, 0.03)],
                  ),
                  border: Border.all(color: al(Colors.white, 0.14), width: 1.2),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (int i = 0; i < 3; i++) _buildSlot(i, boardCs),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSlot(int i, double boardCs) {
    final Piece? piece = _dock[i];
    return Expanded(
      child: Container(
        key: _slotKeys[i],
        color: Colors.transparent,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints box) {
            if (piece == null) return const SizedBox.expand();
            final BlockShape s = piece.shape;
            final double cs = math.min(
              boardCs * 0.72,
              math.min((box.maxWidth - 14) / s.w, (box.maxHeight - 14) / s.h),
            );
            final bool dragging = _dragIndex == i;
            return Center(
              child: AnimatedOpacity(
                opacity: dragging ? 0.22 : 1.0,
                duration: const Duration(milliseconds: 120),
                child: ScaleTransition(
                  scale: _dockAnim,
                  child: CustomPaint(
                    size: Size(s.w * cs, s.h * cs),
                    painter: PiecePainter(s, kColors[piece.color], cs),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildDragged() {
    final int? di = _dragIndex;
    if (di == null) return const SizedBox.shrink();
    final Piece? piece = _dock[di];
    final _BoardMetrics? m = _metrics();
    final BuildContext? sctx = _stackKey.currentContext;
    if (piece == null || m == null || sctx == null) {
      return const SizedBox.shrink();
    }
    final RenderBox stackBox = sctx.findRenderObject() as RenderBox;
    final BlockShape s = piece.shape;
    final Offset local = stackBox.globalToLocal(_dragTopLeft(s, m.cs));
    return Positioned(
      left: local.dx,
      top: local.dy,
      child: IgnorePointer(
        child: CustomPaint(
          size: Size(s.w * m.cs, s.h * m.cs),
          painter: PiecePainter(s, kColors[piece.color], m.cs),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 16, 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('SCORE',
                    style: arcade(11,
                        color: al(Colors.white, 0.6), spacing: 3, glow: false)),
                TweenAnimationBuilder<int>(
                  key: ValueKey<int>(_gen),
                  tween: IntTween(begin: 0, end: _score),
                  duration: const Duration(milliseconds: 450),
                  curve: Curves.easeOut,
                  builder: (BuildContext c, int v, Widget? _) => FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text('$v', style: arcade(36, spacing: 1)),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: al(Colors.black, 0.25),
              border: Border.all(color: al(kGold, 0.45), width: 1.2),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                    width: 22, height: 20, child: CustomPaint(painter: CrownPainter())),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('BEST',
                        style: arcade(9, color: kGold, spacing: 2, glow: false)),
                    ValueListenableBuilder<int>(
                      valueListenable: AppSettings.highScore,
                      builder: (BuildContext c, int v, Widget? _) =>
                          Text('$v', style: arcade(18, spacing: 0.5)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          GlassIconButton(
            icon: Icons.pause_rounded,
            onTap: () {
              if (_gameOver || _dragIndex != null) return;
              setState(() => _paused = true);
            },
          ),
        ],
      ),
    );
  }
}
