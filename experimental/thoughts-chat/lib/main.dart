// Thoughts Chat 0.1.0-experimental — the Thoughts engine with a
// chat-style (WhatsApp-feel) UI. Experimental, non-release,
// side-by-side package com.thoughts.chat. Same on-device data
// formats as Thoughts; experimental extras live in a sidecar
// (experimental.json) so backups stay compatible both ways.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'chat_ui.dart';
import 'experimental.dart';
import 'core.dart';
import 'crypto.dart';
import 'platform.dart';
import 'ui_kit.dart';

const String kVersion = '0.1.0-experimental';

String _decodeUtf8(Uint8List bytes) => utf8.decode(bytes);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Draw behind both system bars; SafeArea keeps content clear and
  // the AnnotatedRegion below only tints the bar icons.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(const ThoughtsApp());
}

class _PaletteTween extends Tween<Palette> {
  _PaletteTween({required Palette begin, required Palette end})
      : super(begin: begin, end: end);
  @override
  Palette lerp(double t) => begin!.lerpTo(end!, t);
}

class ThoughtsApp extends StatefulWidget {
  const ThoughtsApp({super.key});

  @override
  State<ThoughtsApp> createState() => _ThoughtsAppState();
}

class _ThoughtsAppState extends State<ThoughtsApp>
    with WidgetsBindingObserver {
  final AppState state = AppState();
  final GlobalKey<_HomePageState> _homeKey = GlobalKey<_HomePageState>();
  bool _splashDone = false;
  bool _locked = false;
  String? _pendingShared;
  bool _pendingNewThought = false;
  bool _crashShown = false;
  // Previous error handlers, chained (never swallowed) and
  // restored on dispose. Replacing FlutterError.onError outright
  // hid layout errors from the test binding in CI run #20:
  // takeException() saw nothing while frames kept erroring.
  void Function(FlutterErrorDetails)? _prevFlutterOnError;
  bool Function(Object, StackTrace)? _prevDispatcherOnError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PlatformBridge.instance.init();
    PlatformBridge.instance.onSharedText = (text) {
      final home = _homeKey.currentState;
      if (home != null && !_locked) {
        home.applySharedText(text);
      } else {
        _pendingShared = text;
      }
    };
    PlatformBridge.instance.onNewThoughtShortcut = () {
      final home = _homeKey.currentState;
      if (home != null && !_locked) {
        home.focusComposer();
      } else {
        _pendingNewThought = true;
      }
    };
    _prevFlutterOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      state.writeCrash('${details.exception}\n${details.stack}');
      // Chain, don't swallow: in production the previous handler
      // is the default presenter; in tests it is the binding's
      // recorder, so errors surface immediately and named.
      final prev = _prevFlutterOnError;
      if (prev != null) {
        prev(details);
      } else {
        FlutterError.presentError(details);
      }
    };
    _prevDispatcherOnError = ui.PlatformDispatcher.instance.onError;
    ui.PlatformDispatcher.instance.onError = (error, stack) {
      state.writeCrash('$error\n$stack');
      return _prevDispatcherOnError?.call(error, stack) ?? true;
    };
    _boot();
  }

  Future<void> _boot() async {
    await state.load();
    _pendingShared = await PlatformBridge.instance.initialSharedText();
    _pendingNewThought =
        await PlatformBridge.instance.initialNewThought();
    if (state.settings.lockEnabled && state.settings.hasPin) {
      _locked = true;
    }
    await Future<void>.delayed(Feel.d(950));
    if (!mounted) return;
    setState(() => _splashDone = true);
    _deliverPending();
  }

  void _deliverPending() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_locked) return;
      final home = _homeKey.currentState;
      if (home == null) return;
      if (_pendingShared != null) {
        home.applySharedText(_pendingShared!);
        _pendingShared = null;
      }
      if (_pendingNewThought) {
        home.focusComposer();
        _pendingNewThought = false;
      }
      if (!_crashShown && state.crashReport != null) {
        _crashShown = true;
        _showCrashReport(home.context);
      }
    });
  }

  Future<void> _showCrashReport(BuildContext context) async {
    final report = state.crashReport!;
    final p = state.palette;
    await showThoughtsSheet<void>(
      context,
      palette: p,
      initialSize: 0.45,
      builder: (context, scroll) => ListView(
        controller: scroll,
        shrinkWrap: true,
        keyboardDismissBehavior:
            ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
        children: [
          Text('Thoughts closed unexpectedly',
              style: TextStyle(
                  fontFamily: 'serif',
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: p.ink)),
          const SizedBox(height: 10),
          Text(
            'A report was saved. Copy it so the problem can be fixed.',
            style: TextStyle(
                fontFamily: 'sans-serif', fontSize: 14.5, color: p.muted),
          ),
          const SizedBox(height: 20),
          _PrimaryButton(
            palette: p,
            label: 'Copy report',
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: report));
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        ],
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    if (lifecycle == AppLifecycleState.paused) {
      if (state.settings.lockEnabled &&
          state.settings.hasPin &&
          !state.suppressNextLock &&
          _splashDone) {
        setState(() => _locked = true);
      }
    } else if (lifecycle == AppLifecycleState.resumed) {
      state.suppressNextLock = false;
      state.expireDisappearing();
      state.refresh(); // greeting / date may have rolled over
    }
  }

  @override
  void didChangePlatformBrightness() {
    state.refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FlutterError.onError = _prevFlutterOnError;
    ui.PlatformDispatcher.instance.onError = _prevDispatcherOnError;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final target = state.palette;
        return TweenAnimationBuilder<Palette>(
          tween: _PaletteTween(begin: target, end: target),
          duration: Feel.d(Motion.large),
          curve: kIosCurve,
          builder: (context, palette, _) {
            return MaterialApp(
              title: 'Thoughts Chat',
              debugShowCheckedModeBanner: false,
              scrollBehavior: const ThoughtsScrollBehavior(),
              theme: ThemeData(
                // Seed from the chat green so system surfaces
                // (date/time pickers) never fall back to blue.
                colorScheme: ColorScheme.fromSeed(
                  seedColor: palette.accent,
                  brightness:
                      palette.dark ? Brightness.dark : Brightness.light,
                ),
                brightness:
                    palette.dark ? Brightness.dark : Brightness.light,
                scaffoldBackgroundColor: palette.bg,
                fontFamily: 'sans-serif',
                splashFactory: NoSplash.splashFactory,
                highlightColor: Colors.transparent,
                hoverColor: Colors.transparent,
                focusColor: Colors.transparent,
                textSelectionTheme: TextSelectionThemeData(
                  cursorColor: palette.accent,
                  selectionColor: palette.accent.withValues(alpha: 0.25),
                  selectionHandleColor: palette.accent,
                ),
              ),
              home: AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle(
                  statusBarColor: Colors.transparent,
                  // White icons over the deep-green chat header
                  // once home is showing; dark icons on splash.
                  statusBarIconBrightness:
                      _splashDone && state.settings.onboarded
                          ? Brightness.light
                          : (palette.dark
                              ? Brightness.light
                              : Brightness.dark),
                  systemNavigationBarColor: Colors.transparent,
                  systemNavigationBarDividerColor: Colors.transparent,
                  systemNavigationBarContrastEnforced: false,
                  systemNavigationBarIconBrightness:
                      palette.dark ? Brightness.light : Brightness.dark,
                ),
                child: Stack(
                  children: [
                    AnimatedSwitcher(
                      duration: Feel.d(Motion.large),
                      switchInCurve: kIosCurve,
                      switchOutCurve: kIosCurve,
                      transitionBuilder: (child, animation) =>
                          FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween<Offset>(
                                  begin: const Offset(0, 0.015),
                                  end: Offset.zero)
                              .animate(animation),
                          child: child,
                        ),
                      ),
                      child: !_splashDone
                          ? _SplashPage(
                              key: const ValueKey<String>('splash'),
                              palette: palette)
                          : !state.settings.onboarded
                              ? _OnboardingPage(
                                  key: const ValueKey<String>('onboard'),
                                  state: state,
                                  palette: palette,
                                  onDone: _deliverPending,
                                )
                              : HomePage(
                                  key: _homeKey,
                                  state: state,
                                  palette: palette,
                                ),
                    ),
                    AnimatedSwitcher(
                      duration: Feel.d(Motion.medium),
                      switchInCurve: kIosCurve,
                      switchOutCurve: kIosCurve,
                      transitionBuilder: (child, animation) =>
                          FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(
                          scale: Tween<double>(begin: 1.015, end: 1)
                              .animate(animation),
                          child: child,
                        ),
                      ),
                      child: (_locked && _splashDone)
                          ? _LockScreen(
                              key: const ValueKey<String>('lock'),
                              state: state,
                              palette: palette,
                              onUnlocked: () {
                                setState(() => _locked = false);
                                _deliverPending();
                              },
                            )
                          : const SizedBox.shrink(
                              key: ValueKey<String>('unlocked')),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

// ------------------------------------------------------------ splash

class _SplashPage extends StatelessWidget {
  const _SplashPage({super.key, required this.palette});
  final Palette palette;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: palette.bg,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: 1),
              duration: Feel.d(700),
              curve: kSpringCurve,
              builder: (context, t, child) => Opacity(
                opacity: t.clamp(0, 1),
                child: Transform.scale(scale: 0.82 + 0.18 * t, child: child),
              ),
              child: const ThoughtsLogo(size: 84),
            ),
            const SizedBox(height: 26),
            Entrance(
              index: 2,
              child: Text('Thoughts Chat',
                  style: TextStyle(
                      fontFamily: 'serif',
                      fontSize: 36,
                      fontWeight: FontWeight.w600,
                      color: palette.ink)),
            ),
            const SizedBox(height: 8),
            Entrance(
              index: 3,
              child: Text('Your thoughts, as a chat with yourself.',
                  style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 13.5,
                      color: palette.muted)),
            ),
          ],
        ),
      ),
    );
  }
}

// -------------------------------------------------------- onboarding

class _OnboardingPage extends StatefulWidget {
  const _OnboardingPage({
    super.key,
    required this.state,
    required this.palette,
    required this.onDone,
  });
  final AppState state;
  final Palette palette;
  final VoidCallback onDone;

  @override
  State<_OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<_OnboardingPage> {
  final TextEditingController _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _begin() {
    widget.state.settings.name = _name.text.trim();
    widget.state.settings.onboarded = true;
    widget.state.saveSettings();
    Feel.success();
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            keyboardDismissBehavior:
                ScrollViewKeyboardDismissBehavior.onDrag,
            child: ConstrainedBox(
              constraints:
                  BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 40, 28, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Entrance(child: ThoughtsLogo(size: 64)),
              const SizedBox(height: 34),
              Entrance(
                index: 1,
                child: Text(
                  'Chat with yourself.\nKeep every thought.',
                  style: TextStyle(
                    fontFamily: 'serif',
                    fontSize: 34,
                    height: 1.18,
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Entrance(
                index: 2,
                child: Text(
                  'A quiet place to write things down. Everything stays on this device.',
                  style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 15.5,
                      height: 1.4,
                      color: p.muted),
                ),
              ),
              const Spacer(),
              Entrance(
                index: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('What should we call you?',
                        style: TextStyle(
                            fontFamily: 'sans-serif',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: p.muted)),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      style: TextStyle(
                          fontFamily: 'sans-serif',
                          fontSize: 17,
                          color: p.ink),
                      decoration: _fieldDecoration(p, 'Your name'),
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _begin(),
                    ),
                    const SizedBox(height: 16),
                    _PrimaryButton(
                        palette: p, label: 'Begin', onTap: _begin),
                  ],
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
    );
  }
}

InputDecoration _fieldDecoration(Palette p, String hint) {
  return InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(fontFamily: 'sans-serif', color: p.faint),
    filled: true,
    fillColor: p.field,
    contentPadding:
        const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide.none,
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: p.accent.withValues(alpha: 0.55)),
    ),
  );
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.palette,
    required this.label,
    required this.onTap,
  });
  final Palette palette;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      scale: 0.98,
      onTap: onTap,
      child: Container(
        height: 54,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: palette.accent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(label,
            style: TextStyle(
                fontFamily: 'sans-serif',
                fontSize: 16.5,
                fontWeight: FontWeight.w600,
                color: palette.accentOn)),
      ),
    );
  }
}

