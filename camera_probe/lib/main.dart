import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Camera probe (plan section 5, "early parallel investigation for Jarvis").
///
/// Answers one question on the XREAL Aura: can an ordinary third-party app
/// capture a still image, with the user's permission? It lists the cameras
/// the app can see, captures from one on request, and reports permission
/// errors as they arrive. Results are also printed as `PROBE` log lines.
void main() => runApp(ProbeApp(backend: PluginCameraBackend()));

/// What the probe needs from a camera stack. Swapped for a fake in tests.
abstract interface class CameraBackend {
  Future<List<CameraDescription>> cameras();

  /// Opens [camera], captures one still and closes it again.
  Future<Capture> capture(CameraDescription camera);
}

/// One captured still.
@immutable
class Capture {
  const Capture({
    required this.path,
    required this.width,
    required this.height,
    required this.elapsed,
  });

  final String path;
  final int width;
  final int height;
  final Duration elapsed;
}

/// [CameraBackend] on the official `camera` plugin (CameraX on Android).
class PluginCameraBackend implements CameraBackend {
  @override
  Future<List<CameraDescription>> cameras() => availableCameras();

  @override
  Future<Capture> capture(CameraDescription camera) async {
    final watch = Stopwatch()..start();
    final controller = CameraController(
      camera,
      ResolutionPreset.high,
      enableAudio: false,
    );
    try {
      await controller.initialize();
      final file = await controller.takePicture();
      final bytes = await File(file.path).readAsBytes();
      final image = await decodeImageFromList(bytes);
      final result = Capture(
        path: file.path,
        width: image.width,
        height: image.height,
        elapsed: watch.elapsed,
      );
      image.dispose();
      return result;
    } finally {
      await controller.dispose();
    }
  }
}

/// Mean brightness (0..255) of a luma plane, sampling every [step]th pixel
/// of every [step]th row. [rowStride] may exceed [width] (row padding).
double lumaMean(
  Uint8List plane, {
  required int width,
  required int height,
  required int rowStride,
  int step = 8,
}) {
  var sum = 0;
  var count = 0;
  for (var y = 0; y < height; y += step) {
    final row = y * rowStride;
    for (var x = 0; x < width; x += step) {
      final i = row + x;
      if (i >= plane.length) break;
      sum += plane[i];
      count++;
    }
  }
  return count == 0 ? 0 : sum / count;
}

/// Live preview of one camera, logging frame brightness about once a
/// second, then a capture after the stream has run for a while. Separates
/// "first frame was black" from "every frame is black".
class PreviewScreen extends StatefulWidget {
  const PreviewScreen({super.key, required this.camera});

  final CameraDescription camera;

