import 'package:material_ui/material_ui.dart';
import 'package:xr_kit/xr_kit.dart';

/// Library holding the draw-order panels' entrypoints.
const String drawOrderLibrary = 'package:xr_kit_example/draw_order.dart';

/// Entrypoint of the panel just in front of the main panel.
const String drawOrderFarEntrypoint = 'drawOrderFarMain';

/// Entrypoint of the panel well in front of both.
const String drawOrderNearEntrypoint = 'drawOrderNearMain';

@pragma('vm:entry-point')
void drawOrderFarMain() =>
    runApp(const _Slab('FAR\nmiddle: behind NEAR', Colors.yellow));

@pragma('vm:entry-point')
void drawOrderNearMain() =>
    runApp(const _Slab('NEAR\nclosest to you', Colors.cyanAccent));

/// A solid, bright panel: easy to see on the additive display, and any
/// panel drawn over it shows as a hard edge.
class _Slab extends StatelessWidget {
  const _Slab(this.label, this.color);

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: ColoredBox(
      color: color,
      child: Center(
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 64,
            fontWeight: FontWeight.w900,
            color: Colors.black,
          ),
        ),
      ),
    ),
  );
}

/// Reproduces wrong panel draw order (seen in Jarvis on the XREAL Aura):
/// two panels attached to an anchor at the main panel, in front of it and
/// overlapping it and each other. The near panel should hide the far one,
/// and both should hide the main panel.
class DrawOrderTest extends ChangeNotifier {
  DrawOrderTest(this.xr);

  final XrKit xr;

  static const String farId = 'draw_order_far';
  static const String nearId = 'draw_order_near';

  /// In the anchor's (main panel's) space: +z is towards the user.
  static const XrPose farPose = XrPose(XrVector3(0.15, 0.05, 0.25));
  static const XrPose nearPose = XrPose(XrVector3(-0.1, -0.05, 0.6));

  String? _anchorId;
  bool get isOpen => _anchorId != null;

  XrPanelRenderMode get renderMode => _renderMode;
  XrPanelRenderMode _renderMode = XrPanelRenderMode.surface;

  String get status => _status;
  String _status = 'Not open';

  bool _busy = false;
  bool get busy => _busy;

  /// Opens both panels with [mode]; closes an earlier run first.
  Future<void> open(XrPanelRenderMode mode) => _run('Open', () async {
    await _close();
    _renderMode = mode;
    // No label: a marker would turn panel depth testing off
    // (onMarkerShown), and the bug was seen with it on.
    final anchor = await xr.createAnchor(await xr.mainPanelPose());
    _anchorId = anchor.id;
    for (final (id, entry, pose) in [
      (farId, drawOrderFarEntrypoint, farPose),
      (nearId, drawOrderNearEntrypoint, nearPose),
    ]) {
      await xr.openExperimentalPanel(
        id: id,
        entrypoint: entry,
        libraryUri: drawOrderLibrary,
        renderMode: mode,
        pose: pose,
        restoreLastPose: false,
        parent: XrPanelParent.anchor,
        anchorId: anchor.id,
      );
    }
    return 'Open (${mode.name}). Step back and forth about 20 cm.';
  });

  /// Sets panel depth testing while the panels are open.
  Future<void> setDepthTest(bool enabled) => _run('Depth test', () async {
    await xr.setPanelDepthTest(enabled);
    return 'Depth test ${enabled ? 'on' : 'off'} (${_renderMode.name})';
  });

  /// Closes both panels and detaches the anchor.
  Future<void> close() => _run('Close', () async {
    await _close();
    return 'Not open';
  });

  Future<void> _close() async {
    final id = _anchorId;
    if (id == null) return;
    _anchorId = null;
    // Detaching the anchor closes the panels attached to it.
    await xr.detachAnchor(id: id);
  }

  Future<void> _run(String label, Future<String> Function() action) async {
    if (_busy) return;
    _busy = true;
    notifyListeners();
    try {
      _status = await action();
    } on XrException catch (e) {
      _status = '$label failed: ${e.code.name}: ${e.message}';
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}

/// Buttons for [DrawOrderTest], shown in Diagnostics.
class DrawOrderCard extends StatelessWidget {
  const DrawOrderCard({super.key, required this.test});

  final DrawOrderTest test;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: test,
    builder: (context, _) {
      final idle = !test.busy;
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Panel draw order (Full Space)',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Text(
              'Opens FAR and NEAR panels in front of the main panel. '
              'NEAR must hide FAR, and both must hide the main panel.',
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  key: const Key('drawOrderSurface'),
                  onPressed: idle
                      ? () => test.open(XrPanelRenderMode.surface)
                      : null,
                  child: const Text('Open (surface)'),
                ),
                FilledButton(
                  key: const Key('drawOrderTexture'),
                  onPressed: idle
                      ? () => test.open(XrPanelRenderMode.texture)
                      : null,
                  child: const Text('Open (texture)'),
                ),
                OutlinedButton(
                  key: const Key('drawOrderDepthOn'),
                  onPressed: idle && test.isOpen
                      ? () => test.setDepthTest(true)
                      : null,
                  child: const Text('Depth test on'),
                ),
                OutlinedButton(
                  key: const Key('drawOrderDepthOff'),
                  onPressed: idle && test.isOpen
                      ? () => test.setDepthTest(false)
                      : null,
                  child: const Text('Depth test off'),
                ),
                OutlinedButton(
                  key: const Key('drawOrderClose'),
                  onPressed: idle && test.isOpen ? test.close : null,
                  child: const Text('Close'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(test.status, key: const Key('drawOrderStatus')),
          ],
        ),
      );
    },
  );
}
