// Chat-surface widgets for Thoughts Chat (experimental):
// wallpaper patterns, double-tick, bubble tail, date/system
// chips, and rich bubble text (spoilers, code blocks, checklists)
// layered over the existing MarkdownText for everything else.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'experimental.dart';
import 'ui_kit.dart';

/// Static wallpaper: base colour + a very low-alpha pattern.
/// Painted once per size/theme change (RepaintBoundary + a
/// shouldRepaint that only fires on style/colour change), so it
/// costs nothing per frame while scrolling.
class ChatWallpaper extends StatelessWidget {
  const ChatWallpaper({
    super.key,
    required this.palette,
    required this.style,
    required this.child,
  });

  final Palette palette;
  final int style; // 0 doodle, 1 dots, 2 rings, 3 grid, 4 none
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: palette.wallpaper,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (style != 4)
            RepaintBoundary(
              child: CustomPaint(
                painter: _WallpaperPainter(
                  style: style,
                  color: palette.ink.withValues(
                      alpha: palette.dark ? 0.05 : 0.045),
                ),
                size: Size.infinite,
              ),
            ),
          child,
        ],
      ),
    );
  }
}

class _WallpaperPainter extends CustomPainter {
  _WallpaperPainter({required this.style, required this.color});
  final int style;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final fill = Paint()..color = color;
    const step = 92.0;
    var row = 0;
    for (var y = step / 2; y < size.height + step; y += step, row++) {
      var col = 0;
      for (var x = step / 2; x < size.width + step; x += step, col++) {
        final cx = x + (row.isOdd ? step / 2 : 0);
        switch (style) {
          case 1: // dots
            canvas.drawCircle(Offset(cx, y), 2.2, fill);
          case 2: // rings
            canvas.drawCircle(Offset(cx, y), 13, paint);
            canvas.drawCircle(Offset(cx, y), 6, paint);
          case 3: // grid
            canvas.drawLine(
                Offset(cx - 16, y), Offset(cx + 16, y), paint);
            canvas.drawLine(
                Offset(cx, y - 16), Offset(cx, y + 16), paint);
          default: // doodle: rotate through tiny motifs
            final kind = (row * 7 + col * 3) % 5;
            if (kind == 0) {
              // star
              final path = Path();
              for (var i = 0; i < 5; i++) {
                final a = -math.pi / 2 + i * 4 * math.pi / 5;
                final pt = Offset(
                    cx + 11 * math.cos(a), y + 11 * math.sin(a));
                if (i == 0) {
                  path.moveTo(pt.dx, pt.dy);
                } else {
                  path.lineTo(pt.dx, pt.dy);
                }
              }
              path.close();
              canvas.drawPath(path, paint);
            } else if (kind == 1) {
              canvas.drawCircle(Offset(cx, y), 10, paint);
              canvas.drawCircle(Offset(cx - 3.5, y - 2), 1.6, fill);
              canvas.drawCircle(Offset(cx + 3.5, y - 2), 1.6, fill);
              canvas.drawArc(
                  Rect.fromCircle(center: Offset(cx, y + 1), radius: 5),
                  0.25, math.pi - 0.5, false, paint);
            } else if (kind == 2) {
              // leaf-ish teardrop
              final path = Path()
                ..moveTo(cx, y - 12)
                ..quadraticBezierTo(cx + 11, y, cx, y + 12)
                ..quadraticBezierTo(cx - 11, y, cx, y - 12);
              canvas.drawPath(path, paint);
            } else if (kind == 3) {
              // squiggle
              final path = Path()..moveTo(cx - 13, y);
              for (var i = 1; i <= 4; i++) {
                path.quadraticBezierTo(
                  cx - 13 + i * 6.5 - 3.25,
                  y + (i.isOdd ? -6 : 6),
                  cx - 13 + i * 6.5,
                  y,
                );
              }
              canvas.drawPath(path, paint);
            } else {
              // moon
              canvas.drawArc(
                  Rect.fromCircle(center: Offset(cx, y), radius: 10),
                  math.pi * 0.35, math.pi * 1.3, false, paint);
              canvas.drawArc(
                  Rect.fromCircle(
                      center: Offset(cx + 5, y - 2), radius: 8),
                  math.pi * 0.4, math.pi * 1.2, false, paint);
            }
        }
      }
    }
  }

  @override
  bool shouldRepaint(_WallpaperPainter old) =>
      old.style != style || old.color != color;
}

