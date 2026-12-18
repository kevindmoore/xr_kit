import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'src/messages.g.dart';
import 'src/types.dart';
import 'xr_kit_platform_interface.dart';

/// [XrKitPlatform] backed by the Android host through Pigeon.
///
/// The host pushes changes through a single global channel, so this class
/// registers one handler for the lifetime of the process and fans changes
/// out through a broadcast stream.
class PigeonXrKit extends XrKitPlatform {
  PigeonXrKit({@visibleForTesting XrKitHostApi? api})
    : _hostApi = api ?? XrKitHostApi();

  final XrKitHostApi _hostApi;
  final StreamController<XrCapabilities> _changes =
      StreamController<XrCapabilities>.broadcast();
  bool _listening = false;

  @override
  Future<XrCapabilities> capabilities() async {
    _ensureListening();
    try {
      return fromMessage(await _hostApi.getCapabilities());
    } on PlatformException catch (e) {
      // No Android host (non-Android platform or plugin not registered).
      if (e.code == 'channel-error') return XrCapabilities.unavailable;
      throw toXrException(e);
    }
  }

  @override
  Future<void> requestFullSpace() => _guard(_hostApi.requestFullSpace);

  @override
  Future<void> requestHomeSpace() => _guard(_hostApi.requestHomeSpace);

  @override
  Stream<XrCapabilities> get capabilityChanges {
    _ensureListening();
    return _changes.stream;
  }

  @override
  Future<XrExperimentalPanel> openExperimentalPanel({
    required String entrypoint,
    String? libraryUri,
    required XrPanelRenderMode renderMode,
  }) => _guard(() async {
    final m = await _hostApi.openSecondaryPanel(
      entrypoint,
      libraryUri,
      switch (renderMode) {
        XrPanelRenderMode.surface => PanelRenderModeMessage.surface,
        XrPanelRenderMode.texture => PanelRenderModeMessage.texture,
      },
    );
    return XrExperimentalPanel(
      startup: Duration(milliseconds: m.startupMs),
      widthPx: m.widthPx,
      heightPx: m.heightPx,
      renderMode: switch (m.renderMode) {
        PanelRenderModeMessage.surface => XrPanelRenderMode.surface,
        PanelRenderModeMessage.texture => XrPanelRenderMode.texture,
      },
    );
  });

  @override
  Future<void> closeExperimentalPanel() => _guard(_hostApi.closeSecondaryPanel);

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on PlatformException catch (e) {
      throw toXrException(e);
    }
  }

  void _ensureListening() {
    if (_listening) return;
    _listening = true;
    XrKitFlutterApi.setUp(_FlutterApiHandler(this));
  }

  void _onCapabilitiesChanged(CapabilitiesMessage message) {
    final XrCapabilities caps;
    try {
      caps = fromMessage(message);
    } on XrException catch (e) {
      _changes.addError(e);
      return;
    }
    _changes.add(caps);
  }

  /// Converts a host message, checking the bridge schema version.
  @visibleForTesting
  static XrCapabilities fromMessage(CapabilitiesMessage m) {
    if (m.schemaVersion != kXrKitSchemaVersion) {
      throw XrException(
        XrErrorCode.schemaMismatch,
        'Host schema ${m.schemaVersion}, Dart schema $kXrKitSchemaVersion. '
        'Rebuild the app after updating xr_kit.',
      );
    }
    return XrCapabilities(
      spatialApiSupported: m.spatialApiSupported,
      spatialApiVersion: m.spatialApiVersion,
      openXrSupported: m.openXrSupported,
      openXrVersion: m.openXrVersion,
      activityAttached: m.activityAttached,
      spaceMode: switch (m.spaceMode) {
        SpaceModeMessage.unavailable => XrSpaceMode.unavailable,
        SpaceModeMessage.unknown => XrSpaceMode.unknown,
        SpaceModeMessage.home => XrSpaceMode.home,
        SpaceModeMessage.full => XrSpaceMode.full,
      },
      canRequestFullSpace: m.canRequestFullSpace,
      canRequestHomeSpace: m.canRequestHomeSpace,
      sdkInt: m.sdkInt,
      deviceModel: m.deviceModel,
      sessionMessage: m.sessionMessage,
    );
  }

  /// Maps a host error code to a typed [XrException].
  @visibleForTesting
  static XrException toXrException(PlatformException e) {
    if (e.code == 'channel-error') {
      return XrException(
        XrErrorCode.unsupported,
        'xr_kit host is not available on this platform.',
      );
    }
    final code = XrErrorCode.values.firstWhere(
      (c) => c.name == e.code,
      orElse: () => XrErrorCode.unknown,
    );
    return XrException(code, e.message ?? e.code);
  }
}

class _FlutterApiHandler implements XrKitFlutterApi {
  _FlutterApiHandler(this._owner);

  final PigeonXrKit _owner;

  @override
  void onCapabilitiesChanged(CapabilitiesMessage capabilities) =>
      _owner._onCapabilitiesChanged(capabilities);
}
