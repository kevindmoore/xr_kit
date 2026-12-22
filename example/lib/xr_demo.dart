import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:xr_kit/xr_kit.dart';

import 'draw_order.dart';
import 'second_panel.dart'
    show secondPanelEntrypoint, secondPanelLibrary, toolbarEntrypoint;

/// One entry in the example's event log.
@immutable
class XrEvent {
  const XrEvent(this.time, this.kind, this.message);

  final DateTime time;
  final XrEventKind kind;
  final String message;
}

enum XrEventKind { change, request, error, test }

/// App-wide state for the example: the shared [XrKit], the latest
/// capabilities, an event log, and the automated hardware checks.
///
/// Every public xr_kit feature is exercised from here so the screens stay
/// thin and the behaviour is testable with `FakeXrKitPlatform`.
class XrDemo extends ChangeNotifier {
  XrDemo({required XrKit Function() createController})
    : _createController = createController,
      xr = createController() {
    _changes = xr.capabilityChanges.listen(
      _onCaps,
      onError: (Object e) => _log(XrEventKind.error, 'Change stream: $e'),
    );
    refresh();
  }

  static const int maxEvents = 200;

  final XrKit Function() _createController;

  /// The controller shared by every screen.
  final XrKit xr;

  StreamSubscription<XrCapabilities>? _changes;
  _ModeWaiter? _waiter;

  XrCapabilities? get capabilities => _caps;
  XrCapabilities? _caps;

  /// Newest first.
  List<XrEvent> get events => List.unmodifiable(_events.reversed);
  final List<XrEvent> _events = [];

  /// Number of observed space-mode changes since launch.
  int get transitions => _transitions;
  int _transitions = 0;

  /// True while a request or automated check is running.
  bool get busy => _busy;
  bool _busy = false;

  /// Last error from a request, for inline display.
  String? get lastError => _lastError;
  String? _lastError;

  /// Progress or result of the latest automated check.
  String? get testStatus => _testStatus;
  String? _testStatus;

  /// The panel draw-order repro, shown in Diagnostics.
  late final DrawOrderTest drawOrder = DrawOrderTest(xr);

  @override
  void dispose() {
    drawOrder.dispose();
    _changes?.cancel();
    _waiter?.cancel();
    xr.dispose();
    super.dispose();
  }

  /// How the display shows content, read with the capabilities.
  XrDisplayBlendMode? get displayBlendMode => _displayBlendMode;
  XrDisplayBlendMode? _displayBlendMode;

  Future<void> refresh() async {
    try {
      _displayBlendMode = await xr.displayBlendMode();
      _onCaps(await xr.capabilities(), source: 'query');
    } on XrException catch (e) {
      _fail('Capabilities', e);
    }
  }

  /// Switches to whichever space is currently allowed.
  Future<void> toggleSpace() async {
    final caps = _caps;
    if (caps == null) return;
    if (caps.canRequestFullSpace) {
      await requestFullSpace();
    } else if (caps.canRequestHomeSpace) {
      await requestHomeSpace();
    }
  }

  Future<bool> requestFullSpace() =>
      _request('Full Space', xr.requestFullSpace);

  Future<bool> requestHomeSpace() =>
      _request('Home Space', xr.requestHomeSpace);

  /// Panel id of the side panel from [openPanel].
  static const String sidePanelId = 'side';

  /// Panel id of the toolbar from [openToolbar].
  static const String toolbarPanelId = 'toolbar';

  /// Open experimental panels by id, in the order they were opened.
  Map<String, XrExperimentalPanel> get panels => Map.unmodifiable(_panels);
  final Map<String, XrExperimentalPanel> _panels = {};

  /// The open side panel, or null.
  XrExperimentalPanel? get panel => _panels[sidePanelId];

  /// The open toolbar, or null.
  XrExperimentalPanel? get toolbar => _panels[toolbarPanelId];

  /// When true, entering Full Space opens the second panel, so the switch
  /// has a visible payoff (a single panel looks the same in both spaces).
  /// Skipped during the round-trip check.
  bool get autoOpenPanel => _autoOpenPanel;
  bool _autoOpenPanel = true;
  set autoOpenPanel(bool value) {
    _autoOpenPanel = value;
    notifyListeners();
  }

  bool _roundTripsRunning = false;

  /// Edge of the main panel the second panel opens against.
  XrPanelPlacement get placement => _placement;
  XrPanelPlacement _placement = XrPanelPlacement.right;
  set placement(XrPanelPlacement value) {
    _placement = value;
    notifyListeners();
  }

  /// Whether the side panel sticks to a wall or table when dragged near
  /// one. Needs the scene understanding permission (Tracking tab).
  bool get pinToSurfaces => _pinToSurfaces;
  bool _pinToSurfaces = false;
  set pinToSurfaces(bool value) {
    _pinToSurfaces = value;
    notifyListeners();
  }