/// The signature double tick, drawn (not an emoji/font glyph).
class DoubleTick extends StatelessWidget {
  const DoubleTick({super.key, required this.color, this.size = 15});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size * 1.35, size * 0.72),
      painter: _TickPainter(color),
    );
  }
}

class _TickPainter extends CustomPainter {
  _TickPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void tick(double dx) {
      final path = Path()
        ..moveTo(dx, size.height * 0.55)
        ..lineTo(dx + size.width * 0.22, size.height * 0.92)
        ..lineTo(dx + size.width * 0.52, size.height * 0.08);
      canvas.drawPath(path, paint);
    }

    tick(0);
    tick(size.width * 0.34);
  }

  @override
  bool shouldRepaint(_TickPainter old) => old.color != color;
}

/// Small outgoing-bubble tail (top-right), same fill as bubble.
class BubbleTail extends StatelessWidget {
  const BubbleTail({super.key, required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(size: const Size(9, 13), painter: _TailPainter(color));
  }
}

class _TailPainter extends CustomPainter {
  _TailPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..quadraticBezierTo(size.width * 0.25, size.height * 0.55, 0,
          size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_TailPainter old) => old.color != color;
}

/// Centred white/slate pill: date chips and system notices.
class ChatChip extends StatelessWidget {
  const ChatChip({
    super.key,
    required this.palette,
    required this.label,
    this.icon,
  });

  final Palette palette;
  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 7),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: palette.chip,
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.black
                  .withValues(alpha: palette.dark ? 0.3 : 0.10),
              blurRadius: 3,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13, color: palette.muted),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'sans-serif',
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: palette.muted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bubble body: renders spoilers (||tap to reveal||), fenced code
/// blocks (mono + copy), and tappable checklist lines; everything
/// else delegates to the existing MarkdownText so formatting,
/// links and search highlighting keep working.
class ChatRichText extends StatefulWidget {
  const ChatRichText({
    super.key,
    required this.text,
    required this.palette,
    required this.baseStyle,
    required this.markdown,
    required this.highlight,
    required this.maxLines,
    required this.onLink,
    required this.onToggleChecklist,
  });

  final String text;
  final Palette palette;
  final TextStyle baseStyle;
  final bool markdown;
  final String highlight;
  final int? maxLines;
  final void Function(String url) onLink;
  final void Function(int index) onToggleChecklist;

  @override
  State<ChatRichText> createState() => _ChatRichTextState();
}

class _ChatRichTextState extends State<ChatRichText> {
  final Set<int> _revealed = <int>{};