// -------------------------------------------------------------- home

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.state, required this.palette});
  final AppState state;
  final Palette palette;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0; // 0 notes, 1 settings
  final TextEditingController _search = TextEditingController();
  final TextEditingController _heading = TextEditingController();
  final TextEditingController _body = TextEditingController();
  final FocusNode _bodyFocus = FocusNode();
  final FocusNode _headingFocus = FocusNode();
  final ScrollController _listScroll = ScrollController();
  final ValueNotifier<int> _words = ValueNotifier<int>(0);
  final ValueNotifier<bool> _canSend = ValueNotifier<bool>(false);

  bool _headingOpen = false;
  String? _editingId;
  bool _sendChecked = false;
  int _shakeCount = 0;
  String _query = '';
  bool _favOnly = false;
  bool _pinnedOnly = false;
  bool _headingOnly = false;
  bool _linkOnly = false;
  String? _tagFilter;
  final Set<String> _expanded = <String>{};
  String? _copiedId;
  Timer? _copiedTimer;
  Timer? _sendTimer;
  Timer? _highlightTimer;
  String? _highlightId;

  int _prevTab = 0;
  bool _resurfaceDismissed = false;

  // Experimental chat layer state.
  final FocusNode _searchFocus = FocusNode();
  final Set<String> _selected = <String>{};
  final Set<String> _revealedOnce = <String>{};
  String? _replyToId;
  bool _emojiOpen = false;
  bool _toolbarOpen = false;
  String? _statusOverride;
  Timer? _statusTimer;
  int _matchIndex = 0;
  bool _showScrollFab = false;
  int _unreadBadge = 0;
  int _lastNoteCount = 0;
  double _scrollOffset = 0;
  final Map<String, GlobalKey> _cardKeys = <String, GlobalKey>{};

  AppState get state => widget.state;
  Palette get p => widget.palette;

  @override
  void initState() {
    super.initState();
    final draft = state.draft;
    _heading.text = draft.heading;
    _body.text = draft.body;
    _editingId = draft.editingId;
    _headingOpen = draft.heading.isNotEmpty;
    _updateComposerMeta();
    _body.addListener(_onComposerChanged);
    _heading.addListener(_onComposerChanged);
    _bodyFocus.addListener(() => setState(() {}));
    _lastNoteCount = state.store.notes.length;
    _listScroll.addListener(_onListScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  @override
  void _onListScroll() {
    if (!_listScroll.hasClients) return;
    final pos = _listScroll.position;
    if (!pos.hasContentDimensions) return;
    final away = pos.maxScrollExtent - pos.pixels > 420;
    final count = state.store.notes.length;
    var badge = _unreadBadge;
    if (away && count > _lastNoteCount) {
      badge += count - _lastNoteCount;
    }
    if (!away) badge = 0;
    _lastNoteCount = count;
    if (away != _showScrollFab ||
        badge != _unreadBadge ||
        (pos.pixels - _scrollOffset).abs() > 24) {
      setState(() {
        _showScrollFab = away;
        _unreadBadge = badge;
        _scrollOffset = pos.pixels;
      });
    }
  }

  void _setStatus(String? status, {int seconds = 2}) {
    _statusTimer?.cancel();
    setState(() => _statusOverride = status);
    if (status != null) {
      _statusTimer = Timer(Duration(seconds: seconds), () {
        if (mounted) setState(() => _statusOverride = null);
      });
    }
  }

  @override
  void dispose() {
    _searchFocus.dispose();
    _statusTimer?.cancel();
    _search.dispose();
    _heading.dispose();
    _body.dispose();
    _bodyFocus.dispose();
    _headingFocus.dispose();
    _listScroll.dispose();
    _words.dispose();
    _canSend.dispose();
    _copiedTimer?.cancel();
    _sendTimer?.cancel();
    _highlightTimer?.cancel();
    super.dispose();
  }

  void applySharedText(String text) {
    setState(() {
      _tab = 0;
      _editingId = null;
      _body.text = text.trim();
      _body.selection =
          TextSelection.collapsed(offset: _body.text.length);
    });
    _onComposerChanged();
    _bodyFocus.requestFocus();
    showThoughtsToast(context,
        palette: p, message: 'Shared text is in the composer');
  }

  void focusComposer() {
    setState(() => _tab = 0);
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _bodyFocus.requestFocus());
  }

  void _updateComposerMeta() {
    _words.value = countWords(_body.text);
    _canSend.value = _body.text.trim().isNotEmpty;
  }

  void _onComposerChanged() {
    _updateComposerMeta();
    if (state.exp.typingOn) {
      final typing = _body.text.trim().isNotEmpty;
      if (typing && _statusOverride != 'typing…') {
        _statusTimer?.cancel();
        setState(() => _statusOverride = 'typing…');
      } else if (!typing && _statusOverride == 'typing…') {
        setState(() => _statusOverride = null);
      }
    }
    state.updateDraft(Draft(
      heading: _heading.text,
      body: _body.text,
      editingId: _editingId,
    ));
  }

  void _scrollToBottom() {
    // Scrolling is decoration on top of a save that has already
    // succeeded -- it must never throw back into _submit.
    if (!mounted || !_listScroll.hasClients) return;
    if (_listScroll.positions.length != 1) return;
    final position = _listScroll.position;
    if (!position.hasContentDimensions) return;
    final target = position.maxScrollExtent;
    if ((target - position.pixels).abs() < 0.5) return;
    final duration = Feel.d(Motion.large);
    if (duration == Duration.zero) {
      // Reduce motion. Never animateTo with a zero duration: the
      // DrivenScrollActivity's controller ticks synchronously
      // inside its own constructor, before its late _controller
      // field is assigned, and throws LateInitializationError
      // (on-device crash, 2026-12-27). Jump instead -- instant is
      // exactly what reduce motion asks for.
      position.jumpTo(target);
      return;
    }
    // If the user grabs the list mid-animation the activity is
    // replaced; swallow that completion rather than surfacing it
    // as an unhandled async error.
    _listScroll
        .animateTo(target, duration: duration, curve: kIosCurve)
        .catchError((Object _) {});
  }

  List<Note> get _visible {
    final q = _query.trim().toLowerCase();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    return state.store.notes.where((n) {
      if (state.exp.isHidden(n.id, nowMs)) return false;
      if (_favOnly && !n.favorite) return false;
      if (_pinnedOnly && !n.pinned) return false;
      if (_headingOnly && n.h.isEmpty) return false;
      if (_linkOnly && !n.hasLink) return false;
      if (_tagFilter != null && !n.tags.contains(_tagFilter)) return false;
      if (q.isNotEmpty &&
          !n.h.toLowerCase().contains(q) &&
          !n.b.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();
  }

  bool get _filtering =>
      _query.trim().isNotEmpty ||
      _favOnly ||
      _pinnedOnly ||
      _headingOnly ||
      _linkOnly ||
      _tagFilter != null;

  // ---------------------------------------------------------- actions

  void _submit() {
    final body = _body.text.trim();
    if (body.isEmpty) {
      setState(() => _shakeCount++);
      Feel.thud();
      return;
    }
    final heading = _headingOpen ? _heading.text.trim() : '';
    if (_editingId != null) {
      final n = state.store.find(_editingId!);
      if (n != null) {
        n.h = heading;
        n.b = body;
        n.e = DateTime.now().millisecondsSinceEpoch;
        state.saveNotes();
      }
    } else {
      final added = state.store.add(heading, body);
      if (_replyToId != null) {
        state.exp.quotes[added.id] = _replyToId!;
        state.saveExperimental();
      }
      state.saveNotes();
    }
    _replyToId = null;
    if (body == '007') {
      _setStatus('Licensed to think', seconds: 3);
    } else if (state.exp.typingOn) {
      _setStatus('saved ✓✓');
    }
    _editingId = null;
    _heading.clear();
    _body.clear();
    _headingOpen = false;
    state.clearDraft();
    _updateComposerMeta();
    setState(() {
      _sendChecked = true;
      _query = '';
      _search.clear();
    });
    Feel.success();
    _sendTimer?.cancel();
    _sendTimer = Timer(const Duration(milliseconds: 950), () {
      if (mounted) setState(() => _sendChecked = false);
    });
    state.refresh();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  void _startEdit(Note n) {
    setState(() {
      _tab = 0;
      _editingId = n.id;
      _heading.text = n.h;
      _body.text = n.b;
      _headingOpen = n.h.isNotEmpty;
      _body.selection = TextSelection.collapsed(offset: _body.text.length);
    });
    _onComposerChanged();
    _bodyFocus.requestFocus();
  }

  void _cancelEdit() {
    setState(() {
      _editingId = null;
      _heading.clear();
      _body.clear();
      _headingOpen = false;
    });
    state.clearDraft();
    _updateComposerMeta();
  }

  Future<void> _copyNote(Note n) async {
    await Clipboard.setData(ClipboardData(text: n.plainText));
    Feel.success();
    setState(() => _copiedId = n.id);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _copiedId = null);
    });
  }

  Future<void> _shareNote(Note n) async {
    state.suppressNextLock = true;
    final ok = await PlatformBridge.instance.shareText(n.plainText);
    if (!ok && mounted) {
      showThoughtsToast(context,
          palette: p, message: 'No app can open this share');
    }
  }

  void _toggleFavorite(Note n) {
    n.favorite = !n.favorite;
    state.saveNotes();
    state.refresh();
  }

  void _togglePin(Note n) {
    n.pinned = !n.pinned;
    state.store.sortNotes();
    state.saveNotes();
    state.refresh();
    showThoughtsToast(context,
        palette: p,
        message: n.pinned ? 'Pinned to the top' : 'Unpinned');
  }

  Future<void> _deleteNote(Note n) async {
    if (state.settings.confirmDelete) {
      final ok = await _confirm(
        title: 'Delete this thought?',
        body: 'It moves to Recently deleted in Settings, where you can restore it.',
        action: 'Delete',
        destructive: true,
      );
      if (!ok) return;
    }
    if (_editingId == n.id) _cancelEdit();
    state.store.trashNote(n);
    state.saveNotes();
    state.refresh();
    if (!mounted) return;
    showThoughtsToast(
      context,
      palette: p,
      message: 'Moved to Recently deleted',
      actionLabel: 'Undo',
      onAction: () {
        state.store.undoTrash(n);
        state.saveNotes();
        state.refresh();
      },
    );
  }

  Future<bool> _confirm({
    required String title,
    required String body,
    required String action,
    bool destructive = false,
  }) async {
    final result = await showThoughtsSheet<bool>(
      context,
      palette: p,
      initialSize: 0.38,
      builder: (context, scroll) => ListView(
        controller: scroll,
        shrinkWrap: true,
        keyboardDismissBehavior:
            ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
        children: [
          Text(title,
              style: TextStyle(
                  fontFamily: 'serif',
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: p.ink)),
          const SizedBox(height: 10),
          Text(body,
              style: TextStyle(
                  fontFamily: 'sans-serif',
                  fontSize: 14.5,
                  height: 1.4,
                  color: p.muted)),
          const SizedBox(height: 24),
          Pressable(
            scale: 0.98,
            onTap: () => Navigator.of(context).pop(true),
            child: Container(
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: destructive ? p.danger : p.accent,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(action,
                  style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: destructive ? Colors.white : p.accentOn)),
            ),
          ),
          const SizedBox(height: 10),
          Pressable(
            scale: 0.98,
            onTap: () => Navigator.of(context).pop(false),
            child: Container(
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: p.field,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text('Cancel',
                  style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: p.ink)),
            ),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<String?> _prompt({
    required String title,
    required String hint,
    String initial = '',
    String action = 'Save',
    bool obscure = false,
    bool numeric = false,
    String? subtitle,
  }) {
    final controller = TextEditingController(text: initial);
    return showThoughtsSheet<String>(
      context,
      palette: p,
      initialSize: 0.5,
      builder: (context, scroll) => ListView(
        controller: scroll,
        shrinkWrap: true,
        keyboardDismissBehavior:
            ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
        children: [
          Text(title,
              style: TextStyle(
                  fontFamily: 'serif',
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: p.ink)),
          if (subtitle != null) ...[
            const SizedBox(height: 8),
            Text(subtitle,
                style: TextStyle(
                    fontFamily: 'sans-serif',
                    fontSize: 14,
                    height: 1.4,
                    color: p.muted)),
          ],
          const SizedBox(height: 18),
          TextField(
            controller: controller,
            autofocus: true,
            obscureText: obscure,
            keyboardType:
                numeric ? TextInputType.number : TextInputType.text,
            inputFormatters: numeric
                ? <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly
                  ]
                : null,
            style: TextStyle(
                fontFamily: 'sans-serif', fontSize: 16, color: p.ink),
            decoration: _fieldDecoration(p, hint),
            onSubmitted: (v) => Navigator.of(context).pop(v),
          ),
          const SizedBox(height: 16),
          _PrimaryButton(
            palette: p,
            label: action,
            onTap: () => Navigator.of(context).pop(controller.text),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------- experimental actions

  void _react(Note n, String emoji) {
    if (state.exp.reactions[n.id] == emoji) {
      state.exp.reactions.remove(n.id);
    } else {
      state.exp.reactions[n.id] = emoji;
      Feel.success();
    }
    state.saveExperimental();
  }

  void _startReply(Note n) {
    setState(() {
      _tab = 0;
      _replyToId = n.id;
    });
    _bodyFocus.requestFocus();
  }

  void _jumpToNote(String id) {
    setState(() => _highlightId = id);
    final ctx = _cardKeys[id]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx,
          duration: Feel.d(Motion.large),
          curve: kIosCurve,
          alignment: 0.3);
    }
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _highlightId = null);
    });
  }

  void _toggleSelect(Note n) {
    setState(() {
      if (!_selected.remove(n.id)) _selected.add(n.id);
    });
    Feel.tick();
  }

  List<Note> get _selectedNotes => state.store.notes
      .where((n) => _selected.contains(n.id))
      .toList();

  void _archiveNotes(List<Note> notes, bool archive) {
    for (final n in notes) {
      if (archive) {
        state.exp.archived.add(n.id);
      } else {
        state.exp.archived.remove(n.id);
      }
    }
    state.saveExperimental();
    showThoughtsToast(context,
        palette: p,
        message: archive
            ? '${notes.length} archived'
            : '${notes.length} unarchived');
  }

  Future<void> _disappearingSheet(Note n) async {
    final choice = await showThoughtsSheet<int>(
      context,
      palette: p,
      initialSize: 0.5,
      builder: (context, scroll) {
        Widget row(String label, int hours) => Pressable(
              scale: 0.985,
              onTap: () => Navigator.of(context).pop(hours),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: 24, vertical: 15),
                child: Row(children: [
                  Icon(Icons.timer_outlined, size: 21, color: p.accent),
                  const SizedBox(width: 16),
                  Expanded(
                      child: Text(label,
                          style: TextStyle(
                              fontFamily: 'sans-serif',
                              fontSize: 16,
                              color: p.ink))),
                ]),
              ),
            );
        return ListView(
          controller: scroll,
          shrinkWrap: true,
          padding: const EdgeInsets.only(top: 14, bottom: 28),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 4, 24, 8),
              child: Text('Disappearing thought',
                  style: TextStyle(
                      fontFamily: 'serif',
                      fontSize: 20,
                      fontWeight: FontWeight.w600)),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, 10),
              child: Text(
                  'Moves to Recently deleted when the timer ends. Checked when the app opens.',
                  style: TextStyle(
                      fontFamily: 'sans-serif', fontSize: 13.5)),
            ),
            row('Off', 0),
            row('24 hours', 24),
            row('7 days', 24 * 7),
            row('90 days', 24 * 90),
          ],
        );
      },
    );
    if (choice == null) return;
    if (choice == 0) {
      state.exp.disappearing.remove(n.id);
    } else {
      state.exp.disappearing[n.id] =
          DateTime.now().millisecondsSinceEpoch + choice * 3600 * 1000;
    }
    state.saveExperimental();
    if (mounted) {
      showThoughtsToast(context,
          palette: p,
          message: choice == 0
              ? 'Disappearing off'
              : 'Disappears in ${choice >= 24 * 7 ? '${choice ~/ 24} days' : '$choice hours'}');
    }
  }

  void _messageInfo(Note n) {
    final exp = state.exp;
    showThoughtsSheet<void>(
      context,
      palette: p,
      initialSize: 0.62,
      builder: (context, scroll) {
        Widget infoRow(String label, String value) => Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 24, vertical: 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 118,
                    child: Text(label,
                        style: TextStyle(
                            fontFamily: 'sans-serif',
                            fontSize: 13.5,
                            color: p.muted)),
                  ),
                  Expanded(
                    child: Text(value,
                        style: TextStyle(
                            fontFamily: 'sans-serif',
                            fontSize: 14.5,
                            color: p.ink)),
                  ),
                ],
              ),
            );
        final expiry = exp.disappearing[n.id];
        return ListView(
          controller: scroll,
          shrinkWrap: true,
          padding: const EdgeInsets.only(top: 14, bottom: 28),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 4, 24, 12),
              child: Text('Message info',
                  style: TextStyle(
                      fontFamily: 'serif',
                      fontSize: 20,
                      fontWeight: FontWeight.w600)),
            ),
            infoRow('Sent',
                '${Fmt.day(n.t)} · ${Fmt.clock(n.t)}  ✓✓'),
            if (n.e > 0)
              infoRow('Edited', '${Fmt.day(n.e)} · ${Fmt.clock(n.e)}'),
            infoRow('Words', '${n.wordCount}'),
            infoRow('Characters', '${n.b.length}'),
            infoRow('Reading time', '~${readingSeconds(n.b)} sec'),
            if (n.tags.isNotEmpty)
              infoRow('Tags', n.tags.map((e) => '#$e').join('  ')),
            infoRow('Starred', n.favorite ? 'Yes' : 'No'),
            infoRow('Pinned', n.pinned ? 'Yes' : 'No'),
            if (exp.reactions[n.id] != null)
              infoRow('Reaction', exp.reactions[n.id]!),
            if (expiry != null)
              infoRow('Disappears',
                  '${Fmt.day(expiry)} · ${Fmt.clock(expiry)}'),
            if (exp.viewOnce.contains(n.id))
              infoRow('View once', 'Yes'),
            if (exp.archived.contains(n.id))
              infoRow('Archived', 'Yes'),
          ],
        );
      },
    );
  }

  void _showActions(Note n) {
    showThoughtsSheet<void>(
      context,
      palette: p,
      initialSize: 0.78,
      builder: (context, scroll) {
        Widget row(IconData icon, String label, VoidCallback onTap,
            {bool destructive = false}) {
          return Pressable(
            scale: 0.985,
            onTap: () {
              Navigator.of(context).pop();
              onTap();
            },
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 24, vertical: 13),
              child: Row(
                children: [
                  Icon(icon,
                      size: 21,
                      color: destructive ? p.danger : p.accent),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontFamily: 'sans-serif',
                            fontSize: 16,
                            color: destructive ? p.danger : p.ink)),
                  ),
                ],
              ),
            ),
          );
        }

        return ListView(
          controller: scroll,
          shrinkWrap: true,
          keyboardDismissBehavior:
              ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.only(top: 10, bottom: 28),
          children: [
            if (state.exp.reactionsOn)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final emoji in kReactionChoices)
                      Pressable(
                        scale: 0.88,
                        semanticsLabel: 'React $emoji',
                        onTap: () {
                          Navigator.of(context).pop();
                          _react(n, emoji);
                        },
                        child: AnimatedContainer(
                          duration: Feel.d(Motion.small),
                          curve: kSpringCurve,
                          width: 46,
                          height: 46,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: state.exp.reactions[n.id] == emoji
                                ? p.accent.withValues(alpha: 0.16)
                                : p.field,
                            shape: BoxShape.circle,
                          ),
                          child: Text(emoji,
                              style: const TextStyle(fontSize: 22)),
                        ),
                      ),
                  ],
                ),
              ),
            if (n.h.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
                child: Text(n.h,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontFamily: state.fontFamily,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: p.ink)),
              ),
            row(Icons.reply_rounded, 'Reply', () => _startReply(n)),
            row(Icons.edit_outlined, 'Edit', () => _startEdit(n)),
            row(Icons.copy_outlined, 'Copy', () => _copyNote(n)),
            row(Icons.share_outlined, 'Share', () => _shareNote(n)),
            row(
              n.favorite ? Icons.star_rounded : Icons.star_border_rounded,
              n.favorite ? 'Unstar' : 'Star',
              () => _toggleFavorite(n),
            ),
            row(
              n.pinned
                  ? Icons.push_pin_rounded
                  : Icons.push_pin_outlined,
              n.pinned ? 'Unpin' : 'Pin',
              () => _togglePin(n),
            ),
            row(Icons.check_circle_outline_rounded, 'Select',
                () => _toggleSelect(n)),
            row(Icons.info_outline_rounded, 'Message info',
                () => _messageInfo(n)),
            row(Icons.timer_outlined, 'Disappearing',
                () => _disappearingSheet(n)),
            row(
              Icons.visibility_off_outlined,
              state.exp.viewOnce.contains(n.id)
                  ? 'View once: on'
                  : 'Make view once',
              () {
                if (!state.exp.viewOnce.remove(n.id)) {
                  state.exp.viewOnce.add(n.id);
                }
                state.saveExperimental();
              },
            ),
            row(
              Icons.archive_outlined,
              state.exp.archived.contains(n.id)
                  ? 'Unarchive'
                  : 'Archive',
              () => _archiveNotes(
                  [n], !state.exp.archived.contains(n.id)),
            ),
            row(Icons.delete_outline_rounded, 'Delete',
                () => _deleteNote(n),
                destructive: true),
          ],
        );
      },
    );
  }

  // ------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final keyboardUp = MediaQuery.of(context).viewInsets.bottom > 0;
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _header(),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: AnimatedSwitcher(
                      duration: Feel.d(Motion.medium),
                      switchInCurve: kIosCurve,
                      switchOutCurve: kIosCurve,
                      layoutBuilder: (currentChild, previousChildren) =>
                          Stack(
                        fit: StackFit.expand,
                        alignment: Alignment.topCenter,
                        children: [
                          ...previousChildren,
                          if (currentChild != null) currentChild,
                        ],
                      ),
                      transitionBuilder: (child, animation) {
                        final toSettings = _tab > _prevTab;
                        final isIncoming = child.key ==
                            ValueKey<String>(
                                _tab == 0 ? 'notes' : 'settings');
                        final enterDx = toSettings ? 0.06 : -0.06;
                        if (isIncoming) {
                          return FadeTransition(
                            opacity: CurvedAnimation(
                                parent: animation,
                                curve: const Interval(0.1, 1,
                                    curve: Curves.easeOut)),
                            child: SlideTransition(
                              position: Tween<Offset>(
                                      begin: Offset(enterDx, 0),
                                      end: Offset.zero)
                                  .animate(animation),
                              child: child,
                            ),
                          );
                        }
                        return IgnorePointer(
                          child: FadeTransition(
                            opacity: CurvedAnimation(
                                parent: animation,
                                curve: const Interval(0, 0.6,
                                    curve: Curves.easeIn)),
                            child: SlideTransition(
                              position: Tween<Offset>(
                                      begin: Offset(-enterDx, 0),
                                      end: Offset.zero)
                                  .animate(animation),
                              child: child,
                            ),
                          ),
                        );
                      },
                      child: _tab == 0
                          ? _notesPage(key: const ValueKey<String>('notes'))
                          : KeyedSubtree(
                              key: const ValueKey<String>('settings'),
                              child: _settingsPage(),
                            ),
                    ),
                  ),
                  // Scroll-to-bottom FAB with unread-style badge.
                  Positioned(
                    right: 16,
                    bottom: 92,
                    child: AnimatedScale(
                      scale: _showScrollFab && _tab == 0 ? 1 : 0,
                      duration: Feel.d(Motion.small),
                      curve: kSpringCurve,
                      child: Pressable(
                        semanticsLabel: 'Scroll to bottom',
                        scale: 0.92,
                        onTap: _scrollToBottom,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: p.surface,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(
                                        alpha: p.dark ? 0.35 : 0.16),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  color: p.muted,
                                  size: 26),
                            ),
                            if (_unreadBadge > 0)
                              Positioned(
                                top: -5,
                                right: -5,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: p.send,
                                    borderRadius:
                                        BorderRadius.circular(10),
                                  ),
                                  child: Text('$_unreadBadge',
                                      style: const TextStyle(
                                          fontFamily: 'sans-serif',
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white)),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            AnimatedSize(
              duration: Feel.d(Motion.small),
              curve: kIosCurve,
              child: keyboardUp && _tab == 0
                  ? const SizedBox(width: double.infinity)
                  : _tabBar(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    if (_selected.isNotEmpty) return _selectionBar();
    final settings = state.settings;
    final name = settings.name.trim();
    final title = name.isEmpty ? 'Thoughts Chat' : name;
    final greetingName = settings.greetingShowName ? settings.name : '';
    final greeting =
        resolveGreeting(settings.greetingPeriods, greetingName);
    final status = _statusOverride ??
        (settings.greetingShowDate
            ? '$greeting · only on this device'
            : 'only on this device');
    // Gentle parallax: avatar settles slightly as the chat scrolls.
    final shrink = (_scrollOffset / 220).clamp(0.0, 1.0);
    final avatarSize = 42 - 6 * shrink;
    return Container(
      color: p.header,
      padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
      child: Row(
        children: [
          Pressable(
            semanticsLabel: 'Chat profile',
            scale: 0.94,
            onTap: () => pushThoughtsPage(
                context, _profilePage()),
            onLongPress: () {
              if (!state.exp.devUnlocked) {
                state.exp.devUnlocked = true;
                state.saveExperimental();
                showThoughtsToast(context,
                    palette: p,
                    message: 'Developer playground unlocked');
              } else {
                pushThoughtsPage(context, _devPage());
              }
              Feel.success();
            },
            child: Container(
              width: avatarSize,
              height: avatarSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: p.headerInk.withValues(alpha: 0.22),
                shape: BoxShape.circle,
              ),
              child: Text(
                String.fromCharCode(title.runes.first).toUpperCase(),
                style: TextStyle(
                  fontFamily: 'sans-serif',
                  fontSize: 18 - 2 * shrink,
                  fontWeight: FontWeight.w600,
                  color: p.headerInk,
                ),
              ),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Pressable(
              semanticsLabel: 'Chat profile',
              scale: 0.99,
              onTap: () =>
                  pushThoughtsPage(context, _profilePage()),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: fontFamilyFor(settings.greetingFont,
                          customFamily: state.customFontLoaded
                              ? settings.customFontFamily
                              : ''),
                      fontSize: 17.5,
                      fontWeight: FontWeight.w600,
                      color: p.headerInk,
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: Feel.d(Motion.micro),
                    child: Text(
                      status,
                      key: ValueKey<String>(status),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: 12.5,
                        color: p.headerInk.withValues(alpha: 0.82),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Pressable(
            semanticsLabel: 'Search in chat',
            scale: 0.92,
            onTap: () {
              setState(() {
                _prevTab = _tab;
                _tab = 0;
              });
              WidgetsBinding.instance.addPostFrameCallback(
                  (_) => _searchFocus.requestFocus());
            },
            child: SizedBox(
              width: 44,
              height: 44,
              child: Icon(Icons.search_rounded,
                  size: 23, color: p.headerInk),
            ),
          ),
          Pressable(
            semanticsLabel: 'More options',
            scale: 0.92,
            onTap: () => _overflowSheet(),
            child: SizedBox(
              width: 44,
              height: 44,
              child: Icon(Icons.more_vert_rounded,
                  size: 23, color: p.headerInk),
            ),
          ),
        ],
      ),
    );
  }

  void _overflowSheet() {
    showThoughtsSheet<void>(
      context,
      palette: p,
      initialSize: 0.55,
      builder: (context, scroll) {
        Widget row(IconData icon, String label, VoidCallback onTap) =>
            Pressable(
              scale: 0.985,
              onTap: () {
                Navigator.of(context).pop();
                onTap();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: 24, vertical: 14),
                child: Row(children: [
                  Icon(icon, size: 21, color: p.accent),
                  const SizedBox(width: 16),
                  Expanded(
                      child: Text(label,
                          style: TextStyle(
                              fontFamily: 'sans-serif',
                              fontSize: 16,
                              color: p.ink))),
                ]),
              ),
            );
        return ListView(
          controller: scroll,
          shrinkWrap: true,
          padding: const EdgeInsets.only(top: 12, bottom: 28),
          children: [
            row(Icons.person_outline_rounded, 'Chat profile',
                () => pushThoughtsPage(context, _profilePage())),
            row(Icons.star_border_rounded, 'Starred messages',
                () => pushThoughtsPage(
                    context, _noteListPage('Starred messages',
                        state.store.notes
                            .where((n) => n.favorite)
                            .toList()))),
            row(Icons.archive_outlined, 'Archived',
                () => pushThoughtsPage(
                    context, _noteListPage('Archived',
                        state.store.notes
                            .where((n) =>
                                state.exp.archived.contains(n.id))
                            .toList(),
                        archivedView: true))),
            row(Icons.schedule_rounded, 'Scheduled',
                () => pushThoughtsPage(
                    context, _noteListPage('Scheduled',
                        state.store.notes
                            .where((n) =>
                                state.exp.scheduled.containsKey(n.id))
                            .toList(),
                        scheduledView: true))),
            row(Icons.wallpaper_rounded, 'Wallpaper & themes',
                () => _wallpaperSheet()),
            row(Icons.settings_outlined, 'Settings', () {
              setState(() {
                _prevTab = _tab;
                _tab = 1;
              });
            }),
          ],
        );
      },
    );
  }

  Widget _selectionBar() {
    Widget action(IconData icon, String label, VoidCallback onTap) =>
        Pressable(
          semanticsLabel: label,
          scale: 0.92,
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, size: 22, color: p.headerInk),
          ),
        );
    return Container(
      color: p.header,
      padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
      child: Row(
        children: [
          action(Icons.close_rounded, 'Clear selection',
              () => setState(_selected.clear)),
          Expanded(
            child: Text(
              '${_selected.length} selected',
              style: TextStyle(
                fontFamily: 'sans-serif',
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: p.headerInk,
              ),
            ),
          ),
          action(Icons.star_border_rounded, 'Star selected', () {
            for (final n in _selectedNotes) {
              n.favorite = true;
            }
            state.saveNotes();
            setState(_selected.clear);
            state.refresh();
          }),
          action(Icons.copy_outlined, 'Copy selected', () async {
            final text =
                _selectedNotes.map((n) => n.plainText).join('\n\n');
            await Clipboard.setData(ClipboardData(text: text));
            Feel.success();
            setState(_selected.clear);
          }),
          action(Icons.share_outlined, 'Share selected', () async {
            final text =
                _selectedNotes.map((n) => n.plainText).join('\n\n');
            state.suppressNextLock = true;
            await PlatformBridge.instance.shareText(text);
            setState(_selected.clear);
          }),
          action(Icons.archive_outlined, 'Archive selected', () {
            final notes = _selectedNotes;
            setState(_selected.clear);
            _archiveNotes(notes, true);
          }),
          action(Icons.delete_outline_rounded, 'Delete selected',
              () async {
            final notes = _selectedNotes;
            if (state.settings.confirmDelete) {
              final ok = await _confirm(
                title: 'Delete ${notes.length} thoughts?',
                body:
                    'They move to Recently deleted, where you can restore them.',
                action: 'Delete',
                destructive: true,
              );
              if (!ok) return;
            }
            for (final n in notes) {
              state.store.trashNote(n);
            }
            state.saveNotes();
            setState(_selected.clear);
            state.refresh();
          }),
        ],
      ),
    );
  }

  Widget _tabBar() {
    Widget tab(int index, IconData icon, String label) {
      final selected = _tab == index;
      return Expanded(
        child: Pressable(
          scale: 0.94,
          semanticsLabel: label,
          selected: selected,
          onTap: () {
            if (_tab == index) return;
            setState(() {
              _prevTab = _tab;
              _tab = index;
            });
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: Feel.d(Motion.small),
                  curve: kIosCurve,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 20, vertical: 5),
                  decoration: BoxDecoration(
                    color: selected
                        ? p.accent.withValues(alpha: 0.14)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(icon,
                      size: 23, color: selected ? p.accent : p.faint),
                ),
                const SizedBox(height: 3),
                Text(label,
                    style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: 11.5,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w400,
                        color: selected ? p.accent : p.faint)),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(top: BorderSide(color: p.line)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            tab(0, Icons.chat_bubble_outline_rounded, 'Chats'),
            tab(1, Icons.settings_outlined, 'Settings'),
          ],
        ),
      ),
    );
  }

  Widget _notesPage({required Key key}) {
    return ChatWallpaper(
      key: key,
      palette: p,
      style: state.exp.wallpaperStyle,
      child: Column(
        children: [
          _searchTools(),
          _filterChips(),
          _matchBar(),
          Expanded(child: _notesList()),
          _composer(),
        ],
      ),
    );
  }

  /// Search-in-chat navigation: counter + jump between matches.
  Widget _matchBar() {
    final q = _query.trim();
    if (q.isEmpty) return const SizedBox.shrink();
    final matches = _visible;
    final total = matches.length;
    final current = total == 0 ? 0 : (_matchIndex % total) + 1;
    void jump(int delta) {
      if (total == 0) return;
      setState(() => _matchIndex = (_matchIndex + delta) % total);
      _jumpToNote(matches[_matchIndex % total].id);
      Feel.tick();
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(14, 2, 14, 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.dark ? 0.3 : 0.08),
            blurRadius: 6,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 17, color: p.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              total == 0
                  ? 'No matches for "$q"'
                  : 'Match $current of $total',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontFamily: 'sans-serif',
                  fontSize: 13.5,
                  color: p.ink),
            ),
          ),
          Pressable(
            semanticsLabel: 'Previous match',
            scale: 0.9,
            onTap: () => jump(-1),
            child: SizedBox(
              width: 40,
              height: 36,
              child: Icon(Icons.keyboard_arrow_up_rounded,
                  color: p.muted),
            ),
          ),
          Pressable(
            semanticsLabel: 'Next match',
            scale: 0.9,
            onTap: () => jump(1),
            child: SizedBox(
              width: 40,
              height: 36,
              child: Icon(Icons.keyboard_arrow_down_rounded,
                  color: p.muted),
            ),
          ),
        ],
      ),
    );
  }

  Widget _searchTools() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 6, 4),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 48,
              child: TextField(
                controller: _search,
                focusNode: _searchFocus,
                style: TextStyle(
                    fontFamily: 'sans-serif', fontSize: 14.5, color: p.ink),
                decoration: InputDecoration(
                  hintText: 'Search thoughts',
                  hintStyle:
                      TextStyle(fontFamily: 'sans-serif', color: p.faint),
                  prefixIcon: Icon(Icons.search_rounded,
                      size: 20, color: p.faint),
                  suffixIcon: AnimatedSwitcher(
                    duration: Feel.d(Motion.micro),
                    transitionBuilder: (child, animation) =>
                        ScaleTransition(
                      scale: animation,
                      child: FadeTransition(
                          opacity: animation, child: child),
                    ),
                    child: _query.isEmpty
                        ? const SizedBox(
                            key: ValueKey<String>('no-clear'),
                            width: 18,
                            height: 18)
                        : Pressable(
                            key: const ValueKey<String>('clear'),
                            semanticsLabel: 'Clear search',
                            onTap: () {
                              _search.clear();
                              setState(() => _query = '');
                            },
                            child: Icon(Icons.close_rounded,
                                size: 18, color: p.faint),
                          ),
                  ),
                  filled: true,
                  fillColor: p.field,
                  contentPadding: EdgeInsets.zero,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide:
                        BorderSide(color: p.accent.withValues(alpha: 0.55)),
                  ),
                ),
                textInputAction: TextInputAction.search,
                onChanged: (v) => setState(() {
                  _query = v;
                  _matchIndex = 0;
                }),
                onSubmitted: (_) =>
                    FocusScope.of(context).unfocus(),
              ),
            ),
          ),
          Pressable(
            semanticsLabel:
                _favOnly ? 'Showing favorites' : 'Show favorites',
            onTap: () => setState(() => _favOnly = !_favOnly),
            child: SizedBox(
              width: 52,
              height: 48,
              child: Center(
                child: PopIcon(
                  icon: _favOnly
                      ? Icons.star_rounded
                      : Icons.star_border_rounded,
                  active: _favOnly,
                  activeColor: p.accent,
                  inactiveColor: p.faint,
                  size: 26,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChips() {
    final tags = state.store.allTags;
    final show = _filtering || tags.isNotEmpty;
    return AnimatedSize(
      duration: Feel.d(Motion.small),
      curve: kIosCurve,
      alignment: Alignment.topCenter,
      child: !show
          ? const SizedBox(width: double.infinity)
          : SizedBox(
      height: 42,
      child: ListView(
        key: const PageStorageKey<String>('filter-chips'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
        children: [
          FilterChipPill(
            palette: p,
            label: 'Pinned',
            selected: _pinnedOnly,
            onTap: () => setState(() => _pinnedOnly = !_pinnedOnly),
          ),
          const SizedBox(width: 8),
          FilterChipPill(
            palette: p,
            label: 'Has heading',
            selected: _headingOnly,
            onTap: () => setState(() => _headingOnly = !_headingOnly),
          ),
          const SizedBox(width: 8),
          FilterChipPill(
            palette: p,
            label: 'Has link',
            selected: _linkOnly,
            onTap: () => setState(() => _linkOnly = !_linkOnly),
          ),
          for (final tag in tags) ...[
            const SizedBox(width: 8),
            FilterChipPill(
              palette: p,
              label: '#$tag',
              selected: _tagFilter == tag,
              onTap: () => setState(
                  () => _tagFilter = _tagFilter == tag ? null : tag),
            ),
          ],
          if (_filtering) ...[
            const SizedBox(width: 8),
            FilterChipPill(
              palette: p,
              label: 'Clear all',
              selected: false,
              onTap: () => setState(() {
                _query = '';
                _search.clear();
                _favOnly = false;
                _pinnedOnly = false;
                _headingOnly = false;
                _linkOnly = false;
                _tagFilter = null;
              }),
            ),
          ],
        ],
      ),
          ),
    );
  }

  Widget _notesList() {
    final visible = _visible;
    return AnimatedSwitcher(
      duration: Feel.d(Motion.medium),
      switchInCurve: kIosCurve,
      switchOutCurve: kIosCurve,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
                  begin: const Offset(0, 0.012), end: Offset.zero)
              .animate(animation),
          child: child,
        ),
      ),
      child: visible.isEmpty ? _emptyNotes() : _notesListView(visible),
    );
  }

  Widget _emptyNotes() {
      return Center(
        key: const ValueKey<String>('empty-notes'),
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.chat_bubble_outline_rounded, size: 36, color: p.faint),
              const SizedBox(height: 16),
              Text(
                _filtering ? 'Nothing matches' : 'Nothing here yet',
                style: TextStyle(
                    fontFamily: 'serif',
                    fontSize: 23,
                    fontStyle: FontStyle.italic,
                    color: p.ink),
              ),
              const SizedBox(height: 10),
              Text(
                _filtering
                    ? 'Try a different search or clear the filters.'
                    : 'Send yourself a thought below.\nLong-press any bubble to react, reply or delete.',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontFamily: 'sans-serif',
                    fontSize: 14,
                    height: 1.4,
                    color: p.muted),
              ),
            ],
          ),
        ),
      );
  }

  Widget _notesListView(List<Note> visible) {
    final resurface = _filtering ? null : state.store.resurface();
    final showResurface =
        resurface != null && visible.any((n) => n.id == resurface.id);
    // Pinned thoughts stay fixed at the top while the rest scroll
    // beneath them -- pinning means "always in sight", not merely
    // "sorted first". In the Pinned-only filter view everything
    // visible is pinned, so it all goes in the normal scrolling
    // list instead of a capped section (no duplication).
    final pinned = _pinnedOnly
        ? const <Note>[]
        : visible.where((n) => n.pinned).toList();
    final scrolling = _pinnedOnly
        ? visible
        : visible.where((n) => !n.pinned).toList();
    return LayoutBuilder(
      builder: (context, constraints) {
        // Cap the pinned section so many pinned thoughts can never
        // eat the screen; beyond the cap it scrolls internally.
        final pinnedCap =
            (constraints.maxHeight * 0.42).clamp(150.0, 340.0);
        return Column(
          children: [
            AnimatedSize(
              duration: Feel.d(Motion.medium),
              curve: kIosCurve,
              alignment: Alignment.topCenter,
              child: pinned.isEmpty
                  ? const SizedBox(width: double.infinity)
                  : _pinnedSection(pinned, pinnedCap),
            ),
            Expanded(
              child: ListView.builder(
                key: const PageStorageKey<String>('notes-list'),
                controller: _listScroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                cacheExtent: 900,
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
                itemCount: scrolling.length + (showResurface ? 1 : 0) + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    // System notice, like the encryption pill.
                    return ChatChip(
                      palette: p,
                      icon: Icons.lock_rounded,
                      label:
                          'Thoughts are stored only on this device',
                    );
                  }
                  final i = index - 1;
                  if (showResurface && i == 0) {
                    return AnimatedSize(
                      duration: Feel.d(Motion.medium),
                      curve: kIosCurve,
                      alignment: Alignment.topCenter,
                      child: _resurfaceDismissed
                          ? const SizedBox(width: double.infinity)
                          : Entrance(
                              id: 'resurface-${resurface.id}',
                              child: _resurfaceCard(resurface)),
                    );
                  }
                  final noteIndex = i - (showResurface ? 1 : 0);
                  final note = scrolling[noteIndex];
                  final prev =
                      noteIndex > 0 ? scrolling[noteIndex - 1] : null;
                  final showChip =
                      prev == null || !Fmt.sameDay(prev.t, note.t);
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (showChip)
                        ChatChip(
                            palette: p, label: Fmt.day(note.t)),
                      Entrance(
                        key: ValueKey<String>('entrance-${note.id}'),
                        index: index,
                        id: note.id,
                        child: RepaintBoundary(child: _noteCard(note)),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  /// Pinned-message bar: fixed under the search tools while the
  /// chat scrolls beneath, capped with internal scrolling.
  Widget _pinnedSection(List<Note> pinned, double maxHeight) {
    return Container(
      key: const ValueKey<String>('pinned-section'),
      margin: const EdgeInsets.fromLTRB(14, 2, 14, 6),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.dark ? 0.3 : 0.08),
            blurRadius: 6,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      // mainAxisSize.min is load-bearing (unbounded height inside
      // AnimatedSize; see git history / CI run #20).
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
            child: Row(
              children: [
                Container(
                  width: 3.5,
                  height: 16,
                  decoration: BoxDecoration(
                    color: p.accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.push_pin_rounded, size: 14, color: p.accent),
                const SizedBox(width: 5),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: Text(
                    pinned.length > 1
                        ? 'Pinned messages · ${pinned.length}'
                        : 'Pinned message',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: p.accent),
                  ),
                ),
              ],
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: ListView.builder(
              key: const PageStorageKey<String>('pinned-list'),
              shrinkWrap: true,
              keyboardDismissBehavior:
                  ScrollViewKeyboardDismissBehavior.onDrag,
              cacheExtent: 900,
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
              itemCount: pinned.length,
              itemBuilder: (context, index) {
                final note = pinned[index];
                return Entrance(
                  key: ValueKey<String>('entrance-${note.id}'),
                  index: index,
                  id: note.id,
                  child: RepaintBoundary(child: _noteCard(note)),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _resurfaceCard(Note n) {
    final onThisDay = state.store.isOnThisDay(n);
    return Center(
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        constraints: const BoxConstraints(maxWidth: 340),
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        decoration: BoxDecoration(
          color: p.dark
              ? const Color(0xFF182229)
              : const Color(0xFFFDF3C6),
          borderRadius: BorderRadius.circular(10),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: p.dark ? 0.3 : 0.10),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.history_rounded,
                size: 16,
                color: p.dark ? p.muted : const Color(0xFF54656F)),
            const SizedBox(width: 8),
            Expanded(
              child: Pressable(
                scale: 0.99,
                onTap: () => _jumpToNote(n.id),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${onThisDay ? 'On this day' : 'Revisit'} · ${Fmt.day(n.t)}',
                      style: TextStyle(
                          fontFamily: 'sans-serif',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: p.dark
                              ? p.muted
                              : const Color(0xFF54656F)),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      n.h.isNotEmpty ? n.h : n.b,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontFamily: 'sans-serif',
                          fontSize: 13.5,
                          height: 1.35,
                          color: p.dark
                              ? p.ink
                              : const Color(0xFF3B4A54)),
                    ),
                  ],
                ),
              ),
            ),
            Pressable(
              semanticsLabel: 'Dismiss',
              onTap: () => setState(() => _resurfaceDismissed = true),
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: Icon(Icons.close_rounded,
                    size: 16, color: p.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pollBubble(Note n, Poll poll) {
    final total = poll.total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(Icons.poll_rounded, size: 17, color: p.accent),
            const SizedBox(width: 6),
            Expanded(
              child: Text(poll.question,
                  style: TextStyle(
                      fontFamily: state.fontFamily,
                      fontSize: state.settings.size + 1.0,
                      fontWeight: FontWeight.w600,
                      color: p.ink)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(total == 0 ? 'Tap an option to vote' : '$total vote${total == 1 ? '' : 's'}',
            style: TextStyle(
                fontFamily: 'sans-serif',
                fontSize: 12,
                color: p.muted)),
        const SizedBox(height: 8),
        for (var i = 0; i < poll.options.length; i++) ...[
          Pressable(
            scale: 0.99,
            semanticsLabel: 'Vote ${poll.options[i]}',
            onTap: () {
              poll.vote(i);
              state.saveExperimental();
              Feel.thud();
            },
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: p.surface.withValues(alpha: p.dark ? 0.25 : 0.55),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        poll.myVote == i
                            ? Icons.check_circle_rounded
                            : Icons.circle_outlined,
                        size: 18,
                        color: poll.myVote == i ? p.accent : p.muted,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(poll.options[i],
                            style: TextStyle(
                                fontFamily: 'sans-serif',
                                fontSize: 14.5,
                                color: p.ink)),
                      ),
                      if (total > 0)
                        Text(
                          '${((poll.votes[i] ?? 0) / total * 100).round()}%',
                          style: TextStyle(
                              fontFamily: 'sans-serif',
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: p.muted),
                        ),
                    ],
                  ),
                  if (total > 0) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: (poll.votes[i] ?? 0) / total,
                        minHeight: 5,
                        backgroundColor:
                            p.ink.withValues(alpha: 0.10),
                        valueColor:
                            AlwaysStoppedAnimation<Color>(p.accent),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
        ],
      ],
    );
  }

  Widget _noteCard(Note n) {
    final settings = state.settings;
    final exp = state.exp;
    final long = estimateLines(n.b) > 12;
    final expanded = _expanded.contains(n.id);
    final baseStyle = TextStyle(
      fontFamily: state.fontFamily,
      fontSize: settings.size.toDouble(),
      height: 1.38,
      color: p.ink,
    );
    final cardKey = _cardKeys.putIfAbsent(n.id, () => GlobalKey());
    final highlighted = _highlightId == n.id;
    final selected = _selected.contains(n.id);
    final selecting = _selected.isNotEmpty;
    final poll = exp.polls[n.id];
    final quotedId = exp.quotes[n.id];
    final quoted = quotedId == null ? null : state.store.find(quotedId);
    final viewOnce = exp.viewOnce.contains(n.id);
    final revealed = _revealedOnce.contains(n.id);
    final reaction = exp.reactions[n.id];
    final maxBubble = MediaQuery.of(context).size.width * 0.84;

    Widget bubbleBody() {
      if (viewOnce && !revealed) {
        return Pressable(
          semanticsLabel: 'View once thought',
          onTap: () {
            setState(() => _revealedOnce.add(n.id));
            Feel.thud();
          },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.accent.withValues(alpha: 0.18),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.visibility_off_outlined,
                    size: 18, color: p.accent),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('View once',
                      style: TextStyle(
                          fontFamily: 'sans-serif',
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: p.ink)),
                  Text('Tap to view · then it is gone',
                      style: TextStyle(
                          fontFamily: 'sans-serif',
                          fontSize: 12,
                          color: p.muted)),
                ],
              ),
            ],
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (quoted != null)
            Pressable(
              scale: 0.99,
              semanticsLabel: 'Quoted thought',
              onTap: () => _jumpToNote(quoted.id),
              child: Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 6),
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: p.ink.withValues(alpha: p.dark ? 0.18 : 0.06),
                  borderRadius: BorderRadius.circular(7),
                  border: Border(
                      left: BorderSide(color: p.accent, width: 3.5)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      settings.name.trim().isEmpty
                          ? 'You'
                          : settings.name.trim(),
                      style: TextStyle(
                          fontFamily: 'sans-serif',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: p.accent),
                    ),
                    Text(
                      quoted.h.isNotEmpty ? quoted.h : quoted.b,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontFamily: 'sans-serif',
                          fontSize: 13,
                          color: p.muted),
                    ),
                  ],
                ),
              ),
            ),
          if (poll != null)
            _pollBubble(n, poll)
          else if (isSingleEmoji(n.b) && n.h.isEmpty)
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0.6, end: 1),
              duration: Feel.d(Motion.entrance),
              curve: kSpringCurve,
              builder: (context, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: Text(n.b.trim(),
                  style: const TextStyle(fontSize: 54, height: 1.15)),
            )
          else ...[
            if (n.h.isNotEmpty) ...[
              Text(
                n.h,
                style: TextStyle(
                  fontFamily: state.fontFamily,
                  fontSize: settings.size + 1.5,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                  color: p.ink,
                ),
              ),
              const SizedBox(height: 3),
            ],
            AnimatedSize(
              duration: Feel.d(Motion.entrance),
              curve: kIosCurve,
              alignment: Alignment.topCenter,
              child: ChatRichText(
                text: n.b,
                palette: p,
                baseStyle: baseStyle,
                markdown: settings.markdown,
                highlight: _query,
                maxLines: long && !expanded ? 12 : null,
                onLink: (url) async {
                  state.suppressNextLock = true;
                  final ok =
                      await PlatformBridge.instance.openUrl(url);
                  if (!ok && mounted) {
                    showThoughtsToast(context,
                        palette: p,
                        message: 'No app can open this link');
                  }
                },
                onToggleChecklist: (index) {
                  n.b = toggleChecklist(n.b, index);
                  n.e = DateTime.now().millisecondsSinceEpoch;
                  state.saveNotes();
                  state.refresh();
                  Feel.tick();
                },
              ),
            ),
            if (long)
              Pressable(
                onTap: () => setState(() {
                  if (expanded) {
                    _expanded.remove(n.id);
                  } else {
                    _expanded.add(n.id);
                  }
                }),
                child: Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 2),
                  child: Text(
                    expanded ? 'Read less' : 'Read more',
                    style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: p.accent),
                  ),
                ),
              ),
          ],
          if (viewOnce && revealed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Pressable(
                scale: 0.97,
                semanticsLabel: 'Close view once thought',
                onTap: () {
                  exp.viewOnce.remove(n.id);
                  _revealedOnce.remove(n.id);
                  state.store.trashNote(n);
                  state.saveNotes();
                  state.saveExperimental();
                  showThoughtsToast(context,
                      palette: p,
                      message: 'View-once thought closed');
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: p.accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text('Close & delete',
                      style: TextStyle(
                          fontFamily: 'sans-serif',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: p.accent)),
                ),
              ),
            ),
        ],
      );
    }

    return MagneticSwipeCard(
      key: ValueKey<String>('swipe-${n.id}'),
      palette: p,
      rightIcon: n.favorite
          ? Icons.star_border_rounded
          : Icons.star_rounded,
      rightColor: p.accent,
      onSwipeRight: () => _toggleFavorite(n),
      confirmDelete: () async {
        if (!settings.confirmDelete) return true;
        return _confirm(
          title: 'Delete this thought?',
          body: 'It moves to Recently deleted in Settings, where you can restore it.',
          action: 'Delete',
          destructive: true,
        );
      },
      onDeleted: () {
        if (_editingId == n.id) _cancelEdit();
        state.store.trashNote(n);
        state.saveNotes();
        state.refresh();
        if (!mounted) return;
        showThoughtsToast(
          context,
          palette: p,
          message: 'Moved to Recently deleted',
          actionLabel: 'Undo',
          onAction: () {
            state.store.undoTrash(n);
            state.saveNotes();
            state.refresh();
          },
        );
      },
      child: Container(
        key: cardKey,
        margin: const EdgeInsets.only(bottom: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (selecting)
              Padding(
                padding: const EdgeInsets.only(top: 10, right: 2),
                child: AnimatedContainer(
                  duration: Feel.d(Motion.small),
                  curve: kSpringCurve,
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: selected ? p.send : Colors.transparent,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? p.send : p.muted,
                      width: 1.8,
                    ),
                  ),
                  child: selected
                      ? const Icon(Icons.check_rounded,
                          size: 15, color: Colors.white)
                      : null,
                ),
              ),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxBubble),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        top: 0,
                        right: -7,
                        child: BubbleTail(color: p.bubble),
                      ),
                      Pressable(
                        scale: 0.99,
                        onTap: () {
                          if (selecting) {
                            _toggleSelect(n);
                          } else if (!(viewOnce && !revealed)) {
                            _showActions(n);
                          }
                        },
                        onLongPress: () => _showActions(n),
                        child: AnimatedContainer(
                          duration: Feel.d(Motion.medium),
                          curve: kIosCurve,
                          margin: EdgeInsets.only(
                              bottom: reaction != null ? 13 : 0),
                          padding:
                              const EdgeInsets.fromLTRB(10, 7, 8, 4),
                          decoration: BoxDecoration(
                            color: selected
                                ? Color.lerp(p.bubble, p.send, 0.22)
                                : p.bubble,
                            borderRadius: const BorderRadius.only(
                              topLeft: Radius.circular(9),
                              topRight: Radius.circular(2),
                              bottomLeft: Radius.circular(9),
                              bottomRight: Radius.circular(9),
                            ),
                            border: highlighted
                                ? Border.all(color: p.accent, width: 1.6)
                                : null,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                    alpha: p.dark ? 0.28 : 0.13),
                                blurRadius: 3,
                                offset: const Offset(0, 1),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment:
                                CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              bubbleBody(),
                              const SizedBox(height: 2),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (n.pinned)
                                    Padding(
                                      padding:
                                          const EdgeInsets.only(right: 4),
                                      child: Icon(
                                          Icons.push_pin_rounded,
                                          size: 12,
                                          color: p.muted),
                                    ),
                                  if (exp.disappearing[n.id] != null)
                                    Padding(
                                      padding:
                                          const EdgeInsets.only(right: 4),
                                      child: Icon(Icons.timer_outlined,
                                          size: 12, color: p.muted),
                                    ),
                                  Text(
                                    '${n.wordCount}w',
                                    style: TextStyle(
                                        fontFamily: 'sans-serif',
                                        fontSize: 10.5,
                                        color: p.muted),
                                  ),
                                  const SizedBox(width: 2),
                                  Pressable(
                                    semanticsLabel: n.favorite
                                        ? 'Remove favorite'
                                        : 'Add favorite',
                                    onTap: () => _toggleFavorite(n),
                                    child: SizedBox(
                                      width: 30,
                                      height: 26,
                                      child: Center(
                                        child: PopIcon(
                                          icon: n.favorite
                                              ? Icons.star_rounded
                                              : Icons
                                                  .star_border_rounded,
                                          active: n.favorite,
                                          activeColor: p.accent,
                                          inactiveColor: p.muted,
                                          size: 16,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Pressable(
                                    semanticsLabel: 'Copy thought',
                                    onTap: () => _copyNote(n),
                                    child: SizedBox(
                                      width: 30,
                                      height: 26,
                                      child: Center(
                                        child: MorphCheckIcon(
                                          icon: Icons.copy_outlined,
                                          checked: _copiedId == n.id,
                                          color: _copiedId == n.id
                                              ? p.accent
                                              : p.muted,
                                          size: 15,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    settings.showTime
                                        ? Fmt.clock(n.t)
                                        : Fmt.day(n.t),
                                    style: TextStyle(
                                        fontFamily: 'sans-serif',
                                        fontSize: 11,
                                        color: p.muted),
                                  ),
                                  if (n.e > 0)
                                    Text(
                                      ' · edited',
                                      style: TextStyle(
                                          fontFamily: 'sans-serif',
                                          fontSize: 11,
                                          fontStyle: FontStyle.italic,
                                          color: p.muted),
                                    ),
                                  if (exp.ticksMode != 2) ...[
                                    const SizedBox(width: 3),
                                    DoubleTick(
                                      color: exp.ticksMode == 0
                                          ? p.tick
                                          : p.muted,
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (reaction != null)
                        Positioned(
                          left: 8,
                          bottom: -2,
                          child: Pressable(
                            semanticsLabel: 'Remove reaction',
                            scale: 0.88,
                            onTap: () => _react(n, reaction),
                            child: TweenAnimationBuilder<double>(
                              tween: Tween<double>(begin: 0.4, end: 1),
                              duration: Feel.d(Motion.entrance),
                              curve: kSpringCurve,
                              builder: (context, scale, child) =>
                                  Transform.scale(
                                      scale: scale, child: child),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: p.surface,
                                  borderRadius:
                                      BorderRadius.circular(12),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                          alpha:
                                              p.dark ? 0.35 : 0.16),
                                      blurRadius: 4,
                                      offset: const Offset(0, 1),
                                    ),
                                  ],
                                ),
                                child: Text(reaction,
                                    style:
                                        const TextStyle(fontSize: 14)),
                              ),
                            ),
                          ),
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

  // ---------------------------------------------------------- composer

  void _wrapSelection(String before, String after, {String placeholder = 'text'}) {
    final text = _body.text;
    final sel = _body.selection;
    final start = sel.start < 0 ? text.length : sel.start;
    final end = sel.end < 0 ? text.length : sel.end;
    final selected = text.substring(start, end);
    final insert = selected.isEmpty ? placeholder : selected;
    final replacement = '$before$insert$after';
    _body.value = TextEditingValue(
      text: text.replaceRange(start, end, replacement),
      selection: TextSelection(
        baseOffset: start + before.length,
        extentOffset: start + before.length + insert.length,
      ),
    );
    _bodyFocus.requestFocus();
  }

  void _prefixLine(String prefix) {
    final text = _body.text;
    final sel = _body.selection;
    final cursor = sel.start < 0 ? text.length : sel.start;
    final lineStart = text.lastIndexOf('\n', cursor - 1) + 1;
    _body.value = TextEditingValue(
      text: text.replaceRange(lineStart, lineStart, prefix),
      selection: TextSelection.collapsed(offset: cursor + prefix.length),
    );
    _bodyFocus.requestFocus();
  }

  Widget _markdownToolbar() {
    Widget tool(String label, VoidCallback onTap, {bool bold = false, bool italic = false}) {
      return Pressable(
        scale: 0.92,
        semanticsLabel: 'Format: $label',
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 42),
          height: 36,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: p.field,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(label,
              style: TextStyle(
                  fontFamily: 'sans-serif',
                  fontSize: 14,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
                  fontStyle: italic ? FontStyle.italic : FontStyle.normal,
                  color: p.ink)),
        ),
      );
    }

    return SizedBox(
      height: 46,
      child: ListView(
        key: const PageStorageKey<String>('markdown-toolbar'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(14, 5, 14, 5),
        children: [
          tool('B', () => _wrapSelection('**', '**'), bold: true),
          const SizedBox(width: 7),
          tool('I', () => _wrapSelection('*', '*'), italic: true),
          const SizedBox(width: 7),
          tool('S', () => _wrapSelection('~~', '~~')),
          const SizedBox(width: 7),
          tool('</>', () => _wrapSelection('`', '`', placeholder: 'code')),
          const SizedBox(width: 7),
          tool('H', () => _prefixLine('## ')),
          const SizedBox(width: 7),
          tool('• List', () => _prefixLine('- ')),
          const SizedBox(width: 7),
          tool('❝ Quote', () => _prefixLine('> ')),
          const SizedBox(width: 7),
          tool('Link',
              () => _wrapSelection('[', '](https://)', placeholder: 'label')),
          const SizedBox(width: 7),
          tool('#tag', () => _wrapSelection('#', '', placeholder: 'tag')),
        ],
      ),
    );
  }

  void _insertEmoji(String emoji) {
    final text = _body.text;
    final sel = _body.selection;
    final start = sel.start < 0 ? text.length : sel.start;
    final end = sel.end < 0 ? text.length : sel.end;
    _body.value = TextEditingValue(
      text: text.replaceRange(start, end, emoji),
      selection:
          TextSelection.collapsed(offset: start + emoji.length),
    );
    _bodyFocus.requestFocus();
    Feel.tick();
  }

  void _attachSheet() {
    showThoughtsSheet<void>(
      context,
      palette: p,
      initialSize: 0.52,
      builder: (context, scroll) {
        Widget tile(IconData icon, String label, Color color,
                VoidCallback onTap) =>
            Pressable(
              scale: 0.94,
              onTap: () {
                Navigator.of(context).pop();
                onTap();
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration:
                        BoxDecoration(color: color, shape: BoxShape.circle),
                    child: Icon(icon, color: Colors.white, size: 26),
                  ),
                  const SizedBox(height: 7),
                  Text(label,
                      style: TextStyle(
                          fontFamily: 'sans-serif',
                          fontSize: 12.5,
                          color: p.ink)),
                ],
              ),
            );
        return ListView(
          controller: scroll,
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
          children: [
            Wrap(
              spacing: 26,
              runSpacing: 22,
              children: [
                tile(Icons.poll_rounded, 'Poll',
                    const Color(0xFF00A884), _pollCreator),
                tile(Icons.schedule_rounded, 'Schedule',
                    const Color(0xFF7C4DFF), _scheduleSheet),
                tile(Icons.title_rounded, 'Heading',
                    const Color(0xFF1F7AE0), () {
                  setState(() {
                    _headingOpen = !_headingOpen;
                    if (!_headingOpen) _heading.clear();
                  });
                  _onComposerChanged();
                  if (_headingOpen) _headingFocus.requestFocus();
                }),
                tile(Icons.text_format_rounded, 'Formatting',
                    const Color(0xFFEC407A), () {
                  setState(() => _toolbarOpen = !_toolbarOpen);
                  _bodyFocus.requestFocus();
                }),
                tile(Icons.checklist_rounded, 'Checklist',
                    const Color(0xFF43A047), () {
                  final prefix =
                      _body.text.isEmpty || _body.text.endsWith('\n')
                          ? '- [ ] '
                          : '\n- [ ] ';
                  _body.text = '${_body.text}$prefix';
                  _body.selection = TextSelection.collapsed(
                      offset: _body.text.length);
                  _onComposerChanged();
                  _bodyFocus.requestFocus();
                }),
                tile(Icons.visibility_off_outlined, 'Spoiler',
                    const Color(0xFF54656F),
                    () => _wrapSelection('||', '||',
                        placeholder: 'hidden')),
              ],
            ),
          ],
        );
      },
    );
  }

  void _pollCreator() {
    final question = TextEditingController();
    final options = List<TextEditingController>.generate(
        3, (_) => TextEditingController());
    showThoughtsSheet<void>(
      context,
      palette: p,
      initialSize: 0.72,
      builder: (context, scroll) => ListView(
        controller: scroll,
        shrinkWrap: true,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
        children: [
          Text('Poll to yourself',
              style: TextStyle(
                  fontFamily: 'serif',
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: p.ink)),
          const SizedBox(height: 16),
          TextField(
            controller: question,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(
                fontFamily: 'sans-serif', fontSize: 16, color: p.ink),
            decoration: _fieldDecoration(p, 'Question'),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < options.length; i++) ...[
            TextField(
              controller: options[i],
              textCapitalization: TextCapitalization.sentences,
              style: TextStyle(
                  fontFamily: 'sans-serif', fontSize: 15, color: p.ink),
              decoration: _fieldDecoration(p, 'Option ${i + 1}'),
            ),
            const SizedBox(height: 10),
          ],
          _PrimaryButton(
            palette: p,
            label: 'Send poll',
            onTap: () {
              final q = question.text.trim();
              final opts = options
                  .map((c) => c.text.trim())
                  .where((o) => o.isNotEmpty)
                  .toList();
              if (q.isEmpty || opts.length < 2) {
                showThoughtsToast(context,
                    palette: p,
                    message: 'A poll needs a question and 2 options');
                return;
              }
              final note = state.store.add('', '📊 $q');
              state.exp.polls[note.id] =
                  Poll(question: q, options: opts);
              state.saveNotes();
              state.saveExperimental();
              Navigator.of(context).pop();
              Feel.success();
              WidgetsBinding.instance
                  .addPostFrameCallback((_) => _scrollToBottom());
            },
          ),
        ],
      ),
    );
  }

  Future<void> _scheduleSheet() async {
    final body = _body.text.trim();
    if (body.isEmpty) {
      showThoughtsToast(context,
          palette: p, message: 'Write the thought first, then schedule it');
      return;
    }
    final now = DateTime.now();
    final choice = await showThoughtsSheet<DateTime>(
      context,
      palette: p,
      initialSize: 0.52,
      builder: (context, scroll) {
        Widget row(String label, DateTime when) => Pressable(
              scale: 0.985,
              onTap: () => Navigator.of(context).pop(when),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: 24, vertical: 14),
                child: Row(children: [
                  Icon(Icons.schedule_rounded, size: 21, color: p.accent),
                  const SizedBox(width: 16),
                  Expanded(
                      child: Text(label,
                          style: TextStyle(
                              fontFamily: 'sans-serif',
                              fontSize: 16,
                              color: p.ink))),
                  Text(Fmt.clock(when.millisecondsSinceEpoch),
                      style: TextStyle(
                          fontFamily: 'sans-serif',
                          fontSize: 13,
                          color: p.muted)),
                ]),
              ),
            );
        return ListView(
          controller: scroll,
          shrinkWrap: true,
          padding: const EdgeInsets.only(top: 14, bottom: 28),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 4, 24, 10),
              child: Text('Schedule thought',
                  style: TextStyle(
                      fontFamily: 'serif',
                      fontSize: 20,
                      fontWeight: FontWeight.w600)),
            ),
            row('In 1 hour', now.add(const Duration(hours: 1))),
            row(
                'Tonight, 9 PM',
                DateTime(now.year, now.month, now.day, 21)
                    .isAfter(now)
                    ? DateTime(now.year, now.month, now.day, 21)
                    : DateTime(now.year, now.month, now.day + 1, 21)),
            row('Tomorrow morning, 8 AM',
                DateTime(now.year, now.month, now.day + 1, 8)),
            row('Next week',
                now.add(const Duration(days: 7))),
            Pressable(
              scale: 0.985,
              onTap: () async {
                final date = await showDatePicker(
                  context: context,
                  initialDate: now.add(const Duration(days: 1)),
                  firstDate: now,
                  lastDate: now.add(const Duration(days: 365)),
                );
                if (date == null || !context.mounted) return;
                final time = await showTimePicker(
                  context: context,
                  initialTime: const TimeOfDay(hour: 8, minute: 0),
                );
                if (time == null || !context.mounted) return;
                Navigator.of(context).pop(DateTime(date.year,
                    date.month, date.day, time.hour, time.minute));
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: 24, vertical: 14),
                child: Row(children: [
                  Icon(Icons.calendar_month_outlined,
                      size: 21, color: p.accent),
                  const SizedBox(width: 16),
                  Expanded(
                      child: Text('Pick date & time…',
                          style: TextStyle(
                              fontFamily: 'sans-serif',
                              fontSize: 16,
                              color: p.ink))),
                ]),
              ),
            ),
          ],
        );
      },
    );
    if (choice == null || !mounted) return;
    final heading = _headingOpen ? _heading.text.trim() : '';
    final note = state.store.add(heading, body);
    state.exp.scheduled[note.id] = choice.millisecondsSinceEpoch;
    state.saveNotes();
    state.saveExperimental();
    _heading.clear();
    _body.clear();
    _headingOpen = false;
    state.clearDraft();
    _updateComposerMeta();
    setState(() {});
    showThoughtsToast(context,
        palette: p,
        message:
            'Scheduled for ${Fmt.day(choice.millisecondsSinceEpoch)} · ${Fmt.clock(choice.millisecondsSinceEpoch)}');
  }

  Widget _composer() {
    final settings = state.settings;
    final keyboardUp = MediaQuery.of(context).viewInsets.bottom > 0;
    final replyNote =
        _replyToId == null ? null : state.store.find(_replyToId!);
    return Container(
      color: Colors.transparent,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSize(
              duration: Feel.d(Motion.small),
              curve: kIosCurve,
              alignment: Alignment.bottomCenter,
              child: (_toolbarOpen ||
                      (keyboardUp && _bodyFocus.hasFocus))
                  ? _markdownToolbar()
                  : const SizedBox(width: double.infinity),
            ),
            AnimatedSize(
              duration: Feel.d(Motion.small),
              curve: kIosCurve,
              alignment: Alignment.bottomCenter,
              child: !_emojiOpen
                  ? const SizedBox(width: double.infinity)
                  : Container(
                      margin: const EdgeInsets.fromLTRB(10, 4, 10, 2),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Wrap(
                        spacing: 2,
                        children: [
                          for (final emoji in kEmojiRow)
                            Pressable(
                              scale: 0.88,
                              semanticsLabel: 'Insert $emoji',
                              onTap: () => _insertEmoji(emoji),
                              child: SizedBox(
                                width: 42,
                                height: 42,
                                child: Center(
                                  child: Text(emoji,
                                      style:
                                          const TextStyle(fontSize: 23)),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSize(
                    duration: Feel.d(Motion.small),
                    curve: kIosCurve,
                    alignment: Alignment.topCenter,
                    child: _editingId == null && replyNote == null
                        ? const SizedBox(width: double.infinity)
                        : Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.fromLTRB(
                                12, 8, 6, 8),
                            decoration: BoxDecoration(
                              color: p.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border(
                                  left: BorderSide(
                                      color: p.accent, width: 3.5)),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        _editingId != null
                                            ? 'Editing thought'
                                            : 'Replying to yourself',
                                        style: TextStyle(
                                            fontFamily: 'sans-serif',
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: p.accent),
                                      ),
                                      if (replyNote != null)
                                        Text(
                                          replyNote.h.isNotEmpty
                                              ? replyNote.h
                                              : replyNote.b,
                                          maxLines: 1,
                                          overflow:
                                              TextOverflow.ellipsis,
                                          style: TextStyle(
                                              fontFamily: 'sans-serif',
                                              fontSize: 13,
                                              color: p.muted),
                                        ),
                                    ],
                                  ),
                                ),
                                Pressable(
                                  semanticsLabel: _editingId != null
                                      ? 'Cancel editing'
                                      : 'Cancel reply',
                                  onTap: () {
                                    if (_editingId != null) {
                                      _cancelEdit();
                                    } else {
                                      setState(() => _replyToId = null);
                                    }
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.all(6),
                                    child: Icon(Icons.close_rounded,
                                        size: 19, color: p.muted),
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                  AnimatedSize(
                    duration: Feel.d(Motion.medium),
                    curve: kIosCurve,
                    alignment: Alignment.topCenter,
                    child: !_headingOpen
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: SizedBox(
                              height: 48,
                              child: TextField(
                                controller: _heading,
                                focusNode: _headingFocus,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                style: TextStyle(
                                    fontFamily: state.fontFamily,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                    color: p.ink),
                                decoration: InputDecoration(
                                  hintText: 'Heading (optional)',
                                  hintStyle: TextStyle(
                                      fontFamily: 'sans-serif',
                                      color: p.faint),
                                  filled: true,
                                  fillColor: p.surface,
                                  border: OutlineInputBorder(
                                    borderRadius:
                                        BorderRadius.circular(24),
                                    borderSide: BorderSide.none,
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius:
                                        BorderRadius.circular(24),
                                    borderSide: BorderSide(
                                        color: p.accent
                                            .withValues(alpha: 0.55)),
                                  ),
                                ),
                                textInputAction: TextInputAction.next,
                                onSubmitted: (_) =>
                                    _bodyFocus.requestFocus(),
                              ),
                            ),
                          ),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: p.surface,
                            borderRadius: BorderRadius.circular(26),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                    alpha: p.dark ? 0.3 : 0.10),
                                blurRadius: 4,
                                offset: const Offset(0, 1),
                              ),
                            ],
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Pressable(
                                semanticsLabel: 'Emoji',
                                scale: 0.92,
                                onTap: () => setState(
                                    () => _emojiOpen = !_emojiOpen),
                                child: SizedBox(
                                  width: 44,
                                  height: 50,
                                  child: Icon(
                                      Icons
                                          .emoji_emotions_outlined,
                                      size: 24,
                                      color: _emojiOpen
                                          ? p.accent
                                          : p.muted),
                                ),
                              ),
                              Expanded(
                                child: TweenAnimationBuilder<double>(
                                  key: ValueKey<int>(_shakeCount),
                                  tween:
                                      Tween<double>(begin: 0, end: 1),
                                  duration: Feel.d(
                                      _shakeCount == 0 ? 0 : 380),
                                  builder: (context, t, child) {
                                    final dx = _shakeCount == 0
                                        ? 0.0
                                        : (t < 0.25
                                            ? -7 * (t / 0.25)
                                            : t < 0.5
                                                ? -7 +
                                                    14 *
                                                        ((t - 0.25) /
                                                            0.25)
                                                : t < 0.75
                                                    ? 7 -
                                                        10 *
                                                            ((t - 0.5) /
                                                                0.25)
                                                    : -3 +
                                                        3 *
                                                            ((t - 0.75) /
                                                                0.25));
                                    return Transform.translate(
                                        offset: Offset(dx, 0),
                                        child: child);
                                  },
                                  child: TextField(
                                    controller: _body,
                                    focusNode: _bodyFocus,
                                    minLines: 1,
                                    maxLines: 6,
                                    textCapitalization:
                                        TextCapitalization.sentences,
                                    style: TextStyle(
                                      fontFamily: state.fontFamily,
                                      fontSize: settings.size > 19
                                          ? 19
                                          : settings.size.toDouble(),
                                      height: 1.3,
                                      color: p.ink,
                                    ),
                                    decoration: InputDecoration(
                                      hintText: 'Message',
                                      hintStyle: TextStyle(
                                          fontFamily: 'sans-serif',
                                          color: p.faint),
                                      border: InputBorder.none,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              vertical: 13),
                                    ),
                                  ),
                                ),
                              ),
                              Pressable(
                                semanticsLabel: 'Attach',
                                scale: 0.92,
                                onTap: _attachSheet,
                                child: SizedBox(
                                  width: 42,
                                  height: 50,
                                  child: Icon(Icons.attach_file_rounded,
                                      size: 22, color: p.muted),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 7),
                      ValueListenableBuilder<bool>(
                        valueListenable: _canSend,
                        builder: (context, canSend, _) {
                          return Pressable(
                            semanticsLabel:
                                canSend ? 'Save thought' : 'Voice note',
                            scale: 0.92,
                            onTap: () {
                              if (canSend) {
                                _submit();
                              } else {
                                Feel.thud();
                                showThoughtsToast(context,
                                    palette: p,
                                    message:
                                        'Voice notes are not in Thoughts — type it, future you will thank you');
                              }
                            },
                            onLongPress:
                                canSend ? _scheduleSheet : null,
                            child: AnimatedContainer(
                              duration: Feel.d(Motion.small),
                              curve: kSpringCurve,
                              width: 50,
                              height: 50,
                              decoration: BoxDecoration(
                                color: p.send,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(
                                        alpha: p.dark ? 0.35 : 0.18),
                                    blurRadius: 5,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Center(
                                child: AnimatedSwitcher(
                                  duration: Feel.d(Motion.micro),
                                  transitionBuilder: (child, anim) =>
                                      ScaleTransition(
                                          scale: anim,
                                          child: FadeTransition(
                                              opacity: anim,
                                              child: child)),
                                  child: _sendChecked
                                      ? const Icon(
                                          Icons.check_rounded,
                                          key: ValueKey<String>('done'),
                                          color: Colors.white,
                                          size: 24)
                                      : Icon(
                                          canSend
                                              ? Icons.send_rounded
                                              : Icons.mic_rounded,
                                          key: ValueKey<bool>(canSend),
                                          color: Colors.white,
                                          size: 23),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 3, 62, 0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        ValueListenableBuilder<int>(
                          valueListenable: _words,
                          builder: (context, words, _) => Text(
                            words == 0
                                ? ''
                                : '$words ${words == 1 ? 'word' : 'words'}',
                            style: TextStyle(
                                fontFamily: 'sans-serif',
                                fontSize: 11,
                                color: p.muted),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------- settings

  Widget _section(String title) => thoughtsSection(p, title);

  Widget _card(List<Widget> children) => thoughtsCard(p, children);

  Widget _hairline() => thoughtsHairline(p);

  Widget _settingRow({
    required String title,
    String? subtitle,
    Widget? trailing,
    VoidCallback? onTap,
    bool destructive = false,
  }) =>
      thoughtsSettingRow(p,
          title: title,
          subtitle: subtitle,
          trailing: trailing,
          onTap: onTap,
          destructive: destructive);

  Widget _toggleRow(String title, String? subtitle, bool value,
          ValueChanged<bool> onChanged) =>
      thoughtsToggleRow(p, title, subtitle, value, onChanged);


  // ------------------------------------- experimental pages & tools

  Widget _expPageScaffold(String title, String? subtitle,
      List<Widget> children) {
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) => Scaffold(
        backgroundColor: p.bg,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              thoughtsPageHeader(context, p, title, subtitle: subtitle),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 44),
                  children: children,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _noteListPage(String title, List<Note> notes,
      {bool archivedView = false, bool scheduledView = false}) {
    final sorted = List<Note>.from(notes)
      ..sort((a, b) => a.t.compareTo(b.t));
    return _expPageScaffold(
      title,
      '${sorted.length} ${sorted.length == 1 ? 'thought' : 'thoughts'}',
      [
        if (sorted.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 60),
            child: Center(
              child: Text('Nothing here yet',
                  style: TextStyle(
                      fontFamily: 'serif',
                      fontSize: 20,
                      fontStyle: FontStyle.italic,
                      color: p.muted)),
            ),
          )
        else
          _card([
            for (var i = 0; i < sorted.length; i++) ...[
              if (i > 0) _hairline(),
              _settingRow(
                title: sorted[i].h.isNotEmpty
                    ? sorted[i].h
                    : sorted[i].b.replaceAll('\n', ' '),
                subtitle: scheduledView &&
                        state.exp.scheduled[sorted[i].id] != null
                    ? 'Due ${Fmt.day(state.exp.scheduled[sorted[i].id]!)} · ${Fmt.clock(state.exp.scheduled[sorted[i].id]!)}'
                    : '${Fmt.day(sorted[i].t)} · ${Fmt.clock(sorted[i].t)}',
                trailing: archivedView
                    ? Pressable(
                        semanticsLabel: 'Unarchive',
                        onTap: () =>
                            _archiveNotes([sorted[i]], false),
                        child: Icon(Icons.unarchive_outlined,
                            size: 21, color: p.accent),
                      )
                    : (sorted[i].favorite
                        ? Icon(Icons.star_rounded,
                            size: 19, color: p.accent)
                        : null),
                onTap: () => _showActions(sorted[i]),
              ),
            ],
          ]),
      ],
    );
  }

  void _wallpaperSheet() {
    showThoughtsSheet<void>(
      context,
      palette: p,
      initialSize: 0.72,
      builder: (context, scroll) {
        Widget label(String text) => Padding(
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 8),
              child: Text(text,
                  style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                      color: p.accent)),
            );
        Widget chips(List<String> names, int selected,
                void Function(int) onPick) =>
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < names.length; i++)
                    FilterChipPill(
                      palette: p,
                      label: names[i],
                      selected: selected == i,
                      onTap: () {
                        onPick(i);
                        Navigator.of(context).pop();
                        _wallpaperSheet();
                      },
                    ),
                ],
              ),
            );
        return ListView(
          controller: scroll,
          shrinkWrap: true,
          padding: const EdgeInsets.only(top: 12, bottom: 32),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 4, 24, 2),
              child: Text('Wallpaper & themes',
                  style: TextStyle(
                      fontFamily: 'serif',
                      fontSize: 21,
                      fontWeight: FontWeight.w600)),
            ),
            label('PATTERN'),
            chips(
              const ['Doodle', 'Dots', 'Rings', 'Grid', 'None'],
              state.exp.wallpaperStyle,
              (i) {
                state.exp.wallpaperStyle = i;
                state.saveExperimental();
              },
            ),
            label('WALLPAPER COLOUR'),
            chips(
              const ['Classic', 'Mint', 'Rose', 'Slate', 'Sand'],
              state.exp.wallpaperTheme,
              (i) {
                state.exp.wallpaperTheme = i;
                state.saveExperimental();
              },
            ),
            label('BUBBLE COLOUR'),
            chips(
              const ['Classic', 'Mint', 'Rose', 'Sky', 'Honey'],
              state.exp.bubbleTheme,
              (i) {
                state.exp.bubbleTheme = i;
                state.saveExperimental();
              },
            ),
          ],
        );
      },
    );
  }

  Future<void> _importChat() async {
    state.suppressNextLock = true;
    PickedFile? picked;
    try {
      picked = await PlatformBridge.instance.pickFile();
    } catch (_) {
      if (mounted) {
        showThoughtsToast(context,
            palette: p, message: 'No file picker is available');
      }
      return;
    }
    if (picked == null || !mounted) return;
    String text;
    try {
      text = picked.bytes.length > 262144
          ? await compute(_decodeUtf8, picked.bytes)
          : utf8.decode(picked.bytes);
    } catch (_) {
      if (mounted) {
        showThoughtsToast(context,
            palette: p, message: 'That file could not be read as text');
      }
      return;
    }
    final result = parseWhatsAppChat(text);
    if (!mounted) return;
    if (result.entries.isEmpty) {
      showThoughtsToast(context,
          palette: p,
          message: 'No chat messages found in that file');
      return;
    }
    final senders = result.entries.map((e) => e.sender).toSet();
    final ok = await _confirm(
      title: 'Import ${result.entries.length} messages?',
      body:
          'From ${senders.length} sender${senders.length == 1 ? '' : 's'} (${senders.take(3).join(', ')}${senders.length > 3 ? '…' : ''}). '
          '${result.skipped} system/media lines skipped. '
          'Original dates and times are kept; ambiguous dates read as day/month.',
      action: 'Import',
    );
    if (!ok || !mounted) return;
    final myName = state.settings.name.trim().toLowerCase();
    for (final entry in result.entries) {
      final mine = entry.sender.toLowerCase() == myName;
      state.store.add(
        mine ? '' : entry.sender,
        entry.body,
        now: entry.t,
      );
    }
    state.store.sortNotes();
    state.saveNotes();
    state.refresh();
    if (mounted) {
      showThoughtsToast(context,
          palette: p,
          message: '${result.entries.length} messages imported');
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _scrollToBottom());
    }
  }

  Future<void> _exportChat() async {
    if (state.store.notes.isEmpty) {
      showThoughtsToast(context,
          palette: p, message: 'Nothing to export yet');
      return;
    }
    state.suppressNextLock = true;
    try {
      final saved = await PlatformBridge.instance.saveFile(
        'thoughts-chat-${Fmt.fileStamp()}.txt',
        'text/plain',
        Uint8List.fromList(utf8.encode(exportWhatsAppChat(
            state.store.notes, state.settings.name))),
      );
      if (saved != null && mounted) {
        showThoughtsToast(context,
            palette: p, message: 'Chat export saved');
      }
    } catch (_) {
      if (mounted) {
        showThoughtsToast(context,
            palette: p,
            message: 'Something went wrong. Please try again');
      }
    }
  }

  Widget _profilePage() {
    final notes = state.store.notes;
    final words = notes.fold<int>(0, (a, n) => a + n.wordCount);
    final days = notes
        .map((n) {
          final d = DateTime.fromMillisecondsSinceEpoch(n.t);
          return '${d.year}-${d.month}-${d.day}';
        })
        .toSet()
        .length;
    final name = state.settings.name.trim();
    Widget stat(String value, String label) => Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(value,
                  style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: p.ink)),
              const SizedBox(height: 2),
              Text(label,
                  style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 12,
                      color: p.muted)),
            ],
          ),
        );
    return _expPageScaffold('Chat profile', 'Experimental', [
      Center(
        child: Column(
          children: [
            Container(
              width: 104,
              height: 104,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: p.header,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black
                        .withValues(alpha: p.dark ? 0.4 : 0.18),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Text(
                (name.isEmpty ? 'T' : String.fromCharCode(name.runes.first))
                    .toUpperCase(),
                style: TextStyle(
                    fontFamily: 'sans-serif',
                    fontSize: 42,
                    fontWeight: FontWeight.w600,
                    color: p.headerInk),
              ),
            ),
            const SizedBox(height: 14),
            Text(name.isEmpty ? 'Thoughts Chat' : name,
                style: TextStyle(
                    fontFamily: 'serif',
                    fontSize: 26,
                    fontWeight: FontWeight.w600,
                    color: p.ink)),
            const SizedBox(height: 4),
            Text('only on this device',
                style: TextStyle(
                    fontFamily: 'sans-serif',
                    fontSize: 13.5,
                    color: p.muted)),
          ],
        ),
      ),
      const SizedBox(height: 22),
      _card([
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Row(
            children: [
              stat('${notes.length}', 'thoughts'),
              stat('$words', 'words'),
              stat('$days', 'days'),
              stat('${countLinks(notes)}', 'links'),
            ],
          ),
        ),
      ]),
      _section('About'),
      _card([
        _settingRow(
          title: state.exp.about,
          subtitle: 'Tap to edit your about line',
          onTap: () async {
            final value = await _prompt(
              title: 'About',
              hint: 'About line',
              initial: state.exp.about,
            );
            if (value != null && value.trim().isNotEmpty) {
              state.exp.about = value.trim();
              state.saveExperimental();
            }
          },
        ),
      ]),
      _section('Chat'),
      _card([
        _settingRow(
          title: 'Starred messages',
          subtitle:
              '${notes.where((n) => n.favorite).length} starred',
          onTap: () => pushThoughtsPage(
              context,
              _noteListPage('Starred messages',
                  notes.where((n) => n.favorite).toList())),
        ),
        _hairline(),
        _settingRow(
          title: 'Archived',
          subtitle: '${state.exp.archived.length} archived',
          onTap: () => pushThoughtsPage(
              context,
              _noteListPage(
                  'Archived',
                  notes
                      .where((n) => state.exp.archived.contains(n.id))
                      .toList(),
                  archivedView: true)),
        ),
        _hairline(),
        _settingRow(
          title: 'Scheduled',
          subtitle: '${state.exp.scheduled.length} scheduled',
          onTap: () => pushThoughtsPage(
              context,
              _noteListPage(
                  'Scheduled',
                  notes
                      .where((n) =>
                          state.exp.scheduled.containsKey(n.id))
                      .toList(),
                  scheduledView: true)),
        ),
        _hairline(),
        _settingRow(
          title: 'Wallpaper & themes',
          subtitle: 'Pattern, wallpaper and bubble colours',
          onTap: _wallpaperSheet,
        ),
      ]),
      _section('Chat data'),
      _card([
        _settingRow(
          title: 'Import chat (.txt)',
          subtitle:
              'Bring a WhatsApp chat export in as thoughts, dates kept',
          onTap: _importChat,
        ),
        _hairline(),
        _settingRow(
          title: 'Export chat (.txt)',
          subtitle: 'WhatsApp-style text export of this chat',
          onTap: _exportChat,
        ),
      ]),
      if (state.exp.devUnlocked) ...[
        _section('Developer'),
        _card([
          _settingRow(
            title: 'Developer playground',
            subtitle: 'Storage, frame stats, diagnostics',
            onTap: () => pushThoughtsPage(context, _devPage()),
          ),
        ]),
      ],
    ]);
  }

  Widget _devPage() {
    final sizes = state.storageSizes();
    String kb(int bytes) =>
        bytes < 1024 ? '$bytes B' : '${(bytes / 1024).toStringAsFixed(1)} KB';
    return _expPageScaffold('Developer playground', 'Experimental', [
      _section('Storage'),
      _card([
        for (final entry in sizes.entries) ...[
          _settingRow(title: entry.key, subtitle: kb(entry.value)),
          if (entry.key != sizes.keys.last) _hairline(),
        ],
      ]),
      _section('Counts'),
      _card([
        _settingRow(
            title: 'Thoughts',
            subtitle: '${state.store.notes.length} active · '
                '${state.store.trash.length} in trash'),
        _hairline(),
        _settingRow(
            title: 'Experimental extras',
            subtitle:
                '${state.exp.reactions.length} reactions · ${state.exp.polls.length} polls · '
                '${state.exp.archived.length} archived · ${state.exp.scheduled.length} scheduled · '
                '${state.exp.disappearing.length} disappearing'),
        _hairline(),
        _settingRow(
            title: 'Frame timing',
            subtitle:
                'Scroll the chat; jank shows as hitches. Reduce-motion: ${Feel.reduceMotion ? 'on' : 'off'}'),
      ]),
      _section('Tools'),
      _card([
        _settingRow(
          title: 'Export diagnostics',
          subtitle: 'Counts and sizes only — never your thoughts',
          onTap: () async {
            final text = StringBuffer()
              ..writeln('Thoughts Chat $kVersion diagnostics')
              ..writeln('notes: ${state.store.notes.length}')
              ..writeln('trash: ${state.store.trash.length}')
              ..writeln('reactions: ${state.exp.reactions.length}')
              ..writeln('polls: ${state.exp.polls.length}');
            sizes.forEach((k, v) => text.writeln('$k: $v bytes'));
            state.suppressNextLock = true;
            await PlatformBridge.instance
                .shareText(text.toString());
          },
        ),
        _hairline(),
        _settingRow(
          title: 'Reset experimental data',
          subtitle:
              'Clears reactions, polls, archive, themes. Thoughts stay.',
          destructive: true,
          onTap: () async {
            final ok = await _confirm(
              title: 'Reset experimental data?',
              body:
                  'Reactions, polls, archive marks, timers and themes are cleared. Your thoughts are not touched.',
              action: 'Reset',
              destructive: true,
            );
            if (!ok) return;
            state.exp.reset();
            state.saveExperimental();
            if (mounted) {
              showThoughtsToast(context,
                  palette: p, message: 'Experimental data reset');
            }
          },
        ),
      ]),
    ]);
  }

  Widget _settingsPage() {
    final s = state.settings;
    final trashCount = state.store.trash.length;
    return ListView(
      key: const PageStorageKey<String>('settings-list'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 44),
      children: [
        _section('Appearance'),
        _card([
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 15, 18, 17),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Theme',
                    style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: 15.5,
                        color: p.ink)),
                const SizedBox(height: 12),
                Segmented(
                  palette: p,
                  options: const ['System', 'Light', 'Dark'],
                  selected: s.theme,
                  onChanged: (i) {
                    s.theme = i;
                    state.saveSettings();
                  },
                ),
              ],
            ),
          ),
        ]),
        _section('Reading'),
        _card([
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 15, 18, 17),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('Text size',
                          style: TextStyle(
                              fontFamily: 'sans-serif',
                              fontSize: 15.5,
                              color: p.ink)),
                    ),
                    Text('${s.size} px',
                        style: TextStyle(
                            fontFamily: 'sans-serif',
                            fontSize: 14,
                            color: p.muted)),
                  ],
                ),
                SliderTheme(
                  data: SliderThemeData(
                    activeTrackColor: p.accent,
                    inactiveTrackColor: p.line,
                    thumbColor: p.accent,
                    overlayColor: p.accent.withValues(alpha: 0.12),
                    trackHeight: 4,
                  ),
                  child: Slider(
                    value: s.size.toDouble(),
                    min: 14,
                    max: 26,
                    divisions: 12,
                    onChanged: (v) {
                      final next = v.round();
                      if (next == s.size) return;
                      s.size = next;
                      Feel.select();
                      state.refresh(); // preview only, no disk yet
                    },
                    onChangeEnd: (_) => state.saveSettings(),
                  ),
                ),
                AnimatedContainer(
                  duration: Feel.d(Motion.small),
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: p.field,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Write it down while it is still warm. You can always come back to it.',
                    style: TextStyle(
                        fontFamily: state.fontFamily,
                        fontSize: s.size.toDouble(),
                        height: 1.4,
                        color: p.ink),
                  ),
                ),
                const SizedBox(height: 16),
                Text('Typeface',
                    style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: 15.5,
                        color: p.ink)),
                const SizedBox(height: 12),
                Segmented(
                  palette: p,
                  options: state.customFontLoaded
                      ? const ['Serif', 'Sans', 'Mono', 'Custom']
                      : const ['Serif', 'Sans', 'Mono'],
                  selected: s.font.clamp(
                      0, state.customFontLoaded ? 3 : 2),
                  onChanged: (i) {
                    s.font = i;
                    state.saveSettings();
                  },
                ),
                const SizedBox(height: 6),
                if (state.customFontLoaded) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(s.customFontName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontFamily: 'sans-serif',
                                      fontSize: 15.5,
                                      color: p.ink)),
                              const SizedBox(height: 3),
                              Text('Your imported typeface',
                                  style: TextStyle(
                                      fontFamily: 'sans-serif',
                                      fontSize: 13,
                                      color: p.muted)),
                            ],
                          ),
                        ),
                        Pressable(
                          semanticsLabel: 'Delete custom typeface',
                          onTap: () {
                            state.deleteCustomFont();
                            showThoughtsToast(context,
                                palette: p,
                                message: 'Custom typeface deleted');
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Icon(Icons.delete_outline_rounded,
                                size: 20, color: p.danger),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Pressable(
                    scale: 0.99,
                    onTap: _importCustomFont,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Replace custom typeface',
                                    style: TextStyle(
                                        fontFamily: 'sans-serif',
                                        fontSize: 15.5,
                                        color: p.ink)),
                                const SizedBox(height: 3),
                                Text('Import a different .ttf or .otf file',
                                    style: TextStyle(
                                        fontFamily: 'sans-serif',
                                        fontSize: 13,
                                        color: p.muted)),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded,
                              size: 20, color: p.faint),
                        ],
                      ),
                    ),
                  ),
                ] else
                  Pressable(
                    scale: 0.99,
                    onTap: _importCustomFont,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Import custom typeface',
                                    style: TextStyle(
                                        fontFamily: 'sans-serif',
                                        fontSize: 15.5,
                                        color: p.ink)),
                                const SizedBox(height: 3),
                                Text(
                                    'Use your own .ttf or .otf font, kept on this device until you delete it',
                                    style: TextStyle(
                                        fontFamily: 'sans-serif',
                                        fontSize: 13,
                                        height: 1.35,
                                        color: p.muted)),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded,
                              size: 20, color: p.faint),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ]),
        _section('Greeting'),
        _card([
          _settingRow(
            title: 'Greeting',
            subtitle:
                '"${currentGreeting(state)}"  ·  ${s.greetingSize} px  ·  ${const ['Left', 'Centre', 'Right'][s.greetingAlign]}',
            onTap: () => pushThoughtsPage(
                context, _GreetingPage(state: state, palette: p)),
          ),
        ]),
        _section('Preferences'),
        _card([
          _settingRow(
            title: 'Your name',
            trailing: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Text(s.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: 14.5,
                        color: p.muted)),
              ),
            ),
            onTap: () async {
              final name = await _prompt(
                  title: 'Your name', hint: 'Name', initial: s.name);
              if (name != null) {
                s.name = name.trim();
                state.saveSettings();
              }
            },
          ),
          _hairline(),
          _toggleRow(
              'Markdown and links',
              'Render emphasis, headings, lists and web links',
              s.markdown, (v) {
            s.markdown = v;
            state.saveSettings();
          }),
          _hairline(),
          _toggleRow('Show time', 'Display the time on each thought',
              s.showTime, (v) {
            s.showTime = v;
            state.saveSettings();
          }),
          _hairline(),
          _toggleRow('Confirm before deleting', null, s.confirmDelete,
              (v) {
            s.confirmDelete = v;
            state.saveSettings();
          }),
          _hairline(),
          _toggleRow(
              'Haptic feedback',
              'Vibration for taps, saves, deletes and swipe detaches',
              s.haptics, (v) {
            s.haptics = v;
            state.saveSettings();
            // Preview immediately, so turning it on is felt, not
            // just seen (2.6 native haptics).
            if (v) Feel.success();
          }),
          if (s.haptics) ...[
            _hairline(),
            _settingRow(
              title: 'Test haptic',
              subtitle: 'Feel the success pattern',
              onTap: () => Feel.success(),
            ),
          ],
          _hairline(),
          _toggleRow('Reduce motion',
              'Use instant transitions and less movement', s.reduceMotion,
              (v) {
            s.reduceMotion = v;
            state.saveSettings();
          }),
        ]),
        _section('Privacy'),
        _card([
          _toggleRow(
            'App lock',
            s.hasPin
                ? 'Ask for your PIN when Thoughts returns from the background'
                : 'Set a PIN first, then turn this on',
            s.lockEnabled,
            (v) async {
              if (v && !s.hasPin) {
                final set = await _setPin();
                if (!set) return;
              }
              s.lockEnabled = v;
              state.saveSettings();
              await PlatformBridge.instance.setSecure(v);
            },
          ),
          _hairline(),
          _settingRow(
            title: s.hasPin ? 'Change PIN' : 'Set PIN',
            subtitle: 'Stored only as a salted hash on this device',
            onTap: () => _setPin(requireCurrent: s.hasPin),
          ),
          if (s.hasPin) ...[
            _hairline(),
            _toggleRow('Fingerprint / face unlock',
                'Use biometrics when available, PIN as fallback',
                s.biometricEnabled, (v) async {
              if (v) {
                final available =
                    await PlatformBridge.instance.biometricAvailable();
                if (!available) {
                  if (mounted) {
                    showThoughtsToast(context,
                        palette: p,
                        message:
                            'Biometrics are not available on this device');
                  }
                  return;
                }
              }
              s.biometricEnabled = v;
              state.saveSettings();
            }),
            _hairline(),
            _settingRow(
              title: 'Remove PIN',
              destructive: true,
              onTap: () async {
                final current = await _prompt(
                  title: 'Remove PIN',
                  hint: 'Current PIN',
                  action: 'Remove',
                  obscure: true,
                  numeric: true,
                );
                if (current == null) return;
                if (!await verifyPinAsync(current, s.pinSalt, s.pinHash)) {
                  if (mounted) {
                    showThoughtsToast(context,
                        palette: p, message: 'That PIN is not correct');
                  }
                  return;
                }
                s.pinSalt = '';
                s.pinHash = '';
                s.lockEnabled = false;
                s.biometricEnabled = false;
                state.saveSettings();
                await PlatformBridge.instance.setSecure(false);
              },
            ),
          ],
        ]),
        _section('Backup'),
        _card([
          _settingRow(
            title: 'Export backup',
            subtitle: Fmt.backupStamp(s.lastBackup),
            onTap: () => _exportBackup(encrypted: false),
          ),
          _hairline(),
          _settingRow(
            title: 'Export encrypted backup',
            subtitle: 'AES-256-GCM, protected by a passphrase',
            onTap: () => _exportBackup(encrypted: true),
          ),
          _hairline(),
          _settingRow(
            title: 'Export as text',
            subtitle: 'A readable .txt of everything you wrote',
            onTap: _exportText,
          ),
          _hairline(),
          _settingRow(
            title: 'Import backup',
            subtitle:
                'Merge a Thoughts backup (.json), including recently deleted',
            onTap: _importBackup,
          ),
        ]),
        _section('Data'),
        _card([
          _settingRow(
            title: 'Delete all thoughts',
            subtitle: 'Moves every thought to Recently deleted',
            destructive: true,
            onTap: _deleteAll,
          ),
          _hairline(),
          _settingRow(
            title: 'Recently deleted',
            subtitle: trashCount == 0
                ? 'Nothing deleted'
                : '$trashCount ${trashCount == 1 ? 'thought' : 'thoughts'} you can restore',
            onTap: () {
              Navigator.of(context).push(
                PageRouteBuilder<void>(
                  transitionDuration: Feel.d(Motion.entrance),
                  reverseTransitionDuration: Feel.d(Motion.small),
                  pageBuilder: (context, animation, secondary) =>
                      _TrashPage(state: state, palette: p),
                  transitionsBuilder:
                      (context, animation, secondary, child) {
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                                begin: const Offset(0.04, 0),
                                end: Offset.zero)
                            .animate(CurvedAnimation(
                                parent: animation, curve: kIosCurve)),
                        child: child,
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ]),
        _section('Experimental'),
        _card([
          _toggleRow(
            'Reactions',
            'Long-press a bubble to react',
            state.exp.reactionsOn,
            (v) {
              state.exp.reactionsOn = v;
              state.saveExperimental();
            },
          ),
          _hairline(),
          _toggleRow(
            'Typing status',
            'Header shows typing… and saved ✓✓',
            state.exp.typingOn,
            (v) {
              state.exp.typingOn = v;
              state.saveExperimental();
            },
          ),
          _hairline(),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 15, 18, 17),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Read ticks',
                    style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: 15.5,
                        color: p.ink)),
                const SizedBox(height: 12),
                Segmented(
                  palette: p,
                  options: const ['Blue', 'Grey', 'Hidden'],
                  selected: state.exp.ticksMode,
                  onChanged: (i) {
                    state.exp.ticksMode = i;
                    state.saveExperimental();
                  },
                ),
              ],
            ),
          ),
          _hairline(),
          _settingRow(
            title: 'Wallpaper & themes',
            subtitle: 'Pattern, wallpaper and bubble colours',
            onTap: _wallpaperSheet,
          ),
          _hairline(),
          _settingRow(
            title: 'Chat profile',
            subtitle: 'Stats, starred, archived, scheduled',
            onTap: () =>
                pushThoughtsPage(context, _profilePage()),
          ),
          _hairline(),
          _settingRow(
            title: 'Import chat (.txt)',
            subtitle: 'WhatsApp chat export, dates kept',
            onTap: _importChat,
          ),
          _hairline(),
          _settingRow(
            title: 'Export chat (.txt)',
            subtitle: 'WhatsApp-style text export',
            onTap: _exportChat,
          ),
          if (state.exp.devUnlocked) ...[
            _hairline(),
            _settingRow(
              title: 'Developer playground',
              subtitle: 'Storage, counts, diagnostics',
              onTap: () => pushThoughtsPage(context, _devPage()),
            ),
          ],
        ]),
        _section('About'),
        _card([
          _settingRow(
            title: 'About Thoughts Chat',
            subtitle: 'Version $kVersion  ·  Application and developer',
            onTap: () => pushThoughtsPage(
                context, _AboutPage(state: state, palette: p)),
          ),
        ]),
      ],
    );
  }

  // ------------------------------------------------------ custom font

  Future<void> _importCustomFont() async {
    state.suppressNextLock = true;
    PickedFile? picked;
    try {
      picked = await PlatformBridge.instance.pickFile();
    } catch (_) {
      if (mounted) {
        showThoughtsToast(context,
            palette: p, message: 'No file picker is available');
      }
      return;
    }
    if (picked == null) return;
    final error =
        await state.importCustomFont(picked.name, picked.bytes);
    if (!mounted) return;
    showThoughtsToast(context,
        palette: p,
        message: error ??
            '${state.settings.customFontName} is now your typeface');
  }

  Future<bool> _setPin({bool requireCurrent = false}) async {
    final s = state.settings;
    if (requireCurrent) {
      final current = await _prompt(
        title: 'Change PIN',
        hint: 'Current PIN',
        action: 'Continue',
        obscure: true,
        numeric: true,
      );
      if (current == null) return false;
      if (!await verifyPinAsync(current, s.pinSalt, s.pinHash)) {
        if (mounted) {
          showThoughtsToast(context,
              palette: p, message: 'That PIN is not correct');
        }
        return false;
      }
    }
    final pin = await _prompt(
      title: 'Set PIN',
      hint: '4 to 8 digits',
      action: 'Continue',
      obscure: true,
      numeric: true,
      subtitle: 'You will need this PIN to open Thoughts.',
    );
    if (pin == null) return false;
    if (pin.length < 4 || pin.length > 8) {
      if (mounted) {
        showThoughtsToast(context,
            palette: p, message: 'PIN must be 4 to 8 digits');
      }
      return false;
    }
    final again = await _prompt(
      title: 'Confirm PIN',
      hint: 'Enter it again',
      action: 'Set PIN',
      obscure: true,
      numeric: true,
    );
    if (again == null) return false;
    if (again != pin) {
      if (mounted) {
        showThoughtsToast(context,
            palette: p, message: 'PINs do not match');
      }
      return false;
    }
    final record = await hashPinAsync(pin);
    s.pinSalt = record.saltB64;
    s.pinHash = record.hashB64;
    state.saveSettings();
    if (mounted) {
      showThoughtsToast(context, palette: p, message: 'PIN set');
    }
    return true;
  }

  // ------------------------------------------------------------ backup

  Future<void> _exportBackup({required bool encrypted}) async {
    if (state.store.notes.isEmpty && state.store.trash.isEmpty) {
      showThoughtsToast(context,
          palette: p, message: 'Nothing to back up yet');
      return;
    }
    var content = state.store.toJson(state.settings.name);
    var name = 'thoughts-${Fmt.fileStamp()}.json';
    if (encrypted) {
      final passphrase = await _prompt(
        title: 'Encrypted backup',
        hint: 'Passphrase',
        action: 'Continue',
        obscure: true,
        subtitle:
            'Anyone with this passphrase can read the backup. Without it, nobody can — including you.',
      );
      if (passphrase == null || passphrase.isEmpty) return;
      final again = await _prompt(
        title: 'Confirm passphrase',
        hint: 'Enter it again',
        action: 'Export',
        obscure: true,
      );
      if (again == null) return;
      if (again != passphrase) {
        if (mounted) {
          showThoughtsToast(context,
              palette: p, message: 'Passphrases do not match');
        }
        return;
      }
      if (mounted) {
        showThoughtsToast(context,
            palette: p, message: 'Preparing encrypted backup…');
      }
      content = await encryptBackupAsync(content, passphrase);
      name = 'thoughts-${Fmt.fileStamp()}.encrypted.json';
    }
    state.suppressNextLock = true;
    try {
      final saved = await PlatformBridge.instance.saveFile(
          name, 'application/json', Uint8List.fromList(utf8.encode(content)));
      if (saved != null) {
        state.settings.lastBackup =
            DateTime.now().millisecondsSinceEpoch;
        state.saveSettings();
        if (mounted) {
          showThoughtsToast(context,
              palette: p, message: 'Backup saved');
        }
      }
    } catch (_) {
      if (mounted) {
        showThoughtsToast(context,
            palette: p,
            message: 'Something went wrong. Please try again');
      }
    }
  }

  Future<void> _exportText() async {
    if (state.store.notes.isEmpty) {
      showThoughtsToast(context,
          palette: p, message: 'Nothing to back up yet');
      return;
    }
    state.suppressNextLock = true;
    try {
      final saved = await PlatformBridge.instance.saveFile(
        'thoughts-${Fmt.fileStamp()}.txt',
        'text/plain',
        Uint8List.fromList(
            utf8.encode(state.store.toText(state.settings.name))),
      );
      if (saved != null && mounted) {
        showThoughtsToast(context,
            palette: p, message: 'Text file saved');
      }
    } catch (_) {
      if (mounted) {
        showThoughtsToast(context,
            palette: p,
            message: 'Something went wrong. Please try again');
      }
    }
  }

  Future<void> _importBackup() async {
    state.suppressNextLock = true;
    PickedFile? picked;
    try {
      picked = await PlatformBridge.instance.pickFile();
    } catch (_) {
      if (mounted) {
        showThoughtsToast(context,
            palette: p, message: 'No file picker is available');
      }
      return;
    }
    if (picked == null) return;
    String text;
    try {
      // A big backup must not stall the UI while decoding.
      text = picked.bytes.length > 262144
          ? await compute(_decodeUtf8, picked.bytes)
          : utf8.decode(picked.bytes);
    } catch (_) {
      if (mounted) {
        showThoughtsToast(context,
            palette: p, message: 'That file is not a Thoughts backup');
      }
      return;
    }
    if (isEncryptedBackup(text)) {
      final passphrase = await _prompt(
        title: 'Encrypted backup',
        hint: 'Passphrase',
        action: 'Import',
        obscure: true,
      );
      if (passphrase == null) return;
      if (mounted) {
        showThoughtsToast(context,
            palette: p, message: 'Opening encrypted backup…');
      }
      final plain = await decryptBackupAsync(text, passphrase);
      if (plain == null) {
        if (mounted) {
          showThoughtsToast(context,
              palette: p,
              message: 'Wrong passphrase, or the file is damaged');
        }
        return;
      }
      text = plain;
    }
    final added = state.store.importJson(text);
    if (added < 0) {
      if (mounted) {
        showThoughtsToast(context,
            palette: p, message: 'That file is not a Thoughts backup');
      }
      return;
    }
    state.saveNotes();
    state.refresh();
    if (mounted) {
      showThoughtsToast(
        context,
        palette: p,
        message: added == 0
            ? 'Nothing new to add'
            : '$added ${added == 1 ? 'thought' : 'thoughts'} restored',
      );
    }
  }

  Future<void> _deleteAll() async {
    if (state.store.notes.isEmpty) {
      showThoughtsToast(context,
          palette: p, message: 'There is nothing to delete');
      return;
    }
    final ok = await _confirm(
      title: 'Delete all thoughts?',
      body: 'Every thought moves to Recently deleted, where you can restore each one.',
      action: 'Delete all',
      destructive: true,
    );
    if (!ok) return;
    if (_editingId != null) _cancelEdit();
    final moved = state.store.trashAll();
    state.saveNotes();
    state.refresh();
    if (!mounted) return;
    showThoughtsToast(
      context,
      palette: p,
      message:
          '${moved.length} ${moved.length == 1 ? 'thought' : 'thoughts'} moved to Recently deleted',
      actionLabel: 'Undo',
      onAction: () {
        state.store.undoTrashAll(moved);
        state.saveNotes();
        state.refresh();
      },
    );
  }
}

