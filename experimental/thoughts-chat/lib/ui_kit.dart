// Design system for Thoughts Chat (experimental): WhatsApp-feel
// chat palette and bubbles over the Thoughts engine, iOS motion
// curve, press-scale microinteractions on every tappable, custom
// sheets, switches and markdown rendering. No Material ripple, no
// blue tap highlight anywhere (the small double-tick is content).
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';

const Cubic kIosCurve = Cubic(0.32, 0.72, 0, 1);
const Cubic kSpringCurve = Cubic(0.34, 1.4, 0.64, 1);

/// One motion vocabulary for the whole app. Every duration in the
/// UI comes from here (through [Feel.d], which zeroes them under
/// reduce-motion), so timing feels identical on every screen.
/// No animation in the app repeats perpetually: everything is a
/// finite, interruptible transition that settles and stops.
class Motion {
  static const int pressIn = 90; // finger down
  static const int pressOut = 260; // spring back
  static const int micro = 220; // icon / dot / text state
  static const int small = 300; // chips, switches, fields
  static const int medium = 380; // cards, tab switch, toast
  static const int large = 460; // sheets, page transitions
  static const int entrance = 420; // staggered rise
}

/// iOS-like scrolling everywhere: bouncing overscroll, no Android
/// glow, natural inertia, and drag from touch, mouse or stylus.
/// Horizontal chip/toolbar lists inherit the same feel.
class ThoughtsScrollBehavior extends MaterialScrollBehavior {
  const ThoughtsScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics());

  @override
  Widget buildOverscrollIndicator(
          BuildContext context, Widget child, ScrollableDetails details) =>
      child;

  @override
  Set<PointerDeviceKind> get dragDevices => <PointerDeviceKind>{
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.stylus,
        PointerDeviceKind.trackpad,
      };
}

class Palette {
  const Palette({
    required this.dark,
    required this.bg,
    required this.surface,
    required this.ink,
    required this.muted,
    required this.faint,
    required this.line,
    required this.accent,
    required this.accentOn,
    required this.field,
    required this.danger,
    required this.header,
    required this.headerInk,
    required this.wallpaper,
    required this.bubble,
    required this.send,
    required this.tick,
    required this.chip,
  });

  final bool dark;
  final Color bg;
  final Color surface;
  final Color ink;
  final Color muted;
  final Color faint;
  final Color line;
  final Color accent;
  final Color accentOn;
  final Color field;
  final Color danger;
  // Chat-variant surfaces: deep-green header, beige/dark wallpaper,
  // outgoing bubble, round send button, double-tick, date chip.
  final Color header;
  final Color headerInk;
  final Color wallpaper;
  final Color bubble;
  final Color send;
  final Color tick;
  final Color chip;

  // Light chat palette: beige wallpaper, white surfaces, deep
  // green header/accent, pale-green outgoing bubbles. Ink on
  // bubble is ~13:1; muted on wallpaper ~4.6:1.
  static const Palette light = Palette(
    dark: false,
    bg: Color(0xFFF0F2F5),
    surface: Color(0xFFFFFFFF),
    ink: Color(0xFF111B21),
    muted: Color(0xFF54656F),
    faint: Color(0xFF8696A0),
    line: Color(0xFFD9D2C5),
    accent: Color(0xFF008069),
    accentOn: Color(0xFFFFFFFF),
    field: Color(0xFFFFFFFF),
    danger: Color(0xFFB04A42),
    header: Color(0xFF008069),
    headerInk: Color(0xFFFFFFFF),
    wallpaper: Color(0xFFECE5DD),
    bubble: Color(0xFFD9FDD3),
    send: Color(0xFF00A884),
    tick: Color(0xFF53BDEB),
    chip: Color(0xFFFFFFFF),
  );

  // Dark chat palette: near-black wallpaper, slate header and
  // surfaces, deep-green outgoing bubbles.
  static const Palette darkPalette = Palette(
    dark: true,
    bg: Color(0xFF111B21),
    surface: Color(0xFF1F2C34),
    ink: Color(0xFFE9EDEF),
    muted: Color(0xFF8696A0),
    faint: Color(0xFF667781),
    line: Color(0xFF2A3942),
    accent: Color(0xFF00A884),
    accentOn: Color(0xFFFFFFFF),
    field: Color(0xFF2A3942),
    danger: Color(0xFFF28B82),
    header: Color(0xFF1F2C34),
    headerInk: Color(0xFFE9EDEF),
    wallpaper: Color(0xFF0B141A),
    bubble: Color(0xFF005C4B),
    send: Color(0xFF00A884),
    tick: Color(0xFF53BDEB),
    chip: Color(0xFF1F2C34),
  );


