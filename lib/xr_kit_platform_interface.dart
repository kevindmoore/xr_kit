import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'src/hand.dart';
import 'src/model.dart';
import 'src/plane.dart';
import 'src/pose.dart';
import 'src/sound.dart';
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
    required String id,
    required String entrypoint,
    String? libraryUri,
    required XrPanelRenderMode renderMode,
    required XrPanelPlacement placement,
    required int widthPx,
    required int heightPx,
  });

  /// Experimental. See [XrKit.closeExperimentalPanel].
  Future<void> closeExperimentalPanel({String? id});

  /// See [XrKit.hasPermission].
  Future<bool> hasPermission(XrPermission permission);

  /// See [XrKit.requestPermission].
  Future<bool> requestPermission(XrPermission permission);

  /// See [XrKit.headPose].
  Future<XrTrackedPose> headPose();

  /// See [XrKit.hand].
  Future<XrHand> hand(XrHandSide side);

  /// See [XrKit.createAnchor].
  Future<XrAnchor> createAnchor(XrPose pose, {String? label});

  /// See [XrKit.anchor].
  Future<XrAnchor?> anchor(String id);

  /// See [XrKit.detachAnchor].
  Future<void> detachAnchor({String? id});

  /// See [XrKit.loadSound]. Exactly one of [asset] and [path] is set.
  Future<XrSound> loadSound({String? asset, String? path});

  /// See [XrKit.playSound].
  Future<XrSoundStream> playSound(
    XrSound sound, {
    String? anchorId,
    required double volume,
    required bool loop,
  });

  /// See [XrKit.stopSound].
  Future<void> stopSound(XrSoundStream stream);

  /// See [XrKit.unloadSound].
  Future<void> unloadSound([XrSound? sound]);

  /// See [XrKit.planes].
  Future<List<XrPlane>> planes();

  /// See [XrKit.loadModel].
  Future<XrModel> loadModel({String? asset, String? path});

  /// See [XrKit.placeModel].
  Future<XrModelInstance> placeModel(
    XrModel model,
    XrPose pose, {
    String? anchorId,
    required double scale,
  });

  /// See [XrKit.moveModel].
  Future<void> moveModel(
    XrModelInstance instance,
    XrPose pose, {
    required double scale,
  });

  /// See [XrKit.removeModel].
  Future<void> removeModel([XrModelInstance? instance]);

  /// See [XrKit.unloadModel].
  Future<void> unloadModel([XrModel? model]);

  /// See [XrKit.setEnvironment].
  Future<void> setEnvironment(XrModel? model);

  /// See [XrKit.setPassthroughOpacity].
  Future<void> setPassthroughOpacity(double? opacity);

  /// See [XrKit.passthroughOpacity].
  Future<double> passthroughOpacity();

  /// See [XrKit.setPanelDepthTest].
  Future<void> setPanelDepthTest(bool enabled);
}
