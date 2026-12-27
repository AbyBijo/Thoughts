// Thoughts 2.6.0 — a private, on-device notebook.
// Flutter rebuild of Thoughts 1.5.1 (com.thoughts.app).
// Catch your thoughts. Revisit anytime.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'core.dart';
import 'crypto.dart';
import 'platform.dart';
import 'ui_kit.dart';

const String kVersion = '2.6.0';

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
              title: 'Thoughts',
              debugShowCheckedModeBanner: false,
              scrollBehavior: const ThoughtsScrollBehavior(),
              theme: ThemeData(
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
                  statusBarIconBrightness:
                      palette.dark ? Brightness.light : Brightness.dark,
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
              child: Text('Thoughts',
                  style: TextStyle(
                      fontFamily: 'serif',
                      fontSize: 36,
                      fontWeight: FontWeight.w600,
                      color: palette.ink)),
            ),
            const SizedBox(height: 8),
            Entrance(
              index: 3,
              child: Text('Catch your thoughts. Revisit anytime.',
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
                  'Catch your thoughts,\nRevisit anytime.',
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
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  @override
  void dispose() {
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
    return state.store.notes.where((n) {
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
      state.store.add(heading, body);
      state.saveNotes();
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

  void _showActions(Note n) {
    showThoughtsSheet<void>(
      context,
      palette: p,
      initialSize: 0.62,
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
                  const EdgeInsets.symmetric(horizontal: 24, vertical: 15),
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
          padding: const EdgeInsets.only(top: 14, bottom: 28),
          children: [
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
            row(Icons.edit_outlined, 'Edit', () => _startEdit(n)),
            row(Icons.copy_outlined, 'Copy', () => _copyNote(n)),
            row(Icons.share_outlined, 'Share', () => _shareNote(n)),
            row(
              n.favorite ? Icons.star_rounded : Icons.star_border_rounded,
              n.favorite ? 'Remove favorite' : 'Add favorite',
              () => _toggleFavorite(n),
            ),
            row(
              n.pinned
                  ? Icons.push_pin_rounded
                  : Icons.push_pin_outlined,
              n.pinned ? 'Unpin' : 'Pin to top',
              () => _togglePin(n),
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
              child: AnimatedSwitcher(
                duration: Feel.d(Motion.medium),
                switchInCurve: kIosCurve,
                switchOutCurve: kIosCurve,
                // Both pages fill the area and anchor to the top,
                // so neither is centred/resized mid-transition.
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
                  // Spatially coherent: Settings enters from the
                  // right, Notes returns from the left; the
                  // outgoing page travels the opposite way and
                  // fades out in the first 60% -- it moves with
                  // the transition instead of lingering frozen
                  // under the incoming page (reported 2026-12-27).
                  final toSettings = _tab > _prevTab;
                  final isIncoming = child.key ==
                      ValueKey<String>(_tab == 0 ? 'notes' : 'settings');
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
                  // Outgoing: animation runs 1 -> 0, so this
                  // tween carries it from rest to -enterDx while
                  // the interval curve fades it out early.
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
    final settings = state.settings;
    final align = switch (settings.greetingAlign) {
      1 => CrossAxisAlignment.center,
      2 => CrossAxisAlignment.end,
      _ => CrossAxisAlignment.start,
    };
    final textAlign = switch (settings.greetingAlign) {
      1 => TextAlign.center,
      2 => TextAlign.end,
      _ => TextAlign.start,
    };
    final name = settings.greetingShowName ? settings.name : '';
    final greeting =
        resolveGreeting(settings.greetingPeriods, name);
    final weight = switch (settings.greetingWeight) {
      0 => FontWeight.w400,
      2 => FontWeight.w700,
      _ => FontWeight.w600,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 10),
      child: Column(
        crossAxisAlignment: align,
        children: [
          if (settings.greetingShowDate) ...[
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
          AnimatedSwitcher(
            duration: Feel.d(Motion.medium),
            switchInCurve: kIosCurve,
            switchOutCurve: kIosCurve,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                        begin: const Offset(0, 0.18), end: Offset.zero)
                    .animate(animation),
                child: child,
              ),
            ),
            child: SizedBox(
              // Full width so centre/right alignment has room to
              // act; the key carries every presentation setting so
              // changing any of them animates to the new look.
              width: double.infinity,
              key: ValueKey<String>(
                  '$greeting|${settings.greetingSize}|${settings.greetingAlign}|${settings.greetingFont}|${settings.greetingWeight}'),
              child: Text(
                greeting,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: textAlign,
                style: TextStyle(
                    fontFamily: fontFamilyFor(settings.greetingFont,
                        customFamily: state.customFontLoaded
                            ? settings.customFontFamily
                            : ''),
                    fontSize: settings.greetingSize.toDouble(),
                    fontWeight: weight,
                    color: p.ink),
              ),
            ),
          ),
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
            tab(0, Icons.sticky_note_2_outlined, 'Notes'),
            tab(1, Icons.settings_outlined, 'Settings'),
          ],
        ),
      ),
    );
  }

  Widget _notesPage({required Key key}) {
    return Column(
      key: key,
      children: [
        _searchTools(),
        _filterChips(),
        Expanded(child: _notesList()),
        _composer(),
      ],
    );
  }

  Widget _searchTools() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 12, 6),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 48,
              child: TextField(
                controller: _search,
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
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide:
                        BorderSide(color: p.accent.withValues(alpha: 0.55)),
                  ),
                ),
                textInputAction: TextInputAction.search,
                onChanged: (v) => setState(() => _query = v),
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
        padding: const EdgeInsets.fromLTRB(20, 2, 20, 6),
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
              Icon(Icons.sticky_note_2_outlined, size: 36, color: p.faint),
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
                    : 'Write a thought below.\nPress and hold any thought to edit, copy or delete.',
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
                // Cards are expensive to build (markdown); keep a
                // generous cache so fast scrolling stays smooth on
                // mid-range phones.
                cacheExtent: 900,
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
                itemCount: scrolling.length + (showResurface ? 1 : 0),
                itemBuilder: (context, index) {
                  if (showResurface && index == 0) {
                    // Dismiss collapses smoothly instead of vanishing.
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
                  final note = scrolling[index - (showResurface ? 1 : 0)];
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
        );
      },
    );
  }

  /// The fixed pinned section: same cards, same interactions
  /// (tap, long-press, swipe, copy, favorite, unpin), capped in
  /// height with its own internal scrolling.
  Widget _pinnedSection(List<Note> pinned, double maxHeight) {
    return Container(
      key: const ValueKey<String>('pinned-section'),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.line)),
      ),
      // mainAxisSize.min is load-bearing: this Column sits inside
      // AnimatedSize inside the outer Column, so it is laid out
      // with unbounded height. The default MainAxisSize.max would
      // try to be infinitely tall and throw a layout error every
      // frame (that is what hung CI run #20's widget test).
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 8, 20, 8),
            child: Row(
              children: [
                Icon(Icons.push_pin_rounded, size: 14, color: p.accent),
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 200),
                  child: Text(
                  'Pinned',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                      color: p.accent),
                  ),
                ),
                if (pinned.length > 1) ...[
                  const SizedBox(width: 6),
                  Text(
                    '${pinned.length}',
                    style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: 12,
                        color: p.muted),
                  ),
                ],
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
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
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
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
      decoration: BoxDecoration(
        color: p.accent.withValues(alpha: p.dark ? 0.16 : 0.09),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.accent.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Pressable(
              scale: 0.99,
              onTap: () {
                setState(() => _highlightId = n.id);
                final key = _cardKeys[n.id];
                final ctx = key?.currentContext;
                if (ctx != null) {
                  Scrollable.ensureVisible(ctx,
                      duration: Feel.d(Motion.large),
                      curve: kIosCurve,
                      alignment: 0.25);
                }
                _highlightTimer?.cancel();
                _highlightTimer =
                    Timer(const Duration(seconds: 2), () {
                  if (mounted) setState(() => _highlightId = null);
                });
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.history_rounded, size: 16, color: p.accent),
                      const SizedBox(width: 7),
                      Text(
                        onThisDay ? 'On this day' : 'Revisit',
                        style: TextStyle(
                            fontFamily: 'sans-serif',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                            color: p.accent),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(Fmt.day(n.t),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontFamily: 'sans-serif',
                                fontSize: 12,
                                color: p.muted)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    n.h.isNotEmpty ? n.h : n.b,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontFamily: state.fontFamily,
                        fontSize: 16,
                        height: 1.35,
                        color: p.ink),
                  ),
                ],
              ),
            ),
          ),
          Pressable(
            semanticsLabel: 'Dismiss',
            onTap: () => setState(() => _resurfaceDismissed = true),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(Icons.close_rounded, size: 18, color: p.muted),
            ),
          ),
        ],
      ),
    );
  }

  Widget _noteCard(Note n) {
    final settings = state.settings;
    final long = estimateLines(n.b) > 12;
    final expanded = _expanded.contains(n.id);
    final baseStyle = TextStyle(
      fontFamily: state.fontFamily,
      fontSize: settings.size.toDouble(),
      height: 1.42,
      color: p.ink,
    );
    final cardKey = _cardKeys.putIfAbsent(n.id, () => GlobalKey());
    final highlighted = _highlightId == n.id;

    // Magnetic-detachment swipe (2.6): right = favorite (springs
    // back), left = delete (confirm gate, fly-out, collapse,
    // undo bar). See MagneticSwipeCard in ui_kit.dart.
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
        margin: const EdgeInsets.only(bottom: 12),
        child: Pressable(
          scale: 0.99,
          onTap: () => _showActions(n),
          onLongPress: () => _showActions(n),
          child: AnimatedContainer(
            duration: Feel.d(Motion.medium),
            curve: kIosCurve,
            padding: const EdgeInsets.fromLTRB(18, 15, 8, 6),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: highlighted
                    ? p.accent
                    : p.line.withValues(alpha: 0.65),
                width: highlighted ? 1.6 : 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: p.dark ? 0.18 : 0.04),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (n.pinned) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 3, right: 7),
                        child: PopIcon(
                          icon: Icons.push_pin_rounded,
                          active: true,
                          activeColor: p.accent,
                          inactiveColor: p.faint,
                          size: 15,
                        ),
                      ),
                    ],
                    Expanded(
                      child: n.h.isEmpty
                          ? const SizedBox.shrink()
                          : Text(
                              n.h,
                              style: TextStyle(
                                fontFamily: state.fontFamily,
                                fontSize: settings.size + 2.0,
                                fontWeight: FontWeight.w700,
                                height: 1.25,
                                color: p.ink,
                              ),
                            ),
                    ),
                    const SizedBox(width: 12),
                    // Capped so a long stamp ellipsizes instead of
                    // overflowing the header row on narrow phones.
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 180),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            Fmt.created(n, withTime: settings.showTime),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                                fontFamily: 'sans-serif',
                                fontSize: 11.5,
                                color: p.faint),
                          ),
                          if (n.e > 0)
                            Text(
                              Fmt.edited(n, withTime: settings.showTime),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.end,
                              style: TextStyle(
                                  fontFamily: 'sans-serif',
                                  fontSize: 11.5,
                                  color: p.faint),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (n.h.isNotEmpty) const SizedBox(height: 7),
                AnimatedSize(
                  duration: Feel.d(Motion.entrance),
                  curve: kIosCurve,
                  alignment: Alignment.topCenter,
                  child: MarkdownText(
                    text: n.b,
                    palette: p,
                    baseStyle: baseStyle,
                    enabled: settings.markdown,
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
                      padding: const EdgeInsets.only(top: 8, bottom: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            expanded ? 'Show less' : 'Show more',
                            style: TextStyle(
                                fontFamily: 'sans-serif',
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: p.accent),
                          ),
                          AnimatedRotation(
                            turns: expanded ? 0.5 : 0,
                            duration: Feel.d(Motion.small),
                            curve: kIosCurve,
                            child: Icon(Icons.expand_more_rounded,
                                size: 18, color: p.accent),
                          ),
                        ],
                      ),
                    ),
                  ),
                // Word count left, star + copy hard against the
                // card's right corner (2.6 -- they floated
                // centre-right before: a loose Flexible plus a
                // Spacer split the free space, and generous right
                // padding inset them further). Expanded takes all
                // free space, so the icons are right-justified at
                // every card width; 40px touch targets.
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${n.wordCount} ${n.wordCount == 1 ? 'word' : 'words'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontFamily: 'sans-serif',
                            fontSize: 11.5,
                            color: p.faint),
                      ),
                    ),
                    Pressable(
                      semanticsLabel:
                          n.favorite ? 'Remove favorite' : 'Add favorite',
                      onTap: () => _toggleFavorite(n),
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Center(
                          child: PopIcon(
                            icon: n.favorite
                                ? Icons.star_rounded
                                : Icons.star_border_rounded,
                            active: n.favorite,
                            activeColor: p.accent,
                            inactiveColor: p.faint,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                    Pressable(
                      semanticsLabel: 'Copy thought',
                      onTap: () => _copyNote(n),
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Center(
                          child: MorphCheckIcon(
                            icon: Icons.copy_outlined,
                            checked: _copiedId == n.id,
                            color:
                                _copiedId == n.id ? p.accent : p.faint,
                            size: 19,
                          ),
                        ),
                      ),
                    ),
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

  Widget _composer() {
    final settings = state.settings;
    final keyboardUp = MediaQuery.of(context).viewInsets.bottom > 0;
    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(top: BorderSide(color: p.line)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSize(
              duration: Feel.d(Motion.small),
              curve: kIosCurve,
              alignment: Alignment.bottomCenter,
              child: keyboardUp && _bodyFocus.hasFocus
                  ? _markdownToolbar()
                  : const SizedBox(width: double.infinity),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSize(
                    duration: Feel.d(Motion.small),
                    curve: kIosCurve,
                    alignment: Alignment.topCenter,
                    child: _editingId == null
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text('Editing thought',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontFamily: 'sans-serif',
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: p.accent)),
                                ),
                                const SizedBox(width: 12),
                                Pressable(
                                  semanticsLabel: 'Cancel editing',
                                  onTap: _cancelEdit,
                                  child: Icon(Icons.close_rounded,
                                      size: 20, color: p.muted),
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
                            padding: const EdgeInsets.only(bottom: 8),
                            child: SizedBox(
                              height: 48,
                              child: TextField(
                                controller: _heading,
                                focusNode: _headingFocus,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                style: TextStyle(
                                    fontFamily:
                                        state.fontFamily,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                    color: p.ink),
                                decoration:
                                    _fieldDecoration(p, 'Heading (optional)'),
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
                      Pressable(
                        semanticsLabel: 'Toggle heading',
                        onTap: () {
                          setState(() {
                            _headingOpen = !_headingOpen;
                            if (!_headingOpen) _heading.clear();
                          });
                          _onComposerChanged();
                          if (_headingOpen) _headingFocus.requestFocus();
                        },
                        child: SizedBox(
                          width: 44,
                          height: 48,
                          child: Center(
                            child: AnimatedContainer(
                              duration: Feel.d(Motion.small),
                              padding: const EdgeInsets.all(7),
                              decoration: BoxDecoration(
                                color: _headingOpen
                                    ? p.accent.withValues(alpha: 0.14)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(Icons.title_rounded,
                                  size: 22,
                                  color: _headingOpen ? p.accent : p.muted),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: TweenAnimationBuilder<double>(
                          key: ValueKey<int>(_shakeCount),
                          tween: Tween<double>(begin: 0, end: 1),
                          duration: Feel.d(_shakeCount == 0 ? 0 : 380),
                          builder: (context, t, child) {
                            final dx = _shakeCount == 0
                                ? 0.0
                                : (t < 0.25
                                    ? -7 * (t / 0.25)
                                    : t < 0.5
                                        ? -7 + 14 * ((t - 0.25) / 0.25)
                                        : t < 0.75
                                            ? 7 - 10 * ((t - 0.5) / 0.25)
                                            : -3 + 3 * ((t - 0.75) / 0.25));
                            return Transform.translate(
                                offset: Offset(dx, 0), child: child);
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
                            decoration:
                                _fieldDecoration(p, 'Write a thought…'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ValueListenableBuilder<bool>(
                        valueListenable: _canSend,
                        builder: (context, canSend, _) {
                          return Pressable(
                            semanticsLabel: 'Save thought',
                            scale: 0.92,
                            onTap: _submit,
                            child: AnimatedScale(
                              scale: canSend || _sendChecked ? 1 : 0.94,
                              duration: Feel.d(Motion.small),
                              curve: kSpringCurve,
                              child: AnimatedOpacity(
                              opacity: canSend || _sendChecked ? 1 : 0.35,
                              duration: Feel.d(Motion.micro),
                              child: AnimatedContainer(
                                duration: Feel.d(Motion.small),
                                curve: kIosCurve,
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: p.accent,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Center(
                                  child: MorphCheckIcon(
                                    icon: Icons.arrow_upward_rounded,
                                    checked: _sendChecked,
                                    color: p.accentOn,
                                    size: 23,
                                  ),
                                ),
                              ),
                            ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  // Word count only, hard right (2.6: the "Only on
                  // this device" label was removed at the owner's
                  // request -- the space is reclaimed and this row
                  // is tighter than the old two-label row).
                  Padding(
                    padding: const EdgeInsets.fromLTRB(44, 5, 4, 0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        ValueListenableBuilder<int>(
                          valueListenable: _words,
                          builder: (context, words, _) => Text(
                            '$words ${words == 1 ? 'word' : 'words'}',
                            style: TextStyle(
                                fontFamily: 'sans-serif',
                                fontSize: 11.5,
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
        _section('About'),
        _card([
          _settingRow(
            title: 'About Thoughts',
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
                subtitle: 'Thoughts $kVersion'),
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
                                    Text('Thoughts',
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
                            'Catch your thoughts, revisit anytime. A quiet notebook that keeps everything on your device.',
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
                      semanticsLabel: 'Package com.thoughts.app',
                      onTap: () async {
                        await Clipboard.setData(
                            const ClipboardData(text: 'com.thoughts.app'));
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
                                  Text('com.thoughts.app',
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