  @override
  State<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends State<PreviewScreen> {
  CameraController? _controller;
  String _status = 'Opening…';
  int _frames = 0;
  final _watch = Stopwatch();
  Duration _lastLog = Duration.zero;

  @override
  void initState() {
    super.initState();
    _open();
  }

  void _report(String message) {
    debugPrint('PROBE ${widget.camera.name} $message');
    if (mounted) setState(() => _status = message);
  }

  Future<void> _open() async {
    final controller = CameraController(
      widget.camera,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );
    _controller = controller;
    try {
      await controller.initialize();
      if (!mounted) return;
      setState(() {});
      _watch.start();
      await controller.startImageStream(_onFrame);
    } on CameraException catch (e) {
      _report('preview failed: ${describeCameraError(e)}');
    }
  }

  void _onFrame(CameraImage image) {
    _frames++;
    if (_watch.elapsed - _lastLog < const Duration(seconds: 1)) return;
    _lastLog = _watch.elapsed;
    final y = image.planes.first;
    final mean = lumaMean(
      y.bytes,
      width: image.width,
      height: image.height,
      rowStride: y.bytesPerRow,
    );
    _report(
      'frame $_frames at ${_watch.elapsed.inSeconds}s: '
      '${image.width}x${image.height}, luma ${mean.toStringAsFixed(1)}',
    );
  }

  Future<void> _captureNow() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      await controller.stopImageStream();
      final file = await controller.takePicture();
      final bytes = await File(file.path).readAsBytes();
      final image = await decodeImageFromList(bytes);
      _report(
        'capture after ${_watch.elapsed.inSeconds}s: '
        '${image.width}x${image.height}, ${bytes.length} bytes',
      );
      image.dispose();
      await controller.startImageStream(_onFrame);
    } on CameraException catch (e) {
      _report('capture failed: ${describeCameraError(e)}');
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      appBar: AppBar(title: Text('Camera ${widget.camera.name} preview')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(_status, key: const Key('previewStatus')),
          ),
          if (controller != null && controller.value.isInitialized)
            Expanded(child: Center(child: CameraPreview(controller))),
          Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton(
              key: const Key('captureNow'),
              onPressed: _captureNow,
              child: const Text('Capture now'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Human-readable meaning of the `camera` plugin's permission error codes.
String describeCameraError(CameraException e) => switch (e.code) {
  'CameraAccessDenied' => 'Permission denied by the user.',
  'CameraAccessDeniedWithoutPrompt' =>
    'Permission denied earlier; Android will not ask again. '
        'Grant it in system settings.',
  'CameraAccessRestricted' => 'Camera access is restricted on this device.',
  _ => 'Camera error ${e.code}: ${e.description ?? 'no details'}',
};

class ProbeApp extends StatelessWidget {
  const ProbeApp({super.key, required this.backend});

  final CameraBackend backend;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Camera probe',
    theme: ThemeData(colorSchemeSeed: Colors.deepOrange),
    home: ProbeScreen(backend: backend),
  );
}

class ProbeScreen extends StatefulWidget {
  const ProbeScreen({super.key, required this.backend});

  final CameraBackend backend;

  @override
  State<ProbeScreen> createState() => _ProbeScreenState();
}

class _ProbeScreenState extends State<ProbeScreen> {
  List<CameraDescription>? _cameras;
  String _status = 'Listing cameras…';
  Capture? _capture;
  CameraDescription? _captured;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _list();
  }

  void _report(String message) {
    debugPrint('PROBE $message');
    if (mounted) setState(() => _status = message);
  }

  Future<void> _list() async {
    try {
      final cameras = await widget.backend.cameras();
      setState(() => _cameras = cameras);
      _report(
        'cameras: ${cameras.length} '
        '[${cameras.map(_describe).join('; ')}]',
      );
    } on CameraException catch (e) {
      _report('list failed: ${describeCameraError(e)}');
    }
  }

  Future<void> _captureFrom(CameraDescription camera) async {
    setState(() => _busy = true);
    _report('capturing from ${camera.name}…');
    try {
      final c = await widget.backend.capture(camera);
      setState(() {
        _capture = c;
        _captured = camera;
      });
      _report(
        'captured ${camera.name}: ${c.width}x${c.height}, '
        'sensor ${camera.sensorOrientation}°, '
        '${c.elapsed.inMilliseconds} ms',
      );
    } on CameraException catch (e) {
      _report('capture ${camera.name} failed: ${describeCameraError(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _describe(CameraDescription c) =>
      '${c.name} ${c.lensDirection.name} ${c.sensorOrientation}°';

  @override
  Widget build(BuildContext context) {
    final cameras = _cameras;
    final capture = _capture;
    return Scaffold(
      appBar: AppBar(title: const Text('Camera probe')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(_status, key: const Key('status')),
          const SizedBox(height: 16),
          if (cameras != null && cameras.isEmpty)
            const Text('No cameras are visible to this app.'),
          for (final camera in cameras ?? const <CameraDescription>[])
            ListTile(
              key: Key('camera-${camera.name}'),
              title: Text('Camera ${camera.name}'),
              subtitle: Text(
                '${camera.lensDirection.name}, '
                'sensor ${camera.sensorOrientation}°',
              ),
              trailing: Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => PreviewScreen(camera: camera),
                            ),
                          ),
                    child: const Text('Preview'),
                  ),
                  FilledButton(
                    onPressed: _busy ? null : () => _captureFrom(camera),
                    child: const Text('Capture'),
                  ),
                ],
              ),
            ),
          if (capture != null) ...[
            const Divider(height: 32),
            Text(
              'Camera ${_captured?.name}: ${capture.width}x${capture.height}. '
              'Check the picture is upright.',
              key: const Key('captureInfo'),
            ),
            const SizedBox(height: 8),
            if (!kIsWeb && File(capture.path).existsSync())
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: Image.file(File(capture.path), fit: BoxFit.contain),
              ),
          ],
        ],
      ),
    );
  }
}
