/// Fake xr_kit backend for tests. Not for production code.
///
/// Import with `package:xr_kit/testing/fake_xr_kit_platform.dart`.
library;

import 'dart:async';

import '../src/types.dart';
import '../xr_kit_platform_interface.dart';

/// In-memory [XrKitPlatform] for widget and unit tests.
///
/// ```dart
/// final fake = FakeXrKitPlatform.headset();
/// final xr = XrKit(platform: fake);
/// await xr.requestFullSpace();
/// expect(fake.current.spaceMode, XrSpaceMode.full);
/// ```
class FakeXrKitPlatform extends XrKitPlatform {
  FakeXrKitPlatform({XrCapabilities? initial})
    : current = initial ?? phoneCapabilities;

  /// A device in Home Space that can switch spaces.
  FakeXrKitPlatform.headset() : current = headsetCapabilities;

  static const XrCapabilities phoneCapabilities = XrCapabilities(
    spatialApiSupported: false,
    spatialApiVersion: 0,
    openXrSupported: false,
    openXrVersion: 0,
    activityAttached: true,
    spaceMode: XrSpaceMode.unavailable,
    canRequestFullSpace: false,
    canRequestHomeSpace: false,
    sdkInt: 34,
    deviceModel: 'Fake phone',
  );

  static const XrCapabilities headsetCapabilities = XrCapabilities(
    spatialApiSupported: true,
    spatialApiVersion: 1,
    openXrSupported: true,
    openXrVersion: 1,
    activityAttached: true,
    spaceMode: XrSpaceMode.home,
    canRequestFullSpace: true,
    canRequestHomeSpace: false,
    sdkInt: 34,
    deviceModel: 'Fake headset',
  );

  XrCapabilities current;

  /// When set, the next request throws this instead of changing mode.
  XrException? nextError;

  /// Requests received, in order: 'full' or 'home'.
  final List<String> requests = <String>[];

  final StreamController<XrCapabilities> _changes =
      StreamController<XrCapabilities>.broadcast();

  @override
  Future<XrCapabilities> capabilities() async => current;

  @override
  Stream<XrCapabilities> get capabilityChanges => _changes.stream;

  @override
  Future<void> requestFullSpace() async {
    requests.add('full');
    _throwPending();
    _require(current.canRequestFullSpace);
    emit(
      current.copyWith(
        spaceMode: XrSpaceMode.full,
        canRequestFullSpace: false,
        canRequestHomeSpace: true,
      ),
    );
  }

  /// The open experimental panel, or null.
  XrExperimentalPanel? experimentalPanel;

  /// Entrypoint passed to the last [openExperimentalPanel] call.
  String? experimentalEntrypoint;

  /// Library URI passed to the last [openExperimentalPanel] call.
  String? experimentalLibraryUri;

  @override
  Future<XrExperimentalPanel> openExperimentalPanel({
    required String entrypoint,
    String? libraryUri,
    required XrPanelRenderMode renderMode,
  }) async {
    requests.add('openPanel');
    _throwPending();
    _require(current.spaceMode == XrSpaceMode.full);
    experimentalEntrypoint = entrypoint;
    experimentalLibraryUri = libraryUri;
    return experimentalPanel = XrExperimentalPanel(
      startup: const Duration(milliseconds: 1),
      widthPx: 720,
      heightPx: 900,
      renderMode: renderMode,
    );
  }

  @override
  Future<void> closeExperimentalPanel() async {
    requests.add('closePanel');
    experimentalPanel = null;
  }

  @override
  Future<void> requestHomeSpace() async {
    requests.add('home');
    _throwPending();
    _require(current.canRequestHomeSpace);
    experimentalPanel = null;
    emit(
      current.copyWith(
        spaceMode: XrSpaceMode.home,
        canRequestFullSpace: true,
        canRequestHomeSpace: false,
      ),
    );
  }

  /// Simulates a host-side change, such as the Activity detaching.
  void emit(XrCapabilities caps) {
    current = caps;
    _changes.add(caps);
  }

  void _throwPending() {
    final error = nextError;
    if (error == null) return;
    nextError = null;
    throw error;
  }

  void _require(bool allowed) {
    if (!current.spatialApiSupported) {
      throw const XrException(XrErrorCode.unsupported, 'Not an XR device.');
    }
    if (!current.activityAttached) {
      throw const XrException(XrErrorCode.activityDetached);
    }
    if (!allowed) {
      throw const XrException(
        XrErrorCode.unsupported,
        'Request not available in the current state.',
      );
    }
  }
}
