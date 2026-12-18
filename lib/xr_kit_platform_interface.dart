import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'src/types.dart';
import 'xr_kit_pigeon.dart';

/// Backend contract for xr_kit.
///
/// [PigeonXrKit] talks to the Android host. Tests use `FakeXrKitPlatform`
/// from `package:xr_kit/testing/fake_xr_kit_platform.dart`.
abstract class XrKitPlatform extends PlatformInterface {
  XrKitPlatform() : super(token: _token);

  static final Object _token = Object();

  static XrKitPlatform _instance = PigeonXrKit();

  /// The backend used by [XrKit] when none is passed. Defaults to [PigeonXrKit].
  static XrKitPlatform get instance => _instance;

  static set instance(XrKitPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  /// Current capabilities. Never throws for missing hardware; returns
  /// [XrCapabilities.unavailable] where the Android host is absent.
  Future<XrCapabilities> capabilities();

  /// Throws [XrException] when the request cannot be made.
  Future<void> requestFullSpace();

  /// Throws [XrException] when the request cannot be made.
  Future<void> requestHomeSpace();

  /// Broadcast stream of capability changes pushed by the host.
  Stream<XrCapabilities> get capabilityChanges;

  /// Experimental. See [XrKit.openExperimentalPanel].
  Future<XrExperimentalPanel> openExperimentalPanel({
    required String entrypoint,
    String? libraryUri,
    required XrPanelRenderMode renderMode,
  });

  /// Experimental. See [XrKit.closeExperimentalPanel].
  Future<void> closeExperimentalPanel();
}