  /// Experimental wallpaper/bubble themes. Index 0 keeps the
  /// classic chat colours; others tint wallpaper and/or bubble
  /// while keeping text contrast (ink is unchanged).
  Palette themed({required int wallpaperTheme, required int bubbleTheme}) {
    const lightWalls = <Color>[
      Color(0xFFECE5DD), Color(0xFFDDE8D5), Color(0xFFF3E2E0),
      Color(0xFFDDE3EA), Color(0xFFF0E6D2),
    ];
    const darkWalls = <Color>[
      Color(0xFF0B141A), Color(0xFF0D1F16), Color(0xFF1F1418),
      Color(0xFF101820), Color(0xFF1A160E),
    ];
    const lightBubbles = <Color>[
      Color(0xFFD9FDD3), Color(0xFFC8F2C0), Color(0xFFFBD9D9),
      Color(0xFFD6EAF8), Color(0xFFF3E5C3),
    ];
    const darkBubbles = <Color>[
      Color(0xFF005C4B), Color(0xFF14532D), Color(0xFF5B2333),
      Color(0xFF1D4E63), Color(0xFF5C4A1F),
    ];
    final w = (dark ? darkWalls : lightWalls)[wallpaperTheme.clamp(0, 4)];
    final b = (dark ? darkBubbles : lightBubbles)[bubbleTheme.clamp(0, 4)];
    if (w == wallpaper && b == bubble) return this;
    return Palette(
      dark: dark, bg: bg, surface: surface, ink: ink, muted: muted,
      faint: faint, line: line, accent: accent, accentOn: accentOn,
      field: field, danger: danger, header: header,
      headerInk: headerInk, wallpaper: w, bubble: b, send: send,
      tick: tick, chip: chip,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Palette &&
      dark == other.dark &&
      bg == other.bg &&
      surface == other.surface &&
      ink == other.ink &&
      accent == other.accent;

  @override
  int get hashCode => Object.hash(dark, bg, surface, ink, accent);

  Palette lerpTo(Palette other, double t) => Palette(
        dark: t < 0.5 ? dark : other.dark,
        bg: Color.lerp(bg, other.bg, t)!,
        surface: Color.lerp(surface, other.surface, t)!,
        ink: Color.lerp(ink, other.ink, t)!,
        muted: Color.lerp(muted, other.muted, t)!,
        faint: Color.lerp(faint, other.faint, t)!,
        line: Color.lerp(line, other.line, t)!,
        accent: Color.lerp(accent, other.accent, t)!,
        accentOn: Color.lerp(accentOn, other.accentOn, t)!,
        field: Color.lerp(field, other.field, t)!,
        danger: Color.lerp(danger, other.danger, t)!,
        header: Color.lerp(header, other.header, t)!,
        headerInk: Color.lerp(headerInk, other.headerInk, t)!,
        wallpaper: Color.lerp(wallpaper, other.wallpaper, t)!,
        bubble: Color.lerp(bubble, other.bubble, t)!,
        send: Color.lerp(send, other.send, t)!,
        tick: Color.lerp(tick, other.tick, t)!,
        chip: Color.lerp(chip, other.chip, t)!,
      );
}

/// Global motion/haptic preferences, updated by the controller.
///
/// Haptics (2.6) go through the native Vibrator (thoughts/platform
/// 'vibrate', VIBRATE permission declared), NOT Flutter's
/// HapticFeedback: that API is only a request to Android's
/// touch-feedback system and is silently ignored when system touch
/// vibration is off or on some OEM skins -- on the owner's phone
/// the toggle did nothing at all (reported 2026-12-27, same
/// failure as Keel). Native patterns are felt regardless of the
/// system touch-feedback setting, and are still gated by the
/// in-app toggle here, in one place.
class Feel {
  static bool reduceMotion = false;
  static bool haptics = true;

  static const MethodChannel _channel =
      MethodChannel('thoughts/platform');

  static Duration d(int millis) =>
      reduceMotion ? Duration.zero : Duration(milliseconds: millis);

  static void _buzz(String kind) {
    if (!haptics) return;
    // Fire and forget: a haptic must never surface as an error
    // (missing plugin in tests, no vibrator, OEM refusal).
    _channel
        .invokeMethod<bool>('vibrate', <String, Object?>{'kind': kind})
        .catchError((Object _) => false);
  }

  /// Light tick: taps, press, segmented/chip selection.
  static void tick() => _buzz('tick');

  /// Medium thud: long-press, shake/error, pin/star swipe commit.
  static void thud() => _buzz('thud');

  /// Success pattern (double pulse): save, copy, unlock, toggle-on
  /// preview in Settings.
  static void success() => _buzz('success');

  /// A toggle / segmented / chip changed value.
  static void select() => tick();

  /// Stronger double: delete landed, swipe detach threshold.
  static void confirm() => _buzz('confirm');

  /// Magnetic-detach moment in a swipe (same strong double).
  static void detach() => _buzz('confirm');
}

/// 0 serif, 1 sans, 2 mono, 3 imported custom font. Custom
/// falls back to Sans whenever no loaded family is supplied
/// (font missing/corrupt/not yet loaded), so text never renders
/// in a broken or invisible face.
String fontFamilyFor(int font, {String customFamily = ''}) {
  switch (font) {
    case 1:
      return 'sans-serif';
    case 2:
      return 'monospace';
    case 3:
      return customFamily.isNotEmpty ? customFamily : 'sans-serif';
    default:
      return 'serif';
  }
}

/// Every tappable in the app: scales to 0.97 under the finger with a
/// spring back, optional haptic tick, no ripple.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.haptic = true,
    this.scale = 0.97,
    this.semanticsLabel,
    this.selected,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool haptic;
  final double scale;
  final String? semanticsLabel;

  /// For toggles/chips/segmented options: exposed to accessibility
  /// services as the selected state.
  final bool? selected;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: widget.onTap != null,
      label: widget.semanticsLabel,
      selected: widget.selected,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap == null
            ? null
            : () {
                if (widget.haptic) Feel.tick();
                widget.onTap!();
              },
        onLongPress: widget.onLongPress == null
            ? null
            : () {
                Feel.thud();
                widget.onLongPress!();
              },
        child: AnimatedScale(
          scale: _down ? widget.scale : 1,
          duration: Feel.d(_down ? Motion.pressIn : Motion.pressOut),
          curve: _down ? Curves.easeOut : kSpringCurve,
          child: AnimatedOpacity(
            // A whisper of dimming under the finger, Apple-style;
            // the scale alone can feel floaty on large surfaces.
            opacity: _down ? 0.82 : 1,
            duration: Feel.d(_down ? Motion.pressIn : Motion.pressOut),
            curve: kIosCurve,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// The Thoughts mark: dark rounded square, three lines, mint dot.
/// Recreated as vector shapes from the original icon.
class ThoughtsLogo extends StatelessWidget {
  const ThoughtsLogo({super.key, this.size = 46});
  final double size;

  @override
  Widget build(BuildContext context) {
    final bar = Color(0xFFE8EBE6);
    Widget line(double widthFactor) => Container(
          width: size * widthFactor,
          height: size * 0.105,
          decoration: BoxDecoration(
            color: bar,
            borderRadius: BorderRadius.circular(size * 0.03),
          ),
        );
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFF16211C),
        borderRadius: BorderRadius.circular(size * 0.24),
      ),
      child: Padding(
        padding: EdgeInsets.only(left: size * 0.22, top: size * 0.30),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                line(0.36),
                SizedBox(width: size * 0.07),
                Container(
                  width: size * 0.13,
                  height: size * 0.13,
                  decoration: const BoxDecoration(
                    color: Color(0xFF8DBFB0),
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ),
            SizedBox(height: size * 0.11),
            line(0.56),
            SizedBox(height: size * 0.11),
            line(0.30),
          ],
        ),
      ),
    );
  }
}