// ------------------------------------------------- shared settings UI
// Top-level so the Settings tab and the pushed Greeting / About
// pages share one look (2.6 declutter: greeting and About moved
// off the Settings tab onto their own pages).

Widget thoughtsSection(Palette p, String title) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(4, 26, 4, 10),
    child: Text(title.toUpperCase(),
        style: TextStyle(
            fontFamily: 'sans-serif',
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.1,
            color: p.faint)),
  );
}

Widget thoughtsCard(Palette p, List<Widget> children) {
  return Container(
    decoration: BoxDecoration(
      color: p.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: p.line.withValues(alpha: 0.65)),
    ),
    child: Column(children: children),
  );
}

Widget thoughtsHairline(Palette p) => Padding(
      padding: const EdgeInsets.only(left: 18),
      child: Container(height: 1, color: p.line.withValues(alpha: 0.7)),
    );

Widget thoughtsSettingRow(
  Palette p, {
  required String title,
  String? subtitle,
  Widget? trailing,
  VoidCallback? onTap,
  bool destructive = false,
}) {
  final content = Padding(
    padding: const EdgeInsets.fromLTRB(18, 15, 14, 15),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 15.5,
                      color: destructive ? p.danger : p.ink)),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                Text(subtitle,
                    style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: 13,
                        height: 1.35,
                        color: p.muted)),
              ],
            ],
          ),
        ),
        if (trailing != null) trailing,
        if (onTap != null)
          Icon(Icons.chevron_right_rounded, size: 20, color: p.faint),
      ],
    ),
  );
  if (onTap == null) return content;
  return Pressable(scale: 0.99, onTap: onTap, child: content);
}

