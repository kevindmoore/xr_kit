import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xr_kit/src/messages.g.dart';
import 'package:xr_kit/src/types.dart' show kXrKitSchemaVersion;
import 'package:xr_kit/xr_kit.dart';
import 'package:xr_kit/xr_kit_pigeon.dart';

CapabilitiesMessage _message({
  int schemaVersion = kXrKitSchemaVersion,
  bool spatial = false,
  SpaceModeMessage? mode,
  String? sessionMessage,
}) => CapabilitiesMessage(
  schemaVersion: schemaVersion,
  spatialApiSupported: spatial,
  spatialApiVersion: spatial ? 1 : 0,
  openXrSupported: false,
  openXrVersion: 0,
  activityAttached: true,
  spaceMode:
      mode ??
      (spatial ? SpaceModeMessage.unknown : SpaceModeMessage.unavailable),
  canRequestFullSpace: mode == SpaceModeMessage.home,
  canRequestHomeSpace: mode == SpaceModeMessage.full,
  sdkInt: 34,
  deviceModel: 'Pixel 5',
  sessionMessage: sessionMessage,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('converts a phone snapshot', () async {
    final plugin = PigeonXrKit(api: _FakeHostApi(capabilities: _message()));
    final caps = await plugin.capabilities();

    expect(caps.isXrDevice, isFalse);
    expect(caps.spaceMode, XrSpaceMode.unavailable);
    expect(caps.deviceModel, 'Pixel 5');
    expect(caps.sdkInt, 34);
  });

  test('converts a spatial snapshot', () async {
    final plugin = PigeonXrKit(
      api: _FakeHostApi(capabilities: _message(spatial: true)),
    );
    final caps = await plugin.capabilities();

    expect(caps.isXrDevice, isTrue);
    expect(caps.spaceMode, XrSpaceMode.unknown);
  });

  test('converts Home and Full Space with request flags', () {
    final home = PigeonXrKit.fromMessage(
      _message(spatial: true, mode: SpaceModeMessage.home),
    );
    expect(home.spaceMode, XrSpaceMode.home);
    expect(home.canRequestFullSpace, isTrue);
    expect(home.canRequestHomeSpace, isFalse);

    final full = PigeonXrKit.fromMessage(
      _message(spatial: true, mode: SpaceModeMessage.full),
    );
    expect(full.spaceMode, XrSpaceMode.full);
    expect(full.canRequestHomeSpace, isTrue);
  });

  test('carries the session failure reason', () {
    final caps = PigeonXrKit.fromMessage(
      _message(spatial: true, sessionMessage: 'apk missing'),
    );
    expect(caps.sessionMessage, 'apk missing');
  });

  test('rejects a mismatched schema', () {
    expect(
      () => PigeonXrKit.fromMessage(_message(schemaVersion: 99)),
      throwsA(
        isA<XrException>().having(
          (e) => e.code,
          'code',
          XrErrorCode.schemaMismatch,
        ),
      ),
    );
  });

  test('missing host returns the unavailable fallback', () async {
    final plugin = PigeonXrKit(
      api: _FakeHostApi(error: PlatformException(code: 'channel-error')),
    );
    expect(await plugin.capabilities(), XrCapabilities.unavailable);
  });

  test('host error codes map to typed exceptions', () async {
    for (final code in [
      'unsupported',
      'permissionDenied',
      'activityDetached',
      'sessionLost',
    ]) {
      final plugin = PigeonXrKit(
        api: _FakeHostApi(
          error: PlatformException(code: code, message: 'm'),
        ),
      );
      await expectLater(
        plugin.requestFullSpace(),
        throwsA(isA<XrException>().having((e) => e.code.name, 'code', code)),
      );
    }
  });

  test(
    'experimental panel passes entrypoint and mode, converts result',
    () async {
      final api = _FakeHostApi();
      final plugin = PigeonXrKit(api: api);
      final panel = await plugin.openExperimentalPanel(
        entrypoint: 'secondPanel',
        libraryUri: 'package:app/panel.dart',
        renderMode: XrPanelRenderMode.texture,
      );
      expect(api.openedEntrypoint, 'secondPanel');
      expect(api.openedLibrary, 'package:app/panel.dart');
      expect(api.openedMode, PanelRenderModeMessage.texture);
      expect(panel.startup, const Duration(milliseconds: 420));
      expect(panel.renderMode, XrPanelRenderMode.texture);
      expect(panel.widthPx, 720);

      await plugin.closeExperimentalPanel();
      expect(api.closed, isTrue);
    },
  );

  test('experimental panel errors are typed', () async {
    final plugin = PigeonXrKit(
      api: _FakeHostApi(
        error: PlatformException(code: 'unsupported', message: 'Full Space'),
      ),
    );
    await expectLater(
      plugin.openExperimentalPanel(
        entrypoint: 'x',
        renderMode: XrPanelRenderMode.surface,
      ),
      throwsA(
        isA<XrException>().having(
          (e) => e.code,
          'code',
          XrErrorCode.unsupported,
        ),
      ),
    );
  });

  test('unrecognised host codes map to unknown', () {
    final e = PigeonXrKit.toXrException(PlatformException(code: 'weird'));
    expect(e.code, XrErrorCode.unknown);
  });
}

class _FakeHostApi implements XrKitHostApi {
  _FakeHostApi({this.capabilities, this.error});

  final CapabilitiesMessage? capabilities;
  final PlatformException? error;

  @override
  Future<CapabilitiesMessage> getCapabilities() async {
    if (error != null) throw error!;
    return capabilities!;
  }

  @override
  Future<void> requestFullSpace() async {
    if (error != null) throw error!;
  }

  @override
  Future<void> requestHomeSpace() async {
    if (error != null) throw error!;
  }

  String? openedEntrypoint;
  String? openedLibrary;
  PanelRenderModeMessage? openedMode;
  bool closed = false;

  @override
  Future<SecondaryPanelMessage> openSecondaryPanel(
    String entrypoint,
    String? libraryUri,
    PanelRenderModeMessage renderMode,
  ) async {
    if (error != null) throw error!;
    openedEntrypoint = entrypoint;
    openedLibrary = libraryUri;
    openedMode = renderMode;
    return SecondaryPanelMessage(
      startupMs: 420,
      widthPx: 720,
      heightPx: 900,
      renderMode: renderMode,
    );
  }

  @override
  Future<void> closeSecondaryPanel() async {
    if (error != null) throw error!;
    closed = true;
  }

  @override
  // ignore: non_constant_identifier_names
  BinaryMessenger? get pigeonVar_binaryMessenger => null;

  @override
  // ignore: non_constant_identifier_names
  String get pigeonVar_messageChannelSuffix => '';
}