/// Entrance: fade + rise, staggered by index (capped).
/// With an [id], it plays once per id for the life of the app:
/// list items recycled by scrolling never replay it (flicker),
/// while genuinely new items still rise in.
class Entrance extends StatefulWidget {
  const Entrance(
      {super.key, required this.child, this.index = 0, this.id});
  final Widget child;
  final int index;
  final String? id;

  static final Set<String> _played = <String>{};

  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance> {
  late final bool _animate;

  @override
  void initState() {
    super.initState();
    final id = widget.id;
    if (id == null) {
      _animate = true;
    } else {
      if (Entrance._played.length > 2000) Entrance._played.clear();
      _animate = Entrance._played.add(id);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (Feel.reduceMotion || !_animate) return widget.child;
    final delay = (widget.index.clamp(0, 8)) * 35;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: Motion.entrance + delay),
      curve:
          Interval(delay / (Motion.entrance + delay), 1, curve: kIosCurve),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
            offset: Offset(0, 14 * (1 - t)), child: child),
      ),
      child: widget.child,
    );
  }
}

/// Icon that morphs to a check for a moment (copy / send feedback).
class MorphCheckIcon extends StatelessWidget {
  const MorphCheckIcon({
    super.key,
    required this.icon,
    required this.checked,
    required this.color,
    this.size = 20,
  });
  final IconData icon;
  final bool checked;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: Feel.d(Motion.micro),
      transitionBuilder: (child, animation) => ScaleTransition(
        scale: Tween<double>(begin: 0.6, end: 1)
            .animate(CurvedAnimation(parent: animation, curve: kSpringCurve)),
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: Icon(
        checked ? Icons.check_rounded : icon,
        key: ValueKey<bool>(checked),
        color: color,
        size: size,
      ),
    );
  }
}