Widget thoughtsToggleRow(Palette p, String title, String? subtitle,
    bool value, ValueChanged<bool> onChanged) {
  return thoughtsSettingRow(
    p,
    title: title,
    subtitle: subtitle,
    trailing: ThoughtsSwitch(palette: p, value: value, onChanged: onChanged),
  );
}

/// Pushed-page header: back chevron + serif title, matching the
/// Recently deleted page. No tab bar on pushed pages.
Widget thoughtsPageHeader(BuildContext context, Palette p, String title,
    {String? subtitle}) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(12, 14, 20, 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Pressable(
          semanticsLabel: 'Back',
          onTap: () => Navigator.of(context).pop(),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(Icons.arrow_back_rounded, size: 24, color: p.ink),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontFamily: 'serif',
                      fontSize: 26,
                      fontWeight: FontWeight.w600,
                      color: p.ink)),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(subtitle,
                    style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: 13,
                        color: p.muted)),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

Future<void> pushThoughtsPage(BuildContext context, Widget page) {
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      transitionDuration: Feel.d(Motion.entrance),
      reverseTransitionDuration: Feel.d(Motion.small),
      pageBuilder: (context, animation, secondary) => page,
      transitionsBuilder: (context, animation, secondary, child) {
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
                    begin: const Offset(0.04, 0), end: Offset.zero)
                .animate(
                    CurvedAnimation(parent: animation, curve: kIosCurve)),
            child: child,
          ),
        );
      },
    ),
  );
}

