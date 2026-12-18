import 'package:pigeon/pigeon.dart';

// Internal bridge between the Dart API and the Kotlin host. Generated
// bindings are private to the package; consumers use lib/xr_kit.dart.
//
// After editing this file, regenerate Dart and Kotlin together:
//   dart run pigeon --input pigeons/messages.dart
//
// Schema version: bump [kXrKitSchemaVersion] in lib/src/xr_kit.dart and
// XrKitPlugin.SCHEMA_VERSION together whenever a message changes shape.

@ConfigurePigeon(
  PigeonOptions(
    dartPackageName: 'xr_kit',
    dartOut: 'lib/src/messages.g.dart',
    kotlinOut:
        'android/src/main/kotlin/com/mastertechsoftware/xr_kit/Messages.g.kt',
    kotlinOptions: KotlinOptions(package: 'com.mastertechsoftware.xr_kit'),
  ),
)
/// Space mode as reported by the host.
enum SpaceModeMessage {
  /// Device has no Android XR spatial support.
  unavailable,

  /// Device supports spatial UI but no XR session is active (Activity
  /// detached, or session creation failed).
  unknown,
  home,
  full,
}

/// Immutable snapshot of what the device and current Activity can do.
class CapabilitiesMessage {
  CapabilitiesMessage({
    required this.schemaVersion,
    required this.spatialApiSupported,
    required this.spatialApiVersion,
    required this.openXrSupported,
    required this.openXrVersion,
    required this.activityAttached,
    required this.spaceMode,
    required this.canRequestFullSpace,
    required this.canRequestHomeSpace,
    required this.sdkInt,
    required this.deviceModel,
    this.sessionMessage,
  });

  int schemaVersion;

  /// `android.software.xr.api.spatial` is present.
  bool spatialApiSupported;

  /// Feature version for the spatial API, or 0 when absent.
  int spatialApiVersion;

  /// `android.software.xr.api.openxr` is present.
  bool openXrSupported;

  /// Feature version for OpenXR, or 0 when absent.
  int openXrVersion;

  bool activityAttached;
  SpaceModeMessage spaceMode;
  bool canRequestFullSpace;
  bool canRequestHomeSpace;
  int sdkInt;
  String deviceModel;

  /// Why the XR session is unavailable on a spatial device, for diagnostics.
  String? sessionMessage;
}

/// How the secondary panel's FlutterView renders.
enum PanelRenderModeMessage { surface, texture }

/// Result of opening the experimental secondary panel.
class SecondaryPanelMessage {
  SecondaryPanelMessage({
    required this.startupMs,
    required this.widthPx,
    required this.heightPx,
    required this.renderMode,
  });

  /// From the request until the panel's first Flutter frame.
  int startupMs;
  int widthPx;
  int heightPx;
  PanelRenderModeMessage renderMode;
}

@HostApi()
abstract class XrKitHostApi {
  CapabilitiesMessage getCapabilities();

  /// Fails with a typed error code when the request cannot be made.
  @async
  void requestFullSpace();

  @async
  void requestHomeSpace();

  /// Experimental (plan row 06): runs [entrypoint] in a second Flutter
  /// engine and shows it in its own panel beside the main panel. Full Space
  /// only. Completes after the panel's first frame.
  @async
  SecondaryPanelMessage openSecondaryPanel(
    String entrypoint,
    String? libraryUri,
    PanelRenderModeMessage renderMode,
  );

  /// Closes the secondary panel and destroys its engine. No-op when closed.
  void closeSecondaryPanel();
}

@FlutterApi()
abstract class XrKitFlutterApi {
  /// Sent when the Activity attaches/detaches or the space mode changes.
  void onCapabilitiesChanged(CapabilitiesMessage capabilities);
}