/// Star / pin that pops when toggled on.
class PopIcon extends StatelessWidget {
  const PopIcon({
    super.key,
    required this.icon,
    required this.active,
    required this.activeColor,
    required this.inactiveColor,
    this.size = 20,
  });
  final IconData icon;
  final bool active;
  final Color activeColor;
  final Color inactiveColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      key: ValueKey<bool>(active),
      tween: Tween<double>(begin: active ? 0.5 : 1, end: 1),
      duration: Feel.d(Motion.medium),
      curve: kSpringCurve,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: Icon(icon,
          color: active ? activeColor : inactiveColor, size: size),
    );
  }
}

class Segmented extends StatelessWidget {
  const Segmented({
    super.key,
    required this.palette,
    required this.options,
    required this.selected,
    required this.onChanged,
  });
  final Palette palette;
  final List<String> options;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 42,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: palette.field,
        borderRadius: BorderRadius.circular(12),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth / options.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: Feel.d(Motion.small),
                curve: kIosCurve,
                left: w * selected,
                top: 0,
                bottom: 0,
                width: w,
                child: Container(
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(9),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 6,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < options.length; i++)
                    Expanded(
                      child: Pressable(
                        scale: 0.96,
                        selected: i == selected,
                        semanticsLabel: options[i],
                        onTap: () => onChanged(i),
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: Feel.d(Motion.micro),
                            style: TextStyle(
                              fontFamily: 'sans-serif',
                              fontSize: 14,
                              fontWeight: i == selected
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: i == selected
                                  ? palette.ink
                                  : palette.muted,
                            ),
                            child: Text(options[i],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class ThoughtsSwitch extends StatelessWidget {
  const ThoughtsSwitch({
    super.key,
    required this.palette,
    required this.value,
    required this.onChanged,
  });
  final Palette palette;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      scale: 0.94,
      selected: value,
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: Feel.d(Motion.small),
        curve: kIosCurve,
        width: 52,
        height: 32,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: value ? palette.accent : palette.line,
          borderRadius: BorderRadius.circular(16),
        ),
        child: AnimatedAlign(
          duration: Feel.d(Motion.small),
          curve: kSpringCurve,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.15),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class FilterChipPill extends StatelessWidget {
  const FilterChipPill({
    super.key,
    required this.palette,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final Palette palette;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      scale: 0.94,
      selected: selected,
      semanticsLabel: label,
      onTap: onTap,
      child: AnimatedContainer(
        duration: Feel.d(Motion.small),
        curve: kIosCurve,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? palette.accent : palette.field,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'sans-serif',
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? palette.accentOn : palette.muted,
          ),
        ),
      ),
    );
  }
}

/// Bottom sheet with drag handle.
///
/// Height is intrinsic to the content (capped at 92% of the
/// screen), and the whole sheet rides ABOVE the keyboard via
/// viewInsets padding. Before 2.5 this was a
/// DraggableScrollableSheet fixed at a fraction of the screen
/// with the keyboard padding applied *inside* it: the sheet
/// never rose past half the screen and the keyboard covered
/// the field being edited (name edit, reported 2026-12-27).
/// Now the field and its Save button are always visible above
/// the keyboard, and short sheets no longer leave a blank
/// half-screen under their content. [initialSize] is kept as
/// the maximum-height fraction for tall content.
Future<T?> showThoughtsSheet<T>(
  BuildContext context, {
  required Palette palette,
  required Widget Function(BuildContext, ScrollController) builder,
  double initialSize = 0.92,
}) {
  final scrollController = ScrollController();
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    // Same curve/duration vocabulary as every other transition;
    // the sheet rises like an iOS sheet, not a Material one.
    sheetAnimationStyle: AnimationStyle(
      duration: Feel.d(Motion.large),
      reverseDuration: Feel.d(Motion.medium),
      curve: kIosCurve,
      reverseCurve: kIosCurve,
    ),
    builder: (context) {
      final media = MediaQuery.of(context);
      final maxHeight = media.size.height *
          (initialSize < 0.5 ? 0.92 : initialSize.clamp(0.5, 0.95));
      return AnimatedPadding(
        // Ride up with the keyboard so prompt fields and their
        // buttons are never covered; animates with the IME.
        duration: Feel.d(Motion.small),
        curve: kIosCurve,
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Container(
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 5,
                    decoration: BoxDecoration(
                      color: palette.line,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  Flexible(child: builder(context, scrollController)),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

// -------------------------------------------------------------- toast/undo

OverlayEntry? _toastEntry;

void showThoughtsToast(
  BuildContext context, {
  required Palette palette,
  required String message,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  _toastEntry?.remove();
  _toastEntry = null;
  final overlay = Overlay.of(context);
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => _ToastWidget(
      palette: palette,
      message: message,
      actionLabel: actionLabel,
      onAction: onAction == null
          ? null
          : () {
              entry.remove();
              if (_toastEntry == entry) _toastEntry = null;
              onAction();
            },
      onDone: () {
        if (entry.mounted) entry.remove();
        if (_toastEntry == entry) _toastEntry = null;
      },
    ),
  );
  _toastEntry = entry;
  overlay.insert(entry);
}

class _ToastWidget extends StatefulWidget {
  const _ToastWidget({
    required this.palette,
    required this.message,
    required this.onDone,
    this.actionLabel,
    this.onAction,
  });
  final Palette palette;
  final String message;
  final VoidCallback onDone;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  State<_ToastWidget> createState() => _ToastWidgetState();
}

class _ToastWidgetState extends State<_ToastWidget> {
  bool _shown = false;
  Timer? _timer;
  double _dragY = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _shown = true);
    });
    _timer = Timer(const Duration(milliseconds: 4200), _dismiss);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _dismiss() async {
    if (!mounted || !_shown) return;
    setState(() => _shown = false);
    await Future<void>.delayed(Feel.d(Motion.small));
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Positioned(
      left: 20,
      right: 20,
      bottom: MediaQuery.of(context).padding.bottom + 96,
      child: AnimatedSlide(
        offset: _shown ? Offset.zero : const Offset(0, 0.6),
        duration: Feel.d(Motion.medium),
        curve: kIosCurve,
        child: AnimatedOpacity(
          opacity: _shown ? 1 : 0,
          duration: Feel.d(Motion.small),
          child: Material(
            color: Colors.transparent,
            child: Semantics(
              liveRegion: true,
              child: GestureDetector(
                // Flick or drag the toast away; it follows the
                // finger and settles back if not dismissed.
                onVerticalDragUpdate: (details) {
                  if (details.delta.dy > 0) {
                    setState(() => _dragY += details.delta.dy);
                  }
                },
                onVerticalDragEnd: (details) {
                  if (_dragY > 36 ||
                      (details.primaryVelocity ?? 0) > 320) {
                    _timer?.cancel();
                    _dismiss();
                  } else {
                    setState(() => _dragY = 0);
                  }
                },
                child: Transform.translate(
                  offset: Offset(0, _dragY),
                  child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: BoxDecoration(
                color: p.dark ? const Color(0xFF232B27) : p.ink,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.22),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.message,
                      style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: 14.5,
                        color: p.dark ? p.ink : p.surface,
                      ),
                    ),
                  ),
                  if (widget.actionLabel != null)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 140),
                      child: Pressable(
                      onTap: widget.onAction,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 14),
                        child: Text(
                          widget.actionLabel!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'sans-serif',
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: p.dark
                                ? p.accent
                                : const Color(0xFF8DBFB0),
                          ),
                        ),
                      ),
                      ),
                    ),
                ],
              ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- markdown

class MarkdownText extends StatefulWidget {
  const MarkdownText({
    super.key,
    required this.text,
    required this.palette,
    required this.baseStyle,
    this.enabled = true,
    this.highlight = '',
    this.onLink,
    this.maxLines,
  });

  final String text;
  final Palette palette;
  final TextStyle baseStyle;
  final bool enabled;
  final String highlight;
  final void Function(String url)? onLink;
  final int? maxLines;

  @override
  State<MarkdownText> createState() => _MarkdownTextState();
}

class _MarkdownTextState extends State<MarkdownText> {
  // Compiled once, not per line per rebuild.
  static final RegExp _hrRe = RegExp(r'^\s*([-*_])\1{2,}\s*$');
  static final RegExp _headingRe = RegExp(r'^#{1,3}\s+');
  static final RegExp _bulletRe = RegExp(r'^\s*[-*+]\s+');
  static final RegExp _numberRe = RegExp(r'^\s*(\d+)[.)]\s+');
  static final RegExp _inlineRe = RegExp(
    r'\*\*(.+?)\*\*|~~(.+?)~~|`([^`]+)`|\[([^\]]+)\]\((https?://[^)\s]+)\)|\*(.+?)\*|_([^_]+)_|(https?://[^\s)]+)',
  );

  final List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];

  String get text => widget.text;
  Palette get palette => widget.palette;
  TextStyle get baseStyle => widget.baseStyle;
  bool get enabled => widget.enabled;
  String get highlight => widget.highlight;
  void Function(String url)? get onLink => widget.onLink;
  int? get maxLines => widget.maxLines;

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Spans from the previous build are being replaced; their
    // recognizers must not leak.
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
    if (!enabled) {
      return Text.rich(
        TextSpan(children: _highlightSpans(text, baseStyle)),
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
      );
    }
    final blocks = <Widget>[];
    final lines = text.split('\n');
    var i = 0;
    var first = true;
    while (i < lines.length) {
      final line = lines[i];
      Widget block;
      if (line.trim().startsWith('```')) {
        final buf = <String>[];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          buf.add(lines[i]);
          i++;
        }
        i++;
        block = Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: palette.field,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            buf.join('\n'),
            style: baseStyle.copyWith(
                fontFamily: 'monospace', fontSize: (baseStyle.fontSize ?? 15) - 2),
          ),
        );
      } else if (_hrRe.hasMatch(line)) {
        block = Container(height: 1, color: palette.line);
        i++;
      } else if (_headingRe.hasMatch(line)) {
        final level = line.indexOf(' ');
        final content = line.substring(level + 1);
        final size = (baseStyle.fontSize ?? 15) + (level == 1 ? 7 : level == 2 ? 4 : 2);
        block = Text.rich(TextSpan(
          children: _inline(content,
              baseStyle.copyWith(fontSize: size, fontWeight: FontWeight.w700)),
        ));
        i++;
      } else if (line.trimLeft().startsWith('> ')) {
        final content = line.trimLeft().substring(2);
        block = Container(
          padding: const EdgeInsets.only(left: 12),
          decoration: BoxDecoration(
            border: Border(
                left: BorderSide(color: palette.accent, width: 3)),
          ),
          child: Text.rich(TextSpan(
            children: _inline(
                content,
                baseStyle.copyWith(
                    color: palette.muted, fontStyle: FontStyle.italic)),
          )),
        );
        i++;
      } else if (_bulletRe.hasMatch(line)) {
        final content = line.replaceFirst(_bulletRe, '');
        block = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('•  ',
                style: baseStyle.copyWith(color: palette.accent)),
            Expanded(
                child: Text.rich(
                    TextSpan(children: _inline(content, baseStyle)))),
          ],
        );
        i++;
      } else if (_numberRe.hasMatch(line)) {
        final match = _numberRe.firstMatch(line)!;
        final content = line.substring(match.end);
        block = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${match.group(1)}.  ',
                style: baseStyle.copyWith(color: palette.accent)),
            Expanded(
                child: Text.rich(
                    TextSpan(children: _inline(content, baseStyle)))),
          ],
        );
        i++;
      } else {
        block = Text.rich(
          TextSpan(children: _inline(line, baseStyle)),
          maxLines: maxLines,
          overflow: maxLines == null ? null : TextOverflow.ellipsis,
        );
        i++;
      }
      if (!first) blocks.add(const SizedBox(height: 6));
      first = false;
      blocks.add(block);
      if (maxLines != null && blocks.length > 3) break;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: blocks,
    );
  }

  List<InlineSpan> _highlightSpans(String text, TextStyle style) {
    if (highlight.trim().isEmpty) {
      return <InlineSpan>[TextSpan(text: text, style: style)];
    }
    final query = highlight.trim().toLowerCase();
    final lower = text.toLowerCase();
    final spans = <InlineSpan>[];
    var start = 0;
    while (true) {
      final idx = lower.indexOf(query, start);
      if (idx < 0) {
        if (start < text.length) {
          spans.add(TextSpan(text: text.substring(start), style: style));
        }
        break;
      }
      if (idx > start) {
        spans.add(TextSpan(text: text.substring(start, idx), style: style));
      }
      spans.add(TextSpan(
        text: text.substring(idx, idx + query.length),
        style: style.copyWith(
          backgroundColor: palette.accent.withValues(alpha: 0.28),
          fontWeight: FontWeight.w700,
        ),
      ));
      start = idx + query.length;
    }
    return spans;
  }

  List<InlineSpan> _inline(String text, TextStyle style) {
    final spans = <InlineSpan>[];
    var last = 0;
    for (final m in _inlineRe.allMatches(text)) {
      if (m.start > last) {
        spans.addAll(_highlightSpans(text.substring(last, m.start), style));
      }
      if (m.group(1) != null) {
        spans.addAll(_highlightSpans(
            m.group(1)!, style.copyWith(fontWeight: FontWeight.w700)));
      } else if (m.group(2) != null) {
        spans.addAll(_highlightSpans(m.group(2)!,
            style.copyWith(decoration: TextDecoration.lineThrough)));
      } else if (m.group(3) != null) {
        spans.add(TextSpan(
          text: m.group(3),
          style: style.copyWith(
            fontFamily: 'monospace',
            backgroundColor: palette.field,
          ),
        ));
      } else if (m.group(4) != null) {
        spans.add(_linkSpan(m.group(4)!, m.group(5)!, style));
      } else if (m.group(6) != null) {
        spans.addAll(_highlightSpans(
            m.group(6)!, style.copyWith(fontStyle: FontStyle.italic)));
      } else if (m.group(7) != null) {
        spans.addAll(_highlightSpans(
            m.group(7)!, style.copyWith(fontStyle: FontStyle.italic)));
      } else if (m.group(8) != null) {
        spans.add(_linkSpan(m.group(8)!, m.group(8)!, style));
      }
      last = m.end;
    }
    if (last < text.length) {
      spans.addAll(_highlightSpans(text.substring(last), style));
    }
    if (spans.isEmpty) spans.add(TextSpan(text: text, style: style));
    return spans;
  }

  TextSpan _linkSpan(String label, String url, TextStyle style) {
    final recognizer = TapGestureRecognizer()
      ..onTap = () {
        Feel.tick();
        onLink?.call(url);
      };
    _recognizers.add(recognizer);
    return TextSpan(
      text: label,
      style: style.copyWith(
        color: palette.accent,
        decoration: TextDecoration.underline,
        decorationColor: palette.accent.withValues(alpha: 0.5),
      ),
      recognizer: recognizer,
    );
  }
}