  /// Whether the side panel stays where it opened when the main panel
  /// moves (attached to the activity space) instead of following it.
  bool get panelStaysPut => _panelStaysPut;
  bool _panelStaysPut = false;
  set panelStaysPut(bool value) {
    _panelStaysPut = value;
    notifyListeners();
  }

  /// Experimental (plan row 06): opens [secondPanelEntrypoint] in its own
  /// panel at [placement] and logs its startup time. Replaces an open side
  /// panel; the toolbar stays.
  Future<bool> openPanel(XrPanelRenderMode mode) => _openPanel(
    sidePanelId,
    () => xr.openExperimentalPanel(
      id: sidePanelId,
      entrypoint: secondPanelEntrypoint,
      libraryUri: secondPanelLibrary,
      renderMode: mode,
      placement: _placement,
      pinToSurfaces: _pinToSurfaces,
      parent: _panelStaysPut
          ? XrPanelParent.activitySpace
          : XrPanelParent.mainPanel,
    ),
  );

  /// Opens the orbiter-style toolbar: a short, wide panel below the main
  /// panel. It has its own id, so it opens alongside the side panel.
  Future<bool> openToolbar() => _openPanel(
    toolbarPanelId,
    () => xr.openExperimentalPanel(
      id: toolbarPanelId,
      entrypoint: toolbarEntrypoint,
      libraryUri: secondPanelLibrary,
      placement: XrPanelPlacement.below,
      widthPx: 640,
      heightPx: 160,
    ),
  );

  Future<bool> _openPanel(
    String id,
    Future<XrExperimentalPanel> Function() open,
  ) async {
    _setBusy(true);
    _lastError = null;
    // Opening an open id replaces it, so drop it first in case this fails.
    _panels.remove(id);
    try {
      final panel = _panels[id] = await open();
      _log(XrEventKind.request, 'Panel open: $panel');
      return true;
    } on XrException catch (e) {
      _fail('Second panel', e);
      return false;
    } finally {
      _setBusy(false);
    }
  }

  /// Closes the side panel, leaving the toolbar open.
  Future<bool> closePanel() => _closePanel(sidePanelId);

  /// Closes the toolbar, leaving the side panel open.
  Future<bool> closeToolbar() => _closePanel(toolbarPanelId);

  Future<bool> _closePanel(String id) async {
    final ok = await _request(
      'Close $id panel',
      () => xr.closeExperimentalPanel(id: id),
    );
    if (ok) _panels.remove(id);
    notifyListeners();
    return ok;
  }

  /// Forgets where the user left each closed panel, so they reopen at
  /// their placement. Open panels are untouched.
  Future<bool> forgetPanelPositions() async {
    final ok = await _request(
      'Forget panel positions',
      xr.forgetExperimentalPanelPose,
    );
    notifyListeners();
    return ok;
  }

  void clearLog() {
    _events.clear();
    notifyListeners();
  }