Future<void> openThoughtsLink(
    BuildContext context, AppState state, Palette p, String url) async {
  state.suppressNextLock = true;
  final ok = await PlatformBridge.instance.openUrl(url);
  if (!ok && context.mounted) {
    showThoughtsToast(context,
        palette: p, message: 'No app can open this link');
  }
}

/// Greeting text as the home header renders it right now
/// (honouring the show-name toggle).
String currentGreeting(AppState state) {
  final s = state.settings;
  return resolveGreeting(
      s.greetingPeriods, s.greetingShowName ? s.name : '');
}

FontWeight greetingFontWeight(int weight) => switch (weight) {
      0 => FontWeight.w400,
      2 => FontWeight.w700,
      _ => FontWeight.w600,
    };

/// Edit one greeting period in a sheet. Shared by the Greeting
/// page; behaviour unchanged from 2.5.
Future<void> editGreetingPeriod(
    BuildContext context, AppState state, Palette p, int index) async {
  final s = state.settings;
  if (index < 0 || index >= s.greetingPeriods.length) return;
  final draft = s.greetingPeriods[index].copy();
  final labelController = TextEditingController(text: draft.label);
  final textController = TextEditingController(text: draft.text);
  final result = await showThoughtsSheet<String>(
    context,
    palette: p,
    builder: (context, scroll) => StatefulBuilder(
      builder: (context, setSheetState) {
        Widget hourRow(String label, int value,
            ValueChanged<int> onChanged,
            {required int max}) {
          Widget step(IconData icon, int delta) => Pressable(
                scale: 0.92,
                semanticsLabel: delta < 0 ? 'Earlier' : 'Later',
                onTap: () => setSheetState(
                    () => onChanged((value + delta) % (max + 1))),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: p.field,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 20, color: p.accent),
                ),
              );
          return Row(
            children: [
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: 15.5,
                        color: p.ink)),
              ),
              step(Icons.remove_rounded, -1),
              SizedBox(
                width: 76,
                child: Text(hourLabel(value),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: p.ink)),
              ),
              step(Icons.add_rounded, 1),
            ],
          );
        }

        return ListView(
          controller: scroll,
          shrinkWrap: true,
          keyboardDismissBehavior:
              ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Greeting period',
                    style: TextStyle(
                        fontFamily: 'serif',
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                        color: p.ink)),
                const SizedBox(height: 18),
                TextField(
                  controller: labelController,
                  textCapitalization: TextCapitalization.words,
                  style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 16,
                      color: p.ink),
                  decoration:
                      _fieldDecoration(p, 'Label (e.g. Morning)'),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: textController,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 16,
                      color: p.ink),
                  decoration: _fieldDecoration(
                      p, 'Greeting, e.g. Good morning, {name}'),
                  onChanged: (_) => setSheetState(() {}),
                ),
                const SizedBox(height: 8),
                Text(
                  '{name} is replaced with your name. Preview: ${renderGreetingText(textController.text, s.greetingShowName ? s.name : '')}',
                  style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 13,
                      height: 1.35,
                      color: p.muted),
                ),
                const SizedBox(height: 18),
                hourRow('Starts', draft.startHour,
                    (v) => draft.startHour = v,
                    max: 23),
                const SizedBox(height: 12),
                hourRow('Ends', draft.endHour, (v) => draft.endHour = v,
                    max: 24),
                const SizedBox(height: 8),
                Text(
                  draft.startHour == draft.endHour
                      ? 'Same start and end: this greeting covers the whole day.'
                      : draft.startHour > draft.endHour
                          ? 'Ends after midnight: this period wraps into the next day.'
                          : 'Covers ${hourLabel(draft.startHour)} to ${hourLabel(draft.endHour)}.',
                  style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 13,
                      height: 1.35,
                      color: p.muted),
                ),
                const SizedBox(height: 22),
                _PrimaryButton(
                  palette: p,
                  label: 'Save',
                  onTap: () => Navigator.of(context).pop('save'),
                ),
                if (s.greetingPeriods.length > 1) ...[
                  const SizedBox(height: 10),
                  Pressable(
                    scale: 0.98,
                    onTap: () => Navigator.of(context).pop('delete'),
                    child: Container(
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: p.field,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text('Delete period',
                          style: TextStyle(
                              fontFamily: 'sans-serif',
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                              color: p.danger)),
                    ),
                  ),
                ],
              ],
            ),
          ],
        );
      },
    ),
  );
  if (result == 'delete') {
    labelController.dispose();
    textController.dispose();
    s.greetingPeriods.removeAt(index);
    state.saveSettings();
    return;
  }
  if (result != 'save') {
    labelController.dispose();
    textController.dispose();
    return;
  }
  draft.label = labelController.text.trim().isEmpty
      ? 'Period'
      : labelController.text.trim();
  draft.text = textController.text.trim().isEmpty
      ? 'Hello, {name}'
      : textController.text.trim();
  labelController.dispose();
  textController.dispose();
  s.greetingPeriods[index] = draft;
  state.saveSettings();
}