// ------------------------------------------------------ magnetic swipe

/// Swipe-to-act card with an Android-16-style magnetic detachment
/// feel (2.6), replacing Dismissible, which cannot express it:
///
/// - The card follows the finger with a slight stretch toward the
///   swipe direction; the action background behind it reveals,
///   deepens in colour, and its icon grows as progress builds.
/// - Crossing the threshold is the magnetic moment: the card
///   settles with a small scale pop, the icon pops, and a strong
///   double haptic tick fires (Feel.detach, toggle-gated).
///   Dragging back below the threshold re-attaches with a light
///   tick.
/// - Release past the threshold (or a fast fling): swipe right
///   commits the secondary action (favorite) and springs back
///   elastically; swipe left asks [confirmDelete] (the confirm
///   dialog when that setting is on), then the card detaches,
///   flies out, and its height collapses before [onDeleted]
///   removes it -- the undo bar is the caller's, as before.
/// - Release before the threshold springs back with easeOutBack.
/// - Reduce motion: no stretch, no pop, no fly/collapse
///   animation; the card still follows the finger (that is the
///   gesture itself) and commits/removes instantly.
///
/// Horizontal-drag recognizer only, so vertical list scrolling
/// wins vertical movement and long-press still opens the action
/// sheet (movement past touch slop cancels long-press, as with
/// Dismissible before).
class MagneticSwipeCard extends StatefulWidget {
  const MagneticSwipeCard({
    super.key,
    required this.palette,
    required this.child,
    required this.rightIcon,
    required this.rightColor,
    required this.onSwipeRight,
    required this.confirmDelete,
    required this.onDeleted,
  });