  /// Plan section 2, step 5: repeat mode changes and confirm each one is
  /// observed through [XrKit.capabilityChanges].
  Future<void> runRoundTrips({
    int count = 10,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (_busy) return;
    final start = _caps;
    if (start == null ||
        !(start.canRequestFullSpace || start.canRequestHomeSpace)) {
      _setTest('Round trips: space switching is unavailable on this device.');
      return;
    }
    final firstTarget = start.canRequestFullSpace
        ? XrSpaceMode.full
        : XrSpaceMode.home;
    final secondTarget = firstTarget == XrSpaceMode.full
        ? XrSpaceMode.home
        : XrSpaceMode.full;
    _setBusy(true);
    _roundTripsRunning = true;
    var passed = 0;
    try {
      for (var i = 1; i <= count; i++) {
        for (final target in [firstTarget, secondTarget]) {
          _setTest('Round trip $i/$count: requesting ${target.name}…');
          final reached = _waitForMode(target, timeout);
          final ok = target == XrSpaceMode.full
              ? await _request('Full Space', xr.requestFullSpace, track: false)
              : await _request('Home Space', xr.requestHomeSpace, track: false);
          if (!ok) {
            _waiter?.cancel();
            throw _CheckFailed('request for ${target.name} failed');
          }
          if (!await reached) {
            throw _CheckFailed(
              '${target.name} not observed within ${timeout.inSeconds}s',
            );
          }
        }
        passed++;
      }
      _setTest('Round trips: $passed/$count passed.', log: true);
    } on _CheckFailed catch (e) {
      _setTest(
        'Round trips: $passed/$count passed, then ${e.message}.',
        log: true,
        error: true,
      );
    } finally {
      _roundTripsRunning = false;
      _setBusy(false);
    }
  }

  /// Plan section 3: repeated initialization and disposal must be safe.
  /// Creates and disposes controllers while the shared one keeps working.
  Future<void> runLifecycleCheck({int count = 10}) async {
    if (_busy) return;
    _setBusy(true);
    try {
      for (var i = 0; i < count; i++) {
        final controller = _createController();
        final sub = controller.capabilityChanges.listen((_) {});
        await controller.capabilities();
        unawaited(sub.cancel());
        await controller.dispose();
        await controller.dispose();
        try {
          await controller.capabilities();
          throw _CheckFailed('controller usable after dispose');
        } on StateError {
          // Expected.
        }
      }
      await xr.capabilities();
      _setTest(
        'Lifecycle: $count controllers created and disposed twice; '
        'use after dispose throws; shared controller still responds.',
        log: true,
      );
    } on _CheckFailed catch (e) {
      _setTest('Lifecycle: failed, ${e.message}.', log: true, error: true);
    } on XrException catch (e) {
      _setTest('Lifecycle: failed with $e.', log: true, error: true);
    } finally {
      _setBusy(false);
    }
  }

  // Internals

  Future<bool> _request(
    String label,
    Future<void> Function() call, {
    bool track = true,
  }) async {
    if (track) _setBusy(true);
    _lastError = null;
    try {
      await call();
      _log(XrEventKind.request, '$label requested');
      return true;
    } on XrException catch (e) {
      _fail(label, e);
      return false;
    } finally {
      if (track) _setBusy(false);
    }
  }

  void _onCaps(XrCapabilities caps, {String source = 'change'}) {
    final previous = _caps;
    if (previous != null && previous.spaceMode != caps.spaceMode) {
      _transitions++;
    }
    // The host closes the second panel outside Full Space.
    if (caps.spaceMode != XrSpaceMode.full) _panels.clear();
    _caps = caps;
    final diff = previous == null ? null : describeChanges(previous, caps);
    if (previous == null) {
      _log(XrEventKind.change, 'Initial ($source): ${summarize(caps)}');
    } else if (diff != null) {
      _log(XrEventKind.change, diff);
    }
    _waiter?.check(caps.spaceMode);
    notifyListeners();
    final enteredFull =
        previous != null &&
        previous.spaceMode != XrSpaceMode.full &&
        caps.spaceMode == XrSpaceMode.full;
    if (enteredFull && _autoOpenPanel && !_roundTripsRunning) {
      unawaited(openPanel(XrPanelRenderMode.surface));
    }
  }

  Future<bool> _waitForMode(XrSpaceMode target, Duration timeout) {
    _waiter?.cancel();
    final waiter = _ModeWaiter(target, timeout);
    _waiter = waiter;
    return waiter.future;
  }

  void _fail(String label, XrException e) {
    _lastError =
        '$label failed: ${e.code.name}'
        '${e.message == null ? '' : ' (${e.message})'}';
    _log(XrEventKind.error, _lastError!);
  }

  void _setBusy(bool value) {
    _busy = value;
    notifyListeners();
  }

  void _setTest(String status, {bool log = false, bool error = false}) {
    _testStatus = status;
    if (log) _log(error ? XrEventKind.error : XrEventKind.test, status);
    notifyListeners();
  }

  /// Adds an entry to the event log, for other parts of the example.
  void log(XrEventKind kind, String message) => _log(kind, message);

  void _log(XrEventKind kind, String message) {
    _events.add(XrEvent(DateTime.now(), kind, message));
    if (_events.length > maxEvents) _events.removeAt(0);
    notifyListeners();
  }

  static String summarize(XrCapabilities c) =>
      'mode ${c.spaceMode.name}, XR device ${c.isXrDevice}, '
      'activity ${c.activityAttached ? 'attached' : 'detached'}';

  /// Lists the fields that differ, or null when nothing changed.
  static String? describeChanges(XrCapabilities a, XrCapabilities b) {
    final parts = <String>[
      if (a.spaceMode != b.spaceMode)
        'mode ${a.spaceMode.name} → ${b.spaceMode.name}',
      if (a.activityAttached != b.activityAttached)
        'activity ${b.activityAttached ? 'attached' : 'detached'}',
      if (a.canRequestFullSpace != b.canRequestFullSpace)
        'canRequestFull ${b.canRequestFullSpace}',
      if (a.canRequestHomeSpace != b.canRequestHomeSpace)
        'canRequestHome ${b.canRequestHomeSpace}',
      if (a.sessionMessage != b.sessionMessage)
        'session ${b.sessionMessage ?? 'ok'}',
    ];
    return parts.isEmpty ? null : parts.join(', ');
  }
}

class _CheckFailed implements Exception {
  _CheckFailed(this.message);
  final String message;
}

/// Completes true when [target] is observed, false on timeout or cancel.
class _ModeWaiter {
  _ModeWaiter(this.target, Duration timeout) {
    _timer = Timer(timeout, () => _complete(false));
  }

  final XrSpaceMode target;
  final Completer<bool> _completer = Completer<bool>();
  late final Timer _timer;

  Future<bool> get future => _completer.future;

  void check(XrSpaceMode mode) {
    if (mode == target) _complete(true);
  }

  void cancel() => _complete(false);

  void _complete(bool value) {
    if (_completer.isCompleted) return;
    _timer.cancel();
    _completer.complete(value);
  }
}