// ------------------------------------------------------- greeting page

/// Dedicated greeting customization page (2.6). Settings shows a
/// single row; everything lives here: live preview exactly as the
/// home header renders it, size, alignment, typeface, weight,
/// date/name toggles, and the time periods.
class _GreetingPage extends StatelessWidget {
  const _GreetingPage({required this.state, required this.palette});
  final AppState state;
  final Palette palette;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: state,
          builder: (context, _) {
            final s = state.settings;
            final textAlign = switch (s.greetingAlign) {
              1 => TextAlign.center,
              2 => TextAlign.end,
              _ => TextAlign.start,
            };
            Widget labelled(String label, Widget child) => Padding(
                  padding: const EdgeInsets.fromLTRB(18, 15, 18, 17),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label,
                          style: TextStyle(
                              fontFamily: 'sans-serif',
                              fontSize: 15.5,
                              color: p.ink)),
                      const SizedBox(height: 12),
                      child,
                    ],
                  ),
                );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                thoughtsPageHeader(context, p, 'Greeting',
                    subtitle: 'How Thoughts says hello, and when'),
                Expanded(
                  child: ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 44),
                    children: [
                      thoughtsSection(p, 'Preview'),
                      thoughtsCard(p, [
                        Padding(
                          padding:
                              const EdgeInsets.fromLTRB(18, 16, 18, 18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (s.greetingShowDate) ...[
                                SizedBox(
                                  width: double.infinity,
                                  child: Text(Fmt.headerDate(),
                                      textAlign: textAlign,
                                      style: TextStyle(
                                          fontFamily: 'sans-serif',
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                          letterSpacing: 0.3,
                                          color: p.muted)),
                                ),
                                const SizedBox(height: 5),
                              ],
                              SizedBox(
                                width: double.infinity,
                                child: Text(
                                  currentGreeting(state),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: textAlign,
                                  style: TextStyle(
                                      fontFamily: fontFamilyFor(
                                          s.greetingFont,
                                          customFamily:
                                              state.customFontLoaded
                                                  ? s.customFontFamily
                                                  : ''),
                                      fontSize:
                                          s.greetingSize.toDouble(),
                                      fontWeight: greetingFontWeight(
                                          s.greetingWeight),
                                      color: p.ink),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ]),
                      thoughtsSection(p, 'Appearance'),
                      thoughtsCard(p, [
                        Padding(
                          padding:
                              const EdgeInsets.fromLTRB(18, 15, 18, 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text('Greeting size',
                                        style: TextStyle(
                                            fontFamily: 'sans-serif',
                                            fontSize: 15.5,
                                            color: p.ink)),
                                  ),
                                  Text('${s.greetingSize} px',
                                      style: TextStyle(
                                          fontFamily: 'sans-serif',
                                          fontSize: 14,
                                          color: p.muted)),
                                ],
                              ),
                              SliderTheme(
                                data: SliderThemeData(
                                  activeTrackColor: p.accent,
                                  inactiveTrackColor: p.line,
                                  thumbColor: p.accent,
                                  overlayColor: p.accent
                                      .withValues(alpha: 0.12),
                                  trackHeight: 4,
                                ),
                                child: Slider(
                                  value: s.greetingSize.toDouble(),
                                  min: 20,
                                  max: 40,
                                  divisions: 20,
                                  onChanged: (v) {
                                    final next = v.round();
                                    if (next == s.greetingSize) return;
                                    s.greetingSize = next;
                                    Feel.select();
                                    state.refresh();
                                  },
                                  onChangeEnd: (_) =>
                                      state.saveSettings(),
                                ),
                              ),
                            ],
                          ),
                        ),
                        thoughtsHairline(p),
                        labelled(
                          'Alignment',
                          Segmented(
                            palette: p,
                            options: const ['Left', 'Centre', 'Right'],
                            selected: s.greetingAlign,
                            onChanged: (i) {
                              s.greetingAlign = i;
                              state.saveSettings();
                            },
                          ),
                        ),
                        thoughtsHairline(p),
                        labelled(
                          'Typeface',
                          Segmented(
                            palette: p,
                            options: state.customFontLoaded
                                ? const [
                                    'Serif',
                                    'Sans',
                                    'Mono',
                                    'Custom'
                                  ]
                                : const ['Serif', 'Sans', 'Mono'],
                            selected: s.greetingFont.clamp(
                                0, state.customFontLoaded ? 3 : 2),
                            onChanged: (i) {
                              s.greetingFont = i;
                              state.saveSettings();
                            },
                          ),
                        ),
                        thoughtsHairline(p),
                        labelled(
                          'Weight',
                          Segmented(
                            palette: p,
                            options: const [
                              'Regular',
                              'Semibold',
                              'Bold'
                            ],
                            selected: s.greetingWeight,
                            onChanged: (i) {
                              s.greetingWeight = i;
                              state.saveSettings();
                            },
                          ),
                        ),
                        thoughtsHairline(p),
                        thoughtsToggleRow(
                            p,
                            'Show date',
                            'The day and date above the greeting',
                            s.greetingShowDate, (v) {
                          s.greetingShowDate = v;
                          state.saveSettings();
                        }),
                        thoughtsHairline(p),
                        thoughtsToggleRow(
                            p,
                            'Show my name',
                            'Turn off to hide {name} in every greeting',
                            s.greetingShowName, (v) {
                          s.greetingShowName = v;
                          state.saveSettings();
                        }),
                      ]),
                      thoughtsSection(p, 'Time periods'),
                      thoughtsCard(p, [
                        Padding(
                          padding:
                              const EdgeInsets.fromLTRB(18, 15, 18, 6),
                          child: Text(
                            'Tap a period to change its hours or words. Use {name} where your name should appear. The first period covering the current time wins; hours no period covers use the standard greeting.',
                            style: TextStyle(
                                fontFamily: 'sans-serif',
                                fontSize: 13,
                                height: 1.35,
                                color: p.muted),
                          ),
                        ),
                        for (var i = 0;
                            i < s.greetingPeriods.length;
                            i++) ...[
                          thoughtsHairline(p),
                          thoughtsSettingRow(
                            p,
                            title: s.greetingPeriods[i].label,
                            subtitle:
                                '${hourLabel(s.greetingPeriods[i].startHour)} – ${hourLabel(s.greetingPeriods[i].endHour)}  ·  ${s.greetingPeriods[i].text}',
                            onTap: () =>
                                editGreetingPeriod(context, state, p, i),
                          ),
                        ],
                        thoughtsHairline(p),
                        if (s.greetingPeriods.length < 12)
                          thoughtsSettingRow(
                            p,
                            title: 'Add period',
                            subtitle: 'A greeting for your own hours',
                            onTap: () async {
                              s.greetingPeriods.add(GreetingPeriod(
                                  label: 'Custom',
                                  startHour: 18,
                                  endHour: 21,
                                  text: 'Good evening, {name}'));
                              state.saveSettings();
                              await editGreetingPeriod(context, state, p,
                                  s.greetingPeriods.length - 1);
                            },
                          ),
                        thoughtsHairline(p),
                        thoughtsSettingRow(
                          p,
                          title: 'Reset greetings',
                          subtitle:
                              'Standard times, words and appearance',
                          onTap: () {
                            s.greetingPeriods = defaultGreetingPeriods();
                            s.greetingSize = 30;
                            s.greetingAlign = 0;
                            s.greetingShowDate = true;
                            s.greetingShowName = true;
                            s.greetingFont = 0;
                            s.greetingWeight = 1;
                            state.saveSettings();
                            showThoughtsToast(context,
                                palette: p, message: 'Greetings reset');
                          },
                        ),
                      ]),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------- about page

/// Dedicated About page (2.6): Application and Developer tiles,
/// plus three quiet Easter eggs (Folio-style):
/// 1. Tap the logo or version 7 times -- a hidden card appears
///    with a dot celebration; taps 4-6 tease with a countdown
///    toast. Tapping 7 more hides it again.
/// 2. Long-press the logo -- it does a full spring spin and the
///    mint dot "listens" (toast).
/// 3. Long-press the Package row -- reveals the build codename
///    line under the tiles.
/// All respect reduce motion (no spin/celebration animation) and
/// the haptics toggle. No blue anywhere.
class _AboutPage extends StatefulWidget {
  const _AboutPage({required this.state, required this.palette});
  final AppState state;
  final Palette palette;

  @override
  State<_AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<_AboutPage> {
  AppState get state => widget.state;
  Palette get p => widget.palette;

  int _taps = 0;
  bool _revealed = false;
  bool _codename = false;
  double _logoTurns = 0;

  void _eggTap() {
    setState(() => _taps++);
    if (_taps >= 7) {
      setState(() {
        _taps = 0;
        _revealed = !_revealed;
      });
      if (_revealed) Feel.success();
      return;
    }
    if (_taps >= 4) {
      showThoughtsToast(context,
          palette: p,
          message: '${7 - _taps} more ${7 - _taps == 1 ? 'tap' : 'taps'}…');
    }
  }

  Widget _tileHeading(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
        child: Text(title,
            style: TextStyle(
                fontFamily: 'sans-serif',
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.1,
                color: p.faint)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            thoughtsPageHeader(context, p, 'About',
                subtitle: 'Thoughts Chat $kVersion · Experimental'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 44),
                children: [
                  thoughtsCard(p, [
                    _tileHeading('APPLICATION'),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Pressable(
                                semanticsLabel: 'Thoughts logo',
                                onTap: _eggTap,
                                onLongPress: () {
                                  setState(() => _logoTurns += 1);
                                  showThoughtsToast(context,
                                      palette: p,
                                      message:
                                          'The mint dot is listening.');
                                },
                                child: AnimatedRotation(
                                  turns: Feel.reduceMotion
                                      ? 0
                                      : _logoTurns,
                                  duration: Feel.d(720),
                                  curve: kSpringCurve,
                                  child: const ThoughtsLogo(size: 54),
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text('Thoughts Chat',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontFamily: 'serif',
                                            fontSize: 27,
                                            fontWeight: FontWeight.w600,
                                            color: p.ink)),
                                    Pressable(
                                      semanticsLabel: 'Version $kVersion',
                                      onTap: _eggTap,
                                      child: Padding(
                                        padding: const EdgeInsets.only(
                                            top: 2, bottom: 4),
                                        child: Text('Version $kVersion',
                                            maxLines: 1,
                                            overflow:
                                                TextOverflow.ellipsis,
                                            style: TextStyle(
                                                fontFamily: 'sans-serif',
                                                fontSize: 13,
                                                color: p.muted)),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'EXPERIMENTAL build. Thoughts with a chat-style UI: reactions, polls, disappearing and scheduled thoughts, chat import/export. Everything stays on your device; backups still import into Thoughts.',
                            style: TextStyle(
                                fontFamily: 'sans-serif',
                                fontSize: 14,
                                height: 1.4,
                                color: p.muted),
                          ),
                        ],
                      ),
                    ),
                    thoughtsHairline(p),
                    // Long-press reveals the codename (egg 3); a
                    // plain tap copies the package name.
                    Pressable(
                      scale: 0.99,
                      semanticsLabel: 'Package com.thoughts.chat',
                      onTap: () async {
                        await Clipboard.setData(
                            const ClipboardData(text: 'com.thoughts.chat'));
                        if (context.mounted) {
                          showThoughtsToast(context,
                              palette: p, message: 'Package copied');
                        }
                      },
                      onLongPress: () {
                        setState(() => _codename = !_codename);
                        Feel.success();
                      },
                      child: Padding(
                        padding:
                            const EdgeInsets.fromLTRB(18, 15, 14, 15),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  Text('Package',
                                      style: TextStyle(
                                          fontFamily: 'sans-serif',
                                          fontSize: 15.5,
                                          color: p.ink)),
                                  const SizedBox(height: 3),
                                  Text('com.thoughts.chat',
                                      style: TextStyle(
                                          fontFamily: 'sans-serif',
                                          fontSize: 13,
                                          color: p.muted)),
                                ],
                              ),
                            ),
                            Icon(Icons.copy_outlined,
                                size: 18, color: p.faint),
                          ],
                        ),
                      ),
                    ),
                    thoughtsHairline(p),
                    thoughtsSettingRow(
                      p,
                      title: 'Your data',
                      subtitle:
                          'Stored only on this device. No account, no cloud, no analytics.',
                    ),
                  ]),
                  AnimatedSize(
                    duration: Feel.d(Motion.medium),
                    curve: kIosCurve,
                    alignment: Alignment.topCenter,
                    child: !_revealed
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            padding: const EdgeInsets.only(top: 14),
                            child: thoughtsCard(p, [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                    18, 16, 18, 18),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        for (var i = 0; i < 12; i++)
                                          Entrance(
                                            index: i,
                                            child: Container(
                                              width: 7,
                                              height: 7,
                                              margin: const EdgeInsets.only(
                                                  right: 6),
                                              decoration: BoxDecoration(
                                                color: i.isEven
                                                    ? p.accent
                                                    : p.faint,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 14),
                                    Text('You found the quiet corner.',
                                        style: TextStyle(
                                            fontFamily: 'serif',
                                            fontSize: 19,
                                            fontWeight: FontWeight.w600,
                                            color: p.ink)),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Thoughts was made slowly, on purpose — one thought at a time. Thank you for writing in it.',
                                      style: TextStyle(
                                          fontFamily: 'sans-serif',
                                          fontSize: 14,
                                          height: 1.4,
                                          color: p.muted),
                                    ),
                                  ],
                                ),
                              ),
                            ]),
                          ),
                  ),
                  const SizedBox(height: 14),
                  thoughtsCard(p, [
                    _tileHeading('DEVELOPER'),
                    thoughtsSettingRow(
                      p,
                      title: 'Aby Bijo',
                      subtitle: 'Designed and built Thoughts',
                    ),
                    thoughtsHairline(p),
                    thoughtsSettingRow(
                      p,
                      title: 'GitHub',
                      subtitle: 'github.com/abybijo',
                      onTap: () => openThoughtsLink(
                          context, state, p, 'https://github.com/abybijo'),
                    ),
                    thoughtsHairline(p),
                    thoughtsSettingRow(
                      p,
                      title: 'LinkedIn',
                      subtitle: 'Aby Bijo',
                      onTap: () => openThoughtsLink(context, state, p,
                          'https://www.linkedin.com/in/aby-bijo-102359282'),
                    ),
                    thoughtsHairline(p),
                    thoughtsSettingRow(
                      p,
                      title: 'Buy me a coffee',
                      subtitle: 'If Thoughts is useful to you',
                      onTap: () => openThoughtsLink(context, state, p,
                          'https://www.buymeacoffee.com/AbyBijo'),
                    ),
                  ]),
                  AnimatedSize(
                    duration: Feel.d(Motion.medium),
                    curve: kIosCurve,
                    child: !_codename
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            padding: const EdgeInsets.only(top: 18),
                            child: Center(
                              child: Text(
                                'Build 4 · Codename: Warm Paper',
                                style: TextStyle(
                                    fontFamily: 'sans-serif',
                                    fontSize: 12.5,
                                    fontStyle: FontStyle.italic,
                                    color: p.faint),
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}


// ---------------------------------------------------- recently deleted

class _TrashPage extends StatefulWidget {
  const _TrashPage({required this.state, required this.palette});
  final AppState state;
  final Palette palette;

  @override
  State<_TrashPage> createState() => _TrashPageState();
}

class _TrashPageState extends State<_TrashPage> {
  AppState get state => widget.state;
  Palette get p => widget.palette;

  Future<void> _empty() async {
    final count = state.store.trash.length;
    final result = await showThoughtsSheet<bool>(
      context,
      palette: p,
      initialSize: 0.38,
      builder: (context, scroll) => ListView(
        controller: scroll,
        shrinkWrap: true,
        keyboardDismissBehavior:
            ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
        children: [
          Text('Empty Recently deleted?',
              style: TextStyle(
                  fontFamily: 'serif',
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: p.ink)),
          const SizedBox(height: 10),
          Text(
            '$count ${count == 1 ? 'thought' : 'thoughts'} will be permanently deleted. This cannot be undone.',
            style: TextStyle(
                fontFamily: 'sans-serif',
                fontSize: 14.5,
                height: 1.4,
                color: p.muted),
          ),
          const SizedBox(height: 24),
          Pressable(
            scale: 0.98,
            onTap: () => Navigator.of(context).pop(true),
            child: Container(
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: p.danger,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Text('Empty',
                  style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Colors.white)),
            ),
          ),
          const SizedBox(height: 10),
          Pressable(
            scale: 0.98,
            onTap: () => Navigator.of(context).pop(false),
            child: Container(
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: p.field,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text('Cancel',
                  style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 16,
                      color: p.ink)),
            ),
          ),
        ],
      ),
    );
    if (result != true) return;
    state.store.emptyTrash();
    state.saveNotes();
    state.refresh();
    setState(() {});
    if (mounted) {
      showThoughtsToast(context,
          palette: p, message: 'Recently deleted emptied');
    }
  }

  @override
  Widget build(BuildContext context) {
    final trash = state.store.trash;
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 20, 8),
              child: Row(
                children: [
                  Pressable(
                    semanticsLabel: 'Back',
                    onTap: () => Navigator.of(context).pop(),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Icon(Icons.arrow_back_rounded,
                          size: 24, color: p.ink),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text('Recently deleted',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontFamily: 'serif',
                            fontSize: 26,
                            fontWeight: FontWeight.w600,
                            color: p.ink)),
                  ),
                  if (trash.isNotEmpty)
                    Pressable(
                      onTap: _empty,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        child: Text('Empty',
                            style: TextStyle(
                                fontFamily: 'sans-serif',
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: p.danger)),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: Feel.d(Motion.medium),
                switchInCurve: kIosCurve,
                switchOutCurve: kIosCurve,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: child,
                ),
                child: trash.isEmpty
                  ? Center(
                      key: const ValueKey<String>('empty-trash'),
                      child: Padding(
                        padding: const EdgeInsets.all(40),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.delete_outline_rounded,
                                size: 36, color: p.faint),
                            const SizedBox(height: 16),
                            Text('Nothing deleted',
                                style: TextStyle(
                                    fontFamily: 'serif',
                                    fontSize: 23,
                                    fontStyle: FontStyle.italic,
                                    color: p.ink)),
                            const SizedBox(height: 10),
                            Text(
                              'Thoughts you delete wait here,\nready to be restored.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontFamily: 'sans-serif',
                                  fontSize: 14,
                                  height: 1.4,
                                  color: p.muted),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      key: const PageStorageKey<String>('trash-list'),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      cacheExtent: 700,
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                      itemCount: trash.length,
                      itemBuilder: (context, index) {
                        final n = trash[index];
                        return Entrance(
                          key: ValueKey<String>('trash-${n.id}'),
                          index: index,
                          id: 'trash-${n.id}',
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding:
                                const EdgeInsets.fromLTRB(18, 15, 14, 12),
                            decoration: BoxDecoration(
                              color: p.surface,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                  color: p.line.withValues(alpha: 0.65)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: n.h.isEmpty
                                          ? const SizedBox.shrink()
                                          : Text(n.h,
                                              style: TextStyle(
                                                  fontFamily:
                                                      state.fontFamily,
                                                  fontSize: 18,
                                                  fontWeight:
                                                      FontWeight.w700,
                                                  color: p.ink)),
                                    ),
                                    const SizedBox(width: 12),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                          maxWidth: 180),
                                      child: Text(Fmt.deleted(n),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.end,
                                          style: TextStyle(
                                              fontFamily: 'sans-serif',
                                              fontSize: 11.5,
                                              color: p.faint)),
                                    ),
                                  ],
                                ),
                                if (n.h.isNotEmpty)
                                  const SizedBox(height: 6),
                                Text(
                                  n.b,
                                  maxLines: 6,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontFamily:
                                          state.fontFamily,
                                      fontSize:
                                          state.settings.size.toDouble(),
                                      height: 1.42,
                                      color: p.ink),
                                ),
                                const SizedBox(height: 10),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: Pressable(
                                  semanticsLabel: 'Restore thought',
                                  onTap: () {
                                    state.store.restore(n.id);
                                    state.saveNotes();
                                    state.refresh();
                                    setState(() {});
                                    showThoughtsToast(context,
                                        palette: p,
                                        message: 'Thought restored');
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 9),
                                    decoration: BoxDecoration(
                                      color:
                                          p.accent.withValues(alpha: 0.13),
                                      borderRadius:
                                          BorderRadius.circular(20),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.restore_rounded,
                                            size: 17, color: p.accent),
                                        const SizedBox(width: 7),
                                        Text('Restore',
                                            style: TextStyle(
                                                fontFamily: 'sans-serif',
                                                fontSize: 14,
                                                fontWeight: FontWeight.w600,
                                                color: p.accent)),
                                      ],
                                    ),
                                  ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ lock

