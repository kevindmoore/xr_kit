import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:camera_probe/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _back = CameraDescription(
  name: '0',
  lensDirection: CameraLensDirection.back,
  sensorOrientation: 90,
);

class _FakeBackend implements CameraBackend {
  _FakeBackend({this.cameraList = const [_back], this.error});

  final List<CameraDescription> cameraList;
  final CameraException? error;

  @override
  Future<List<CameraDescription>> cameras() async => cameraList;

  @override
  Future<Capture> capture(CameraDescription camera) async {
    if (error != null) throw error!;
    return const Capture(
      path: '/nonexistent.jpg',
      width: 1280,
      height: 720,
      elapsed: Duration(milliseconds: 300),
    );
  }
}

void main() {
  testWidgets('lists cameras and reports a capture', (tester) async {
    await tester.pumpWidget(ProbeApp(backend: _FakeBackend()));
    await tester.pumpAndSettle();
    expect(find.text('cameras: 1 [0 back 90°]'), findsOneWidget);

    await tester.tap(find.text('Capture'));
    await tester.pumpAndSettle();
    expect(
      find.text('captured 0: 1280x720, sensor 90°, 300 ms'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('captureInfo')), findsOneWidget);
  });

  testWidgets('says when no camera is visible', (tester) async {
    await tester.pumpWidget(ProbeApp(backend: _FakeBackend(cameraList: [])));
    await tester.pumpAndSettle();
    expect(find.text('No cameras are visible to this app.'), findsOneWidget);
  });

  testWidgets('explains a permission denial', (tester) async {
    await tester.pumpWidget(
      ProbeApp(
        backend: _FakeBackend(
          error: CameraException('CameraAccessDenied', 'denied'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Capture'));
    await tester.pumpAndSettle();
    expect(
      find.text('capture 0 failed: Permission denied by the user.'),
      findsOneWidget,
    );
  });

  test('maps every permission error code', () {
    expect(
      describeCameraError(
        CameraException('CameraAccessDeniedWithoutPrompt', ''),
      ),
      contains('will not ask again'),
    );
    expect(
      describeCameraError(CameraException('CameraAccessRestricted', '')),
      contains('restricted'),
    );
    expect(
      describeCameraError(CameraException('Other', 'boom')),
      'Camera error Other: boom',
    );
  });

  test('luma mean samples the visible width and skips row padding', () {
    // 16x16 image, rows padded to 24 bytes; visible pixels 100, padding 255.
    final plane = Uint8List(24 * 16);
    for (var y = 0; y < 16; y++) {
      for (var x = 0; x < 24; x++) {
        plane[y * 24 + x] = x < 16 ? 100 : 255;
      }
    }
    expect(lumaMean(plane, width: 16, height: 16, rowStride: 24), 100);
    expect(
      lumaMean(Uint8List(64), width: 8, height: 8, rowStride: 8, step: 1),
      0,
    );
  });
}
