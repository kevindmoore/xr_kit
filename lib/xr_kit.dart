/// Android XR spatial UI for Flutter apps.
library;

import 'dart:async';

import 'src/types.dart';
import 'xr_kit_platform_interface.dart';

export 'src/types.dart'
    show
        XrCapabilities,
        XrErrorCode,
        XrException,
        XrExperimentalPanel,
        XrPanelRenderMode,
        XrSpaceMode;

/// Entry point for xr_kit.
///
/// Create one per screen or app, and call [dispose] when done. Creating and
/// disposing several controllers is safe; they share one native host.
///
/// ```dart
/// final xr = XrKit();
/// final caps = await xr.capabilities();
/// if (caps.canRequestFullSpace) await xr.requestFullSpace();
/// ```
class XrKit {
  XrKit({XrKitPlatform? platform})
    : _platform = platform ?? XrKitPlatform.instance;

  final XrKitPlatform _platform;
  final StreamController<XrCapabilities> _changes =
      StreamController<XrCapabilities>.broadcast();
  StreamSubscription<XrCapabilities>? _subscription;
  bool _disposed = false;

  bool get isDisposed => _disposed;

  /// Current capabilities. Off Android this returns [XrCapabilities.unavailable].
  Future<XrCapabilities> capabilities() {
    _checkNotDisposed();
    return _platform.capabilities();
  }

  /// Asks the system for Full Space. Check [XrCapabilities.canRequestFullSpace]
  /// first, and observe [capabilityChanges] for the actual result.
  ///
  /// Throws [XrException] when the request cannot be made.
  Future<void> requestFullSpace() {
    _checkNotDisposed();
    return _platform.requestFullSpace();
  }

  /// Asks the system for Home Space. Throws [XrException] on failure.
  Future<void> requestHomeSpace() {
    _checkNotDisposed();
    return _platform.requestHomeSpace();
  }

  /// **Experimental.** Shows a second, independent Flutter UI in its own
  /// spatial panel beside the main one. Full Space only; switching to Home
  /// Space closes it.
  ///
  /// [entrypoint] names a top-level function marked
  /// `@pragma('vm:entry-point')` that calls `runApp`. It is looked up in
  /// your `main.dart` unless [libraryUri] names another library, such as
  /// `package:my_app/second_panel.dart` (needed in integration tests, where
  /// `main.dart` is not the root library). It runs in a second
  /// Flutter engine, so it has its own state and cannot share objects with
  /// the main UI. Only one experimental panel can be open; opening another
  /// replaces it.
  ///
  /// Throws [XrException] with [XrErrorCode.unsupported] outside Full Space
  /// or when the panel can't be created.
  Future<XrExperimentalPanel> openExperimentalPanel({
    required String entrypoint,
    String? libraryUri,
    XrPanelRenderMode renderMode = XrPanelRenderMode.surface,
  }) {
    _checkNotDisposed();
    return _platform.openExperimentalPanel(
      entrypoint: entrypoint,
      libraryUri: libraryUri,
      renderMode: renderMode,
    );
  }

  /// **Experimental.** Closes the panel from [openExperimentalPanel] and
  /// stops its engine. Does nothing when no panel is open.
  Future<void> closeExperimentalPanel() {
    _checkNotDisposed();
    return _platform.closeExperimentalPanel();
  }

  /// Capability changes pushed by the host (Activity attach/detach, mode
  /// changes). Closes when this controller is disposed.
  Stream<XrCapabilities> get capabilityChanges {
    _checkNotDisposed();
    _subscription ??= _platform.capabilityChanges.listen(
      _changes.add,
      onError: _changes.addError,
    );
    return _changes.stream;
  }

  /// Releases this controller's listeners. Safe to call more than once.
  ///
  /// Completes without waiting for listeners or the upstream cancel. Awaiting
  /// those would block a paused listener, and under Flutter 3.50's
  /// `testWidgets` an awaited `StreamSubscription.cancel()` hangs teardown.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final subscription = _subscription;
    _subscription = null;
    unawaited(subscription?.cancel());
    unawaited(_changes.close());
  }

  void _checkNotDisposed() {
    if (_disposed) throw StateError('XrKit used after dispose().');
  }
}