class _LockScreen extends StatefulWidget {
  const _LockScreen({
    super.key,
    required this.state,
    required this.palette,
    required this.onUnlocked,
  });
  final AppState state;
  final Palette palette;
  final VoidCallback onUnlocked;

  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  String _entered = '';
  int _shakeCount = 0;
  Timer? _verifyTimer;

  Palette get p => widget.palette;

  @override
  void initState() {
    super.initState();
    if (widget.state.settings.biometricEnabled) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _tryBiometric());
    }
  }

  Future<void> _tryBiometric() async {
    widget.state.suppressNextLock = true;
    final ok = await PlatformBridge.instance.biometricAuth();
    widget.state.suppressNextLock = false;
    if (ok && mounted) {
      Feel.success();
      widget.onUnlocked();
    }
  }

  void _digit(String d) {
    if (_entered.length >= 8) return;
    setState(() => _entered += d);
    _verifyTimer?.cancel();
    if (_entered.length >= 8) {
      _check();
    } else if (_entered.length >= 4) {
      // Variable-length PIN with no Enter key: verify after a short
      // pause, so longer PINs can still be typed.
      _verifyTimer = Timer(const Duration(milliseconds: 650), _check);
    }
  }

  Future<void> _check() async {
    final entered = _entered;
    if (entered.length < 4) return;
    final s = widget.state.settings;
    final ok = await verifyPinAsync(entered, s.pinSalt, s.pinHash);
    if (!mounted || _entered != entered) return;
    if (ok) {
      Feel.success();
      widget.onUnlocked();
    } else {
      setState(() {
        _shakeCount++;
        _entered = '';
      });
      Feel.thud();
    }
  }

  @override
  void dispose() {
    _verifyTimer?.cancel();
    super.dispose();
  }

  Widget _key(String label, VoidCallback onTap, {IconData? icon}) {
    return Pressable(
      scale: 0.92,
      onTap: onTap,
      child: Container(
        width: 72,
        height: 72,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: p.field,
          shape: BoxShape.circle,
        ),
        child: icon != null
            ? Icon(icon, size: 26, color: p.ink)
            : Text(label,
                style: TextStyle(
                    fontFamily: 'sans-serif',
                    fontSize: 26,
                    fontWeight: FontWeight.w500,
                    color: p.ink)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ThoughtsLogo(size: 64),
                const SizedBox(height: 24),
                Text('Thoughts is locked',
                    style: TextStyle(
                        fontFamily: 'serif',
                        fontSize: 25,
                        fontWeight: FontWeight.w600,
                        color: p.ink)),
                const SizedBox(height: 8),
                Text('Enter your PIN',
                    style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: 14,
                        color: p.muted)),
                const SizedBox(height: 26),
                TweenAnimationBuilder<double>(
                  key: ValueKey<int>(_shakeCount),
                  tween: Tween<double>(begin: 0, end: 1),
                  duration: Feel.d(_shakeCount == 0 ? 0 : 380),
                  builder: (context, t, child) {
                    final dx = _shakeCount == 0
                        ? 0.0
                        : (t < 0.25
                            ? -8 * (t / 0.25)
                            : t < 0.5
                                ? -8 + 16 * ((t - 0.25) / 0.25)
                                : t < 0.75
                                    ? 8 - 12 * ((t - 0.5) / 0.25)
                                    : -4 + 4 * ((t - 0.75) / 0.25));
                    return Transform.translate(
                        offset: Offset(dx, 0), child: child);
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < 8; i++)
                        AnimatedContainer(
                          duration: Feel.d(Motion.micro),
                          curve: kSpringCurve,
                          margin: const EdgeInsets.symmetric(horizontal: 5),
                          width: i < _entered.length ? 13 : 11,
                          height: i < _entered.length ? 13 : 11,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i < _entered.length
                                ? p.accent
                                : Colors.transparent,
                            border: Border.all(
                                color: i < _entered.length
                                    ? p.accent
                                    : p.faint),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 34),
                for (final row in const [
                  ['1', '2', '3'],
                  ['4', '5', '6'],
                  ['7', '8', '9'],
                ])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final d in row) ...[
                          _key(d, () => _digit(d)),
                          if (d != row.last) const SizedBox(width: 22),
                        ],
                      ],
                    ),
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.state.settings.biometricEnabled)
                      _key('', _tryBiometric,
                          icon: Icons.fingerprint_rounded)
                    else
                      const SizedBox(width: 72, height: 72),
                    const SizedBox(width: 22),
                    _key('0', () => _digit('0')),
                    const SizedBox(width: 22),
                    _key(
                      '',
                      () {
                        _verifyTimer?.cancel();
                        if (_entered.isNotEmpty) {
                          setState(() => _entered =
                              _entered.substring(0, _entered.length - 1));
                        }
                      },
                      icon: Icons.backspace_outlined,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
