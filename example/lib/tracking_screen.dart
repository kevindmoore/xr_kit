import 'package:material_ui/material_ui.dart';
import 'package:xr_kit/xr_kit.dart';

import 'tracking_demo.dart';

/// Head pose and anchors (plan section 5). Grant the permissions, place an
/// anchor, then walk around with Follow on: the distance to the anchor
/// should change while the anchor's own position stays nearly fixed.
class TrackingScreen extends StatefulWidget {
  const TrackingScreen({super.key, required this.tracking});

  final TrackingDemo tracking;

  @override
  State<TrackingScreen> createState() => _TrackingScreenState();
}

class _TrackingScreenState extends State<TrackingScreen> {
  @override
  void initState() {
    super.initState();
    widget.tracking.refreshPermissions();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tracking;
    final text = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: t,
      builder: (context, _) {
        final head = t.head;
        return ListView(
          key: const Key('trackingList'),
          padding: const EdgeInsets.all(16),
          children: [
            Text('Permissions', style: text.titleMedium),
            for (final p in XrPermission.values)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_permissionLabel(p)),
                subtitle: Text(switch (t.permissions[p]) {
                  true => 'granted',
                  false => 'not granted',
                  null => 'checking…',
                }),
                trailing: t.permissions[p] == true
                    ? const Icon(Icons.check_circle_outline)
                    : FilledButton.tonal(
                        key: Key('allow_${p.name}'),
                        onPressed: () => t.requestPermission(p),
                        child: const Text('Allow'),
                      ),
              ),
            const Divider(height: 32),
            Text('Head pose', style: text.titleMedium),
            Text(
              'Perception space: meters, +y up, -z forward from where '
              'tracking started.',
              style: text.bodySmall,
            ),
            const SizedBox(height: 8),
            Text(
              head == null
                  ? 'Not read yet'
                  : '${head.trackingState.name}\n'
                        'position ${head.pose.position}\n'
                        'heading ${head.pose.orientation.yawDegrees.toStringAsFixed(1)}°',
              key: const Key('headStatus'),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.tonal(
                  key: const Key('readHead'),
                  onPressed: t.readHead,
                  child: const Text('Read once'),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch(
                      key: const Key('followHead'),
                      value: t.following,
                      onChanged: (v) => t.following = v,
                    ),
                    const Text('Follow (head, hands, anchors)'),
                  ],
                ),
              ],
            ),
            const Divider(height: 32),
            Text('Hands', style: text.titleMedium),
            Text(
              'Hold a hand in view with Follow on. Touch your thumb and index '
              'fingertips to pinch.',
              style: text.bodySmall,
            ),
            SwitchListTile(
              key: const Key('followHands'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Follow (head, hands, anchors)'),
              value: t.following,
              onChanged: (v) => t.following = v,
            ),
            for (final side in XrHandSide.values)
              Text(
                _handLine(side, t.hands[side]),
                key: Key('hand_${side.name}'),
              ),
            Text('Pinches: ${t.pinches}', key: const Key('pinchCount')),
            const SizedBox(height: 8),
            FilledButton.tonal(
              key: const Key('readHands'),
              onPressed: t.readHands,
              child: const Text('Read hands once'),
            ),
            const Divider(height: 32),
            Text('Anchors', style: text.titleMedium),
            Text(
              'Placed 1 m along your gaze. Drift is how far the anchor has '
              'moved since it was placed.',
              style: text.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton.tonal(
                  key: const Key('anchorAhead'),
                  onPressed: t.anchorAhead,
                  child: const Text('Anchor 1 m ahead'),
                ),
                FilledButton.tonal(
                  key: const Key('saveAnchor'),
                  onPressed: t.saveAnchorAhead,
                  child: const Text('Saved anchor ahead'),
                ),
                FilledButton.tonal(
                  key: const Key('restoreAnchors'),
                  onPressed: t.restoreSavedAnchors,
                  child: const Text('Restore saved'),
                ),
                OutlinedButton(
                  key: const Key('forgetSavedAnchors'),
                  onPressed: t.forgetSavedAnchors,
                  child: const Text('Delete saved'),
                ),
                OutlinedButton(
                  key: const Key('refreshAnchors'),
                  onPressed: t.anchors.isEmpty ? null : t.refreshAnchors,
                  child: const Text('Refresh'),
                ),
                OutlinedButton(
                  key: const Key('detachAnchors'),
                  onPressed: t.anchors.isEmpty ? null : t.detachAll,
                  child: const Text('Detach all'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (t.anchors.isEmpty)
              const Text('No anchors', key: Key('anchorStatus'))
            else
              for (final (i, a) in t.anchors.indexed)
                ListTile(
                  key: Key('anchor_$i'),
                  contentPadding: EdgeInsets.zero,
                  title: Text('Anchor ${i + 1}: ${a.trackingState.name}'),
                  subtitle: Text(
                    'position ${a.pose.position}\n'
                    'drift ${(t.drift(a) * 100).toStringAsFixed(1)} cm'
                    '${t.distanceToHead(a) == null ? '' : ', '
                              '${t.distanceToHead(a)!.toStringAsFixed(2)} m from head'}',
                  ),
                ),
            const Divider(height: 32),
            Text('QR codes', style: text.titleMedium),
            Text(
              'Hold a printed or on-screen QR code in view, then search.',
              style: text.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton.tonal(
                  key: const Key('findQrCodes'),
                  onPressed: t.findQrCodes,
                  child: const Text('Find QR codes'),
                ),
                FilledButton.tonal(
                  key: const Key('cubeOnQrCode'),
                  onPressed: t.qrCodes.isEmpty ? null : t.cubeOnQrCode,
                  child: const Text('Cube on the QR code'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              t.qrCodes.isEmpty
                  ? 'No QR codes found yet'
                  : t.qrCodes.map((c) => '"${c.data}"').join(', '),
              key: const Key('qrStatus'),
            ),
            const Divider(height: 32),
            Text('Surfaces', style: text.titleMedium),
            Text(
              'Floors, walls and tables the glasses have found. Look around '
              'the room, then search again to find more.',
              style: text.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton.tonal(
                  key: const Key('findSurfaces'),
                  onPressed: t.findSurfaces,
                  child: const Text('Find surfaces'),
                ),
                FilledButton.tonal(
                  key: const Key('cubeOnSurface'),
                  onPressed: t.standSurface == null ? null : t.cubeOnSurface,
                  child: Text(
                    t.standSurface == null
                        ? 'Cube on a surface'
                        : 'Cube on the ${t.standSurface!.label.name}',
                  ),
                ),
                FilledButton.tonal(
                  key: const Key('cubeWhereLooking'),
                  onPressed: t.cubeWhereLooking,
                  child: const Text('Cube where I look'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              [
                t.surfaces.isEmpty
                    ? 'No surfaces found yet'
                    : '${t.surfaces.length} found',
                if (t.lastHit != null)
                  'Last look hit ${t.lastHit!.distance.toStringAsFixed(2)} m away',
              ].join('. '),
              key: const Key('surfaceStatus'),
            ),
            for (final p in t.surfaces.take(6))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${p.label.name} (${p.type.name})'),
                subtitle: Text(
                  '${p.width.toStringAsFixed(2)} x '
                  '${p.depth.toStringAsFixed(2)} m, '
                  'height ${p.centerPose.position.y.toStringAsFixed(2)} m, '
                  '${p.trackingState.name}',
                ),
              ),
            const Divider(height: 32),
            Text('Sound', style: text.titleMedium),
            Text(
              'Plays a chime at the main panel or at the newest anchor. With '
              'spatial audio it stays put as you turn your head or walk.',
              style: text.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton.tonal(
                  key: const Key('chimePanel'),
                  onPressed: t.playChime,
                  child: const Text('Chime at panel'),
                ),
                FilledButton.tonal(
                  key: const Key('chimeAnchor'),
                  onPressed: t.anchors.isEmpty
                      ? null
                      : () => t.playChime(anchorId: t.anchors.last.id),
                  child: const Text('Chime at newest anchor'),
                ),
                OutlinedButton(
                  key: const Key('loopAnchor'),
                  onPressed: t.anchors.isEmpty
                      ? null
                      : () => t.playChime(
                          anchorId: t.anchors.last.id,
                          loop: true,
                        ),
                  child: const Text('Loop at newest anchor'),
                ),
                OutlinedButton(
                  key: const Key('stopSounds'),
                  onPressed: t.loops.isEmpty ? null : t.stopSounds,
                  child: const Text('Stop loops'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              t.lastSound == null
                  ? 'No sound played yet'
                  : 'Last: ${t.lastSound!.spatial ? 'spatial' : 'stereo (no spatial audio)'}'
                        ' at ${t.anchorName(t.lastSound!.anchorId)}'
                        '${t.loops.isEmpty ? '' : ', ${t.loops.length} looping'}',
              key: const Key('soundStatus'),
            ),
            const Divider(height: 32),
            Text('3D models', style: text.titleMedium),
            Text(
              'Places a 20 cm cube (red +x, green +y, blue +z) 1 m along '
              'your gaze, or above the newest anchor so it follows it. Needs '
              'Full Space. Grab a cube to move it; tap it to turn it.',
              style: text.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton.tonal(
                  key: const Key('cubeAhead'),
                  onPressed: t.placeCube,
                  child: const Text('Cube 1 m ahead'),
                ),
                FilledButton.tonal(
                  key: const Key('cubeAnchor'),
                  onPressed: t.anchors.isEmpty
                      ? null
                      : () => t.placeCube(atAnchor: true),
                  child: const Text('Cube above newest anchor'),
                ),
                OutlinedButton(
                  key: const Key('turnModels'),
                  onPressed: t.models.isEmpty ? null : t.turnModels,
                  child: const Text('Turn 45°'),
                ),
                OutlinedButton(
                  key: const Key('removeModels'),
                  onPressed: t.models.isEmpty ? null : t.removeModels,
                  child: const Text('Remove cubes'),
                ),
              ],
            ),
            SwitchListTile(
              key: const Key('panelDepthTest'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Panel depth testing'),
              subtitle: Text(
                t.panelDepthTest == null
                    ? 'xr_kit default: off once an anchor marker shows'
                    : 'Set by the app. On lets cubes hide behind panels, '
                          'but markers may flicker.',
              ),
              value: t.panelDepthTest ?? false,
              onChanged: t.setPanelDepthTest,
            ),
            const Divider(height: 32),
            Text('Environment', style: text.titleMedium),
            Text(
              'Surrounds you with a coloured 5 m room, and asks for less or '
              'more passthrough. Needs Full Space. On see-through glasses '
              'the real room stays visible.',
              style: text.bodySmall,
            ),
            SwitchListTile(
              key: const Key('roomEnvironment'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Room environment'),
              value: t.roomShown,
              onChanged: t.showRoom,
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, value) in const [
                  ('Default', null),
                  ('0%', 0.0),
                  ('50%', 0.5),
                  ('100%', 1.0),
                ])
                  ChoiceChip(
                    key: Key('passthrough-$label'),
                    label: Text(label),
                    selected: t.passthroughRequest == value,
                    onSelected: (_) => t.setPassthrough(value),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              t.passthrough == null
                  ? 'Passthrough not read yet'
                  : 'Passthrough now ${(t.passthrough! * 100).round()}%',
              key: const Key('passthroughStatus'),
            ),
            const SizedBox(height: 8),
            Text(
              t.models.isEmpty
                  ? 'No cubes placed'
                  : '${t.models.length} placed: '
                        '${t.models.map((m) => m.anchorId == null ? 'world' : t.anchorName(m.anchorId)).join(', ')}',
              key: const Key('modelStatus'),
            ),
            if (t.cubeTaps > 0)
              Text('Cube taps: ${t.cubeTaps}', key: const Key('cubeTaps')),
            if (t.error != null) ...[
              const SizedBox(height: 8),
              Text(
                t.error!,
                key: const Key('trackingError'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        );
      },
    );
  }

  static String _permissionLabel(XrPermission p) => switch (p) {
    XrPermission.headTracking => 'Head tracking',
    XrPermission.sceneUnderstanding => 'Scene understanding (anchors)',
    XrPermission.handTracking => 'Hand tracking',
  };

  static String _handLine(XrHandSide side, XrHand? hand) {
    final name = side == XrHandSide.left ? 'Left' : 'Right';
    if (hand == null) return '$name: not read yet';
    if (!hand.isTracked) return '$name: ${hand.trackingState.name}';
    final cm = (hand.pinchDistance! * 100).toStringAsFixed(1);
    final palm = hand.joints[XrHandJoint.palm]!.position;
    return '$name: tracking, palm $palm, pinch $cm cm'
        '${hand.isPinching() ? ' (pinching)' : ''}';
  }
}
