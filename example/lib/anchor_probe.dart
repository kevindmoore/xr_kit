// On-device check that a persisted anchor survives an app restart. Built
// as its own APK by tool/aura_anchor_persistence.sh; not part of the demo.
//
// Each launch: with nothing saved, it saves an anchor 1 m ahead; with a
// saved anchor, it restores it and deletes it. Results go to logcat as
// "XRKIT persist ..." lines and on screen.

import 'package:material_ui/material_ui.dart';
import 'package:xr_kit/xr_kit.dart';

void main() => runApp(const MaterialApp(home: _Probe()));

class _Probe extends StatefulWidget {
  const _Probe();

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  final XrKit _xr = XrKit();
  String _status = 'Starting';

  void _say(String s) {
    debugPrint('XRKIT persist $s');
    if (mounted) setState(() => _status = s);
  }

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    try {
      await _xr.requestPermission(XrPermission.sceneUnderstanding);
      await _xr.requestPermission(XrPermission.headTracking);
      final ids = await _xr.persistedAnchorIds();
      _say('saved ids at launch: $ids');
      if (ids.isEmpty) {
        final head = await _xr.headPose();
        final started = DateTime.now();
        final a = await _xr.createAnchor(
          XrPose(head.pose.transformPoint(const XrVector3(0, 0, -1))),
          persist: true,
        );
        _say(
          'SAVED ${a.persistentId} in '
          '${DateTime.now().difference(started).inMilliseconds} ms, '
          '${a.trackingState.name} at ${a.pose.position}',
        );
        final now = await _xr.persistedAnchorIds();
        _say('saved ids after save: $now');
      } else {
        final started = DateTime.now();
        final back = await _xr.restoreAnchor(
          ids.first,
          timeout: const Duration(seconds: 15),
        );
        final ms = DateTime.now().difference(started).inMilliseconds;
        final head = await _xr.headPose();
        _say(
          back == null
              ? 'RESTORE FAILED ${ids.first}: not recognised after $ms ms'
              : 'RESTORED ${back.persistentId} after $ms ms, '
                    '${back.trackingState.name} at ${back.pose.position}, '
                    '${back.pose.position.distanceTo(head.pose.position).toStringAsFixed(2)} m from head',
        );
        for (final id in ids) {
          await _xr.unpersistAnchor(id);
        }
        _say('cleaned up');
      }
    } on XrException catch (e) {
      _say('ERROR ${e.code.name}: ${e.message}');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(child: Text(_status, textAlign: TextAlign.center)),
  );
}