  final Palette palette;
  final Widget child;

  /// Revealed by swiping right (favorite); colour/icon reflect
  /// the action that will happen.
  final IconData rightIcon;
  final Color rightColor;
  final VoidCallback onSwipeRight;

  /// Swipe-left commit gate: show the confirm dialog if that
  /// setting is on; return true to delete.
  final Future<bool> Function() confirmDelete;

  /// Called after fly-out + collapse; remove the note here.
  final VoidCallback onDeleted;

  @override
  State<MagneticSwipeCard> createState() => _MagneticSwipeCardState();
}

class _MagneticSwipeCardState extends State<MagneticSwipeCard>
    with SingleTickerProviderStateMixin {
  double _dx = 0;
  double _width = 320;
  int _detached = 0; // -1 delete side, 0 attached, 1 favorite side
  bool _busy = false; // dialog / fly-out / collapse in progress
  bool _gone = false;

  late final AnimationController _anim =
      AnimationController(vsync: this);
  double _from = 0;
  double _to = 0;
  Curve _curve = Curves.easeOut;

  Palette get p => widget.palette;
  double get _threshold => _width * 0.3 < 96 ? _width * 0.3 : 96;

  @override
  void initState() {
    super.initState();
    _anim.addListener(() {
      if (!mounted) return;
      final t = _curve.transform(_anim.value);
      setState(() => _dx = _from + (_to - _from) * t);
    });
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  Future<void> _animateDx(double to, int millis, Curve curve) async {
    if (Feel.reduceMotion || millis <= 0) {
      if (mounted) setState(() => _dx = to);
      return;
    }
    _from = _dx;
    _to = to;
    _curve = curve;
    _anim.duration = Duration(milliseconds: millis);
    try {
      await _anim.forward(from: 0);
    } catch (_) {
      // Ticker cancelled by a new drag / disposal: the finger or
      // the removal owns the card now.
    }
  }

  void _onDragStart(DragStartDetails _) {
    if (_busy) return;
    _anim.stop();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_busy) return;
    setState(() {
      _dx = (_dx + details.delta.dx)
          .clamp(-_width * 0.85, _width * 0.65);
      final sign = _dx.abs() >= _threshold
          ? (_dx < 0 ? -1 : 1)
          : (_dx.abs() < _threshold * 0.85 ? 0 : _detached);
      if (sign != _detached) {
        if (sign != 0) {
          Feel.detach(); // magnetic moment
        } else {
          Feel.tick(); // re-attached
        }
        _detached = sign;
      }
    });
  }

  Future<void> _springBack() async {
    _detached = 0;
    await _animateDx(0, 420, Curves.easeOutBack);
    if (mounted && _dx.abs() < 0.5) setState(() => _dx = 0);
  }

  Future<void> _commitDelete() async {
    if (_busy) return;
    _busy = true;
    // Settle at the detach point while the confirm dialog (if
    // enabled) is up, so the card waits where it detached.
    await _animateDx(-_threshold, 160, kIosCurve);
    final ok = await widget.confirmDelete();
    if (!mounted) return;
    if (!ok) {
      _busy = false;
      await _springBack();
      return;
    }
    Feel.confirm();
    await _animateDx(-(_width + 32), 240, Curves.easeIn);
    if (!mounted) return;
    setState(() => _gone = true);
    final collapse = Feel.d(Motion.medium);
    if (collapse > Duration.zero) {
      await Future<void>.delayed(collapse);
    }
    if (mounted) widget.onDeleted();
  }

  void _onDragEnd(DragEndDetails details) {
    if (_busy) return;
    final vx = details.velocity.pixelsPerSecond.dx;
    final fling = vx.abs() > 650 && _dx.abs() > 40;
    final commitRight =
        _detached == 1 || (fling && vx > 0 && _dx > 0);
    final commitLeft =
        _detached == -1 || (fling && vx < 0 && _dx < 0);
    if (commitLeft) {
      _commitDelete();
    } else if (commitRight) {
      Feel.thud();
      widget.onSwipeRight();
      _springBack();
    } else {
      _springBack();
    }
  }

  Widget _background() {
    final deleting = _dx < 0;
    final progress =
        (_dx.abs() / _threshold).clamp(0.0, 1.0).toDouble();
    final color = deleting ? p.danger : widget.rightColor;
    final icon =
        deleting ? Icons.delete_outline_rounded : widget.rightIcon;
    final detachedHere =
        _detached != 0 && ((_detached < 0) == deleting);
    return Positioned.fill(
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        alignment:
            deleting ? Alignment.centerRight : Alignment.centerLeft,
        decoration: BoxDecoration(
          color: color.withValues(
              alpha: _dx == 0
                  ? 0
                  : 0.08 + 0.16 * progress + (detachedHere ? 0.08 : 0)),
          borderRadius: BorderRadius.circular(18),
        ),
        child: AnimatedScale(
          scale: Feel.reduceMotion
              ? 1
              : (0.7 + 0.35 * progress) * (detachedHere ? 1.22 : 1),
          duration: Feel.d(Motion.small),
          curve: kSpringCurve,
          child: Icon(icon,
              color: color.withValues(alpha: 0.35 + 0.65 * progress),
              size: 24),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth.isFinite) {
          _width = constraints.maxWidth;
        }
        final progress =
            (_dx.abs() / _threshold).clamp(0.0, 1.0).toDouble();
        final stretch = Feel.reduceMotion
            ? 1.0
            : 1 + 0.035 * progress;
        return AnimatedSize(
          duration: Feel.d(Motion.medium),
          curve: kIosCurve,
          alignment: Alignment.topCenter,
          child: _gone
              ? const SizedBox(width: double.infinity, height: 0)
              : Semantics(
                  customSemanticsActions: <CustomSemanticsAction,
                      VoidCallback>{
                    const CustomSemanticsAction(label: 'Delete'):
                        _commitDelete,
                    const CustomSemanticsAction(
                        label: 'Toggle favorite'): () {
                      Feel.thud();
                      widget.onSwipeRight();
                    },
                  },
                  child: GestureDetector(
                    onHorizontalDragStart: _onDragStart,
                    onHorizontalDragUpdate: _onDragUpdate,
                    onHorizontalDragEnd: _onDragEnd,
                    onHorizontalDragCancel: () {
                      if (!_busy) _springBack();
                    },
                    child: Stack(
                      children: [
                        _background(),
                        Transform.translate(
                          offset: Offset(_dx, 0),
                          child: Transform(
                            alignment: _dx < 0
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            transform: Matrix4.diagonal3Values(
                                stretch, 1, 1),
                            child: AnimatedScale(
                              scale: Feel.reduceMotion
                                  ? 1
                                  : (_detached != 0 ? 1.018 : 1),
                              duration: Feel.d(Motion.small),
                              curve: kSpringCurve,
                              child: widget.child,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        );
      },
    );
  }
}