  @override
  Widget build(BuildContext context) {
    final text = widget.text;
    final rich = hasSpoiler(text) ||
        hasCodeBlock(text) ||
        hasChecklist(text);
    if (!rich) {
      return MarkdownText(
        text: text,
        palette: widget.palette,
        baseStyle: widget.baseStyle,
        enabled: widget.markdown,
        highlight: widget.highlight,
        maxLines: widget.maxLines,
        onLink: widget.onLink,
      );
    }
    // Split into segments: code fences first, then per-line
    // checklist/spoiler handling inside plain segments.
    final children = <Widget>[];
    final fence = RegExp(r'```[a-zA-Z0-9_-]*\n?([\s\S]*?)```');
    var rest = text;
    var checklistIndex = 0;
    var spoilerIndex = 0;

    void addPlain(String segment) {
      for (final line in segment.split('\n')) {
        final check = RegExp(r'^\s*- \[([ xX])\]\s?(.*)$')
            .firstMatch(line);
        if (check != null) {
          final done = check.group(1)!.toLowerCase() == 'x';
          final idx = checklistIndex++;
          children.add(Pressable(
            scale: 0.99,
            semanticsLabel:
                done ? 'Mark not done' : 'Mark done',
            onTap: () => widget.onToggleChecklist(idx),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedContainer(
                    duration: Feel.d(Motion.small),
                    curve: kSpringCurve,
                    width: 20,
                    height: 20,
                    margin: const EdgeInsets.only(top: 1, right: 8),
                    decoration: BoxDecoration(
                      color: done
                          ? widget.palette.accent
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: done
                            ? widget.palette.accent
                            : widget.palette.muted,
                        width: 1.6,
                      ),
                    ),
                    child: done
                        ? const Icon(Icons.check_rounded,
                            size: 14, color: Colors.white)
                        : null,
                  ),
                  Expanded(
                    child: Text(
                      check.group(2)!,
                      style: widget.baseStyle.copyWith(
                        decoration: done
                            ? TextDecoration.lineThrough
                            : null,
                        color: done
                            ? widget.palette.muted
                            : widget.baseStyle.color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ));
        } else if (line.contains('||')) {
          final parts = line.split('||');
          final spans = <InlineSpan>[];
          for (var i = 0; i < parts.length; i++) {
            if (i.isOdd) {
              final idx = spoilerIndex++;
              final shown = _revealed.contains(idx);
              spans.add(WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Pressable(
                  scale: 0.97,
                  semanticsLabel:
                      shown ? 'Hide spoiler' : 'Reveal spoiler',
                  onTap: () => setState(() {
                    if (shown) {
                      _revealed.remove(idx);
                    } else {
                      _revealed.add(idx);
                    }
                    Feel.tick();
                  }),
                  child: AnimatedContainer(
                    duration: Feel.d(Motion.small),
                    curve: kIosCurve,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: shown
                          ? widget.palette.accent
                              .withValues(alpha: 0.14)
                          : widget.palette.ink
                              .withValues(alpha: 0.82),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      shown ? parts[i] : 'spoiler',
                      style: widget.baseStyle.copyWith(
                        fontSize:
                            (widget.baseStyle.fontSize ?? 15) - 1,
                        color: shown
                            ? widget.baseStyle.color
                            : widget.palette.surface,
                      ),
                    ),
                  ),
                ),
              ));
            } else if (parts[i].isNotEmpty) {
              spans.add(TextSpan(text: parts[i]));
            }
          }
          children.add(Text.rich(
            TextSpan(children: spans),
            style: widget.baseStyle,
          ));
        } else if (line.trim().isNotEmpty) {
          children.add(MarkdownText(
            text: line,
            palette: widget.palette,
            baseStyle: widget.baseStyle,
            enabled: widget.markdown,
            highlight: widget.highlight,
            maxLines: null,
            onLink: widget.onLink,
          ));
        }
      }
    }

    while (true) {
      final m = fence.firstMatch(rest);
      if (m == null) {
        addPlain(rest);
        break;
      }
      if (m.start > 0) addPlain(rest.substring(0, m.start));
      final code = m.group(1)!.replaceAll(RegExp(r'\n$'), '');
      children.add(Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
        decoration: BoxDecoration(
          color: widget.palette.dark
              ? Colors.black.withValues(alpha: 0.35)
              : Colors.black.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Text(
                  code,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13,
                    height: 1.4,
                    color: widget.baseStyle.color,
                  ),
                ),
              ),
            ),
            Pressable(
              semanticsLabel: 'Copy code',
              onTap: () {
                Clipboard.setData(ClipboardData(text: code));
                Feel.success();
              },
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(Icons.copy_outlined,
                    size: 16, color: widget.palette.muted),
              ),
            ),
          ],
        ),
      ));
      rest = rest.substring(m.end);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }
}
