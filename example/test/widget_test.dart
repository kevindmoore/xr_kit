import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xr_kit/testing/fake_xr_kit_platform.dart';
import 'package:xr_kit/xr_kit.dart';
import 'package:xr_kit_example/main.dart';
import 'package:xr_kit_example/second_panel.dart';

Future<void> _openTab(WidgetTester tester, String label) async {
  if (label == 'Tracking') {
    // The Tracking list is long and lazily built, so rows far from the
    // scroll position don't exist. A tall window builds all of it, so tests
    // don't break each time a section is added.
    tester.view.physicalSize = const Size(1000, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
  }
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
  );
  await tester.pumpAndSettle();
}

/// Scrolls the lazily built list [listKey] until [targetKey] is on screen.
Future<void> _scrollTo(
  WidgetTester tester,
  String listKey,
  String targetKey, {
  bool up = false,
}) async {
  await tester.scrollUntilVisible(
    find.byKey(Key(targetKey)),
    up ? -150 : 150,
    scrollable: find
        .descendant(
          of: find.byKey(Key(listKey)),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('phone: Panel Lab works and switching is disabled', (
    tester,
  ) async {
    await tester.pumpWidget(XrKitExampleApp(platform: FakeXrKitPlatform()));
    await tester.pumpAndSettle();

    expect(find.text('Not an XR device'), findsOneWidget);
    expect(find.text('Space switching unavailable'), findsOneWidget);
    final toggle = tester.widget<FilledButton>(
      find.byKey(const Key('toggleSpace')),
    );
    expect(toggle.onPressed, isNull);

    await tester.tap(find.byKey(const Key('increment')));
    await tester.pump();
    expect(find.text('Count: 1'), findsOneWidget);
  });

  testWidgets('headset: state, text and scroll survive a space round trip', (
    tester,
  ) async {
    final fake = FakeXrKitPlatform.headset();
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    expect(find.text('Home Space'), findsOneWidget);

    // The plan's checklist: enter "Aura", increment to 7, scroll halfway.
    await tester.enterText(find.byKey(const Key('field')), 'Aura');
    await tester.pump();
    expect(find.text('Focus: text field'), findsOneWidget);
    for (var i = 0; i < 7; i++) {
      await tester.tap(find.byKey(const Key('increment')));
    }
    await tester.drag(find.byKey(const Key('list')), const Offset(0, -1500));
    await tester.pumpAndSettle();
    final scrollable = tester.state<ScrollableState>(
      find.descendant(
        of: find.byKey(const Key('list')),
        matching: find.byType(Scrollable),
      ),
    );
    final offset = scrollable.position.pixels;
    expect(offset, greaterThan(0));

    await tester.tap(find.text('Enter Full Space'));
    await tester.pumpAndSettle();
    expect(find.text('Full Space'), findsOneWidget);

    await tester.tap(find.text('Return to Home Space'));
    await tester.pumpAndSettle();
    expect(find.text('Home Space'), findsOneWidget);
    expect(find.text('Transitions: 2'), findsOneWidget);

    expect(find.text('Count: 7'), findsOneWidget);
    expect(find.text('Aura'), findsOneWidget);
    expect(scrollable.position.pixels, offset);
    // Entering Full Space auto-opens the second panel (on by default).
    expect(fake.requests, ['full', 'openPanel', 'home']);
  });

  testWidgets('Panel Lab state survives switching tabs', (tester) async {
    await tester.pumpWidget(
      XrKitExampleApp(platform: FakeXrKitPlatform.headset()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('increment')));
    await _openTab(tester, 'Events');
    await _openTab(tester, 'Panel Lab');
    expect(find.text('Count: 1'), findsOneWidget);
  });

  testWidgets('host error is shown in Panel Lab and logged', (tester) async {
    final fake = FakeXrKitPlatform.headset()
      ..nextError = const XrException(XrErrorCode.sessionLost, 'gone');
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Enter Full Space'));
    await tester.pumpAndSettle();
    expect(find.textContaining('sessionLost'), findsOneWidget);
    expect(find.text('Home Space'), findsOneWidget);

    await _openTab(tester, 'Events');
    expect(
      find.textContaining('Full Space failed: sessionLost'),
      findsOneWidget,
    );
  });

  testWidgets('diagnostics shows every capability field', (tester) async {
    await tester.pumpWidget(
      XrKitExampleApp(platform: FakeXrKitPlatform.headset()),
    );
    await tester.pumpAndSettle();
    await _openTab(tester, 'Diagnostics');

    for (final label in [
      'Model',
      'Android SDK',
      'XR device (isXrDevice)',
      'Spatial API',
      'OpenXR',
      'Display',
      'Activity attached',
      'Space mode',
      'XR session',
      'Can request Full Space',
      'Can request Home Space',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Android XR device'), findsOneWidget);
    expect(
      find.text('see-through (additive: dark is transparent)'),
      findsOneWidget,
    );
  });

  testWidgets('diagnostics shows the typed error for a disallowed request', (
    tester,
  ) async {
    await tester.pumpWidget(XrKitExampleApp(platform: FakeXrKitPlatform()));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Diagnostics');

    await _scrollTo(tester, 'diagnosticsList', 'requestHome');
    await tester.tap(find.byKey(const Key('requestHome')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Home Space failed: unsupported'), findsWidgets);
  });

  testWidgets('second panel opens in Full Space and closes', (tester) async {
    final fake = FakeXrKitPlatform.headset();
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Diagnostics');

    // Home Space: the request is sent and the typed error is shown.
    await _scrollTo(tester, 'diagnosticsList', 'openPanelTexture');
    await tester.tap(find.byKey(const Key('openPanelTexture')));
    await tester.pumpAndSettle();
    await _scrollTo(tester, 'diagnosticsList', 'lastError', up: true);
    expect(
      find.textContaining('Second panel failed: unsupported'),
      findsWidgets,
    );
    await _scrollTo(tester, 'diagnosticsList', 'openPanelTexture');

    await fake.requestFullSpace();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openPanelTexture')));
    await tester.pumpAndSettle();
    expect(fake.experimentalEntrypoint, 'secondPanelMain');
    expect(
      find.text('Open: side, texture, right, first frame in 1 ms'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('closePanel')));
    await tester.pumpAndSettle();
    expect(fake.experimentalPanel, isNull);
    expect(find.text('No extra panels open'), findsOneWidget);
  });

  testWidgets('a reopened panel comes back where it was left', (tester) async {
    final fake = FakeXrKitPlatform.headset();
    await fake.requestFullSpace();
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Diagnostics');
    await _scrollTo(tester, 'diagnosticsList', 'forgetPanelPositions');
    // Entering Full Space opened the side panel; the user drags it.
    await tester.tap(find.byKey(const Key('openPanelSurface')));
    await tester.pumpAndSettle();
    const moved = XrPose(XrVector3(0.7, -0.2, 0.3));
    fake.panelPoses['side'] = moved;

    await tester.tap(find.byKey(const Key('closePanel')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openPanelSurface')));
    await tester.pumpAndSettle();
    expect(fake.panelPoses['side'], moved);

    await tester.tap(find.byKey(const Key('closePanel')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('forgetPanelPositions')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openPanelSurface')));
    await tester.pumpAndSettle();
    expect(fake.panelPoses['side'], isNull);
  });

  testWidgets('placement choice and the toolbar reach the host', (
    tester,
  ) async {
    final fake = FakeXrKitPlatform.headset();
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Diagnostics');
    await _scrollTo(tester, 'diagnosticsList', 'autoOpenPanel');
    await tester.tap(find.byKey(const Key('autoOpenPanel')));
    await tester.pumpAndSettle();
    await fake.requestFullSpace();
    await tester.pumpAndSettle();

    await _scrollTo(tester, 'diagnosticsList', 'panelPlacement');
    await tester.tap(find.text('left'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openPanelSurface')));
    await tester.pumpAndSettle();
    expect(fake.experimentalPanel?.placement, XrPanelPlacement.left);
    expect(
      (fake.experimentalPanel?.widthPx, fake.experimentalPanel?.heightPx),
      (720, 900),
    );

    await tester.tap(find.byKey(const Key('openToolbar')));
    await tester.pumpAndSettle();
    expect(fake.experimentalEntrypoint, toolbarEntrypoint);
    expect(fake.experimentalPanel?.placement, XrPanelPlacement.below);
    expect(
      (fake.experimentalPanel?.widthPx, fake.experimentalPanel?.heightPx),
      (640, 160),
    );
  });

  testWidgets('side panel and toolbar stay open together and close alone', (
    tester,
  ) async {
    final fake = FakeXrKitPlatform.headset();
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Diagnostics');

    // Auto-open shows the side panel; the toolbar joins it.
    await fake.requestFullSpace();
    await tester.pumpAndSettle();
    await _scrollTo(tester, 'diagnosticsList', 'openToolbar');
    await tester.tap(find.byKey(const Key('openToolbar')));
    await tester.pumpAndSettle();
    expect(fake.experimentalPanels.keys, ['side', 'toolbar']);
    await _scrollTo(tester, 'diagnosticsList', 'panelStatus');
    expect(
      find.text(
        'Open: side, surface, right, first frame in 1 ms\n'
        'Open: toolbar, surface, below, first frame in 1 ms',
      ),
      findsOneWidget,
    );

    await _scrollTo(tester, 'diagnosticsList', 'closeToolbar');
    await tester.tap(find.byKey(const Key('closeToolbar')));
    await tester.pumpAndSettle();
    expect(fake.experimentalPanels.keys, ['side']);
    await tester.tap(find.byKey(const Key('closePanel')));
    await tester.pumpAndSettle();
    expect(fake.experimentalPanels, isEmpty);
  });

  testWidgets('toolbar shows the last button tapped', (tester) async {
    await tester.pumpWidget(const ToolbarApp());
    await tester.tap(find.byKey(const Key('toolbarPlay')));
    await tester.pump();
    expect(find.text('Play'), findsOneWidget);
  });

  testWidgets('entering Full Space opens the second panel unless turned off', (
    tester,
  ) async {
    final fake = FakeXrKitPlatform.headset();
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Diagnostics');

    await fake.requestFullSpace();
    await tester.pumpAndSettle();
    expect(fake.experimentalPanel?.renderMode, XrPanelRenderMode.surface);
    await _scrollTo(tester, 'diagnosticsList', 'panelStatus');
    expect(
      find.text('Open: side, surface, right, first frame in 1 ms'),
      findsOneWidget,
    );

    // Home Space closes it; with the switch off, Full Space leaves it closed.
    await fake.requestHomeSpace();
    await tester.pumpAndSettle();
    expect(fake.experimentalPanel, isNull);
    await _scrollTo(tester, 'diagnosticsList', 'autoOpenPanel', up: true);
    await tester.tap(find.byKey(const Key('autoOpenPanel')));
    await tester.pumpAndSettle();
    fake.requests.clear();
    await fake.requestFullSpace();
    await tester.pumpAndSettle();
    expect(fake.requests, isNot(contains('openPanel')));
    expect(find.text('No extra panels open'), findsOneWidget);
  });

  testWidgets('second panel UI keeps its own count', (tester) async {
    await tester.pumpWidget(const SecondPanelApp());
    await tester.tap(find.byKey(const Key('secondIncrement')));
    await tester.tap(find.byKey(const Key('secondIncrement')));
    await tester.pump();
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('round-trip check passes on a headset', (tester) async {
    final fake = FakeXrKitPlatform.headset();
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Diagnostics');

    await _scrollTo(tester, 'diagnosticsList', 'roundTrips');
    await tester.tap(find.byKey(const Key('roundTrips')));
    await tester.pumpAndSettle();
    expect(find.text('Round trips: 10/10 passed.'), findsOneWidget);
    expect(fake.requests.length, 20);
  });

  testWidgets('round-trip check reports an unobserved change', (tester) async {
    final fake = _SilentHeadset();
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Diagnostics');

    await _scrollTo(tester, 'diagnosticsList', 'roundTrips');
    await tester.tap(find.byKey(const Key('roundTrips')));
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(
      find.text('Round trips: 0/10 passed, then full not observed within 10s.'),
      findsOneWidget,
    );
  });

  testWidgets('lifecycle check passes', (tester) async {
    await tester.pumpWidget(
      XrKitExampleApp(platform: FakeXrKitPlatform.headset()),
    );
    await tester.pumpAndSettle();
    await _openTab(tester, 'Diagnostics');

    await _scrollTo(tester, 'diagnosticsList', 'lifecycle');
    await tester.tap(find.byKey(const Key('lifecycle')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Lifecycle: 10 controllers'), findsOneWidget);
  });

  testWidgets('event log records changes and clears', (tester) async {
    await tester.pumpWidget(
      XrKitExampleApp(platform: FakeXrKitPlatform.headset()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enter Full Space'));
    await tester.pumpAndSettle();

    await _openTab(tester, 'Events');
    expect(find.textContaining('mode home → full'), findsOneWidget);
    expect(find.text('Full Space requested'), findsOneWidget);

    await tester.tap(find.byKey(const Key('clearLog')));
    await tester.pumpAndSettle();
    expect(find.text('No events yet'), findsOneWidget);
  });

  testWidgets('tracking tab grants, reads the head and places anchors', (
    tester,
  ) async {
    final fake = FakeXrKitPlatform.headset();
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Tracking');

    // Without the permission the read fails with a visible error.
    await tester.tap(find.byKey(const Key('readHead')));
    await tester.pumpAndSettle();
    await _scrollTo(tester, 'trackingList', 'trackingError');
    expect(find.byKey(const Key('trackingError')), findsOneWidget);
    await tester.drag(
      find.byKey(const Key('trackingList')),
      const Offset(0, 2000),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('allow_headTracking')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('allow_sceneUnderstanding')));
    await tester.pumpAndSettle();
    expect(fake.grantedPermissions, {
      XrPermission.headTracking,
      XrPermission.sceneUnderstanding,
    });

    await tester.tap(find.byKey(const Key('readHead')));
    await tester.pumpAndSettle();
    expect(
      find.text('tracking\nposition (0.000, 1.600, 0.000)\nheading 0.0°'),
      findsOneWidget,
    );

    // Facing left (+90°), the anchor lands 1 m to the left, at head height.
    fake.head = XrTrackedPose(
      XrPose(
        const XrVector3(0, 1.6, 0),
        XrQuaternion.axisAngle(const XrVector3(0, 1, 0), math.pi / 2),
      ),
      XrTrackingState.tracking,
    );
    await _scrollTo(tester, 'trackingList', 'anchorAhead');
    await tester.tap(find.byKey(const Key('anchorAhead')));
    await tester.pumpAndSettle();
    expect(fake.anchorLabels.values, ['Anchor 1']);
    final placed = fake.anchors.values.single.pose.position;
    expect(placed.x, closeTo(-1, 1e-9));
    expect(placed.y, closeTo(1.6, 1e-9));
    expect(placed.z, closeTo(0, 1e-9));
    await _scrollTo(tester, 'trackingList', 'anchor_0');
    expect(
      find.textContaining('drift 0.0 cm, 1.00 m from head'),
      findsOneWidget,
    );

    // The device refines the anchor 5 cm; Refresh shows the drift.
    final id = fake.anchors.keys.single;
    fake.anchors[id] = XrAnchor(
      id: id,
      pose: const XrPose(XrVector3(-1, 1.6, 0.05)),
      trackingState: XrTrackingState.tracking,
    );
    await _scrollTo(tester, 'trackingList', 'refreshAnchors');
    await tester.tap(find.byKey(const Key('refreshAnchors')));
    await tester.pumpAndSettle();
    expect(find.textContaining('drift 5.0 cm'), findsOneWidget);

    await tester.tap(find.byKey(const Key('detachAnchors')));
    await tester.pumpAndSettle();
    expect(fake.anchors, isEmpty);
    expect(find.text('No anchors'), findsOneWidget);
  });

  testWidgets('hands show tracking and count pinches while following', (
    tester,
  ) async {
    final fake = FakeXrKitPlatform.headset()
      ..grantedPermissions.addAll(XrPermission.values);
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Tracking');
    await _scrollTo(tester, 'trackingList', 'readHands');
    await tester.tap(find.byKey(const Key('readHands')));
    await tester.pumpAndSettle();
    expect(find.text('Left: stopped'), findsOneWidget);

    XrHand right(double gap) => XrHand(
      side: XrHandSide.right,
      trackingState: XrTrackingState.tracking,
      joints: {
        for (final j in XrHandJoint.values) j: const XrPose(),
        XrHandJoint.thumbTip: const XrPose(XrVector3(0, 0, 0)),
        XrHandJoint.indexTip: XrPose(XrVector3(gap, 0, 0)),
      },
    );
    // The Hands section has its own Follow switch, shared with Head pose.
    await _scrollTo(tester, 'trackingList', 'followHands');
    await tester.tap(find.byKey(const Key('followHands')));
    fake.hands[XrHandSide.right] = right(0.06);
    await tester.pump(const Duration(milliseconds: 300));
    fake.hands[XrHandSide.right] = right(0.01);
    await tester.pump(const Duration(milliseconds: 300));
    // Holding the pinch doesn't count again; releasing and pinching does.
    await tester.pump(const Duration(milliseconds: 300));
    fake.hands[XrHandSide.right] = right(0.06);
    await tester.pump(const Duration(milliseconds: 300));
    fake.hands[XrHandSide.right] = right(0.01);
    await tester.pump(const Duration(milliseconds: 300));
    await _scrollTo(tester, 'trackingList', 'pinchCount');
    expect(find.text('Pinches: 2'), findsOneWidget);
    expect(find.textContaining('pinch 1.0 cm (pinching)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('followHands')));
    await tester.pumpAndSettle();
  });

  testWidgets('no anchor is placed from a stale head pose', (tester) async {
    final fake = FakeXrKitPlatform.headset()
      ..grantedPermissions.addAll(XrPermission.values)
      ..head = const XrTrackedPose(XrPose.identity, XrTrackingState.stopped);
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Tracking');
    await _scrollTo(tester, 'trackingList', 'anchorAhead');
    await tester.tap(find.byKey(const Key('anchorAhead')));
    await tester.pumpAndSettle();
    expect(fake.anchors, isEmpty);
    await _scrollTo(tester, 'trackingList', 'trackingError');
    expect(find.textContaining('Head is stopped'), findsOneWidget);
  });

  testWidgets('follow polls until an error stops it', (tester) async {
    final fake = FakeXrKitPlatform.headset()
      ..grantedPermissions.addAll(XrPermission.values);
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Tracking');

    await _scrollTo(tester, 'trackingList', 'followHead');
    await tester.tap(find.byKey(const Key('followHead')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.textContaining('position (0.000, 1.600, 0.000)'),
      findsOneWidget,
    );

    fake.head = const XrTrackedPose(
      XrPose(XrVector3(0.5, 1.6, 0)),
      XrTrackingState.paused,
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('paused'), findsOneWidget);

    fake.grantedPermissions.clear();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await _scrollTo(tester, 'trackingList', 'trackingError');
    expect(
      find.textContaining('Follow stopped: permissionDenied'),
      findsOneWidget,
    );
    final follow = tester.widget<SwitchListTile>(
      find.byKey(const Key('followHands')),
    );
    expect(follow.value, isFalse);
  });

  testWidgets('chimes play at the panel and loop at an anchor', (tester) async {
    final fake = FakeXrKitPlatform.headset()
      ..grantedPermissions.addAll(XrPermission.values);
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Tracking');

    await _scrollTo(tester, 'trackingList', 'soundStatus');
    expect(find.text('No sound played yet'), findsOneWidget);
    await tester.tap(find.byKey(const Key('chimePanel')));
    await tester.pumpAndSettle();
    expect(find.text('Last: spatial at main panel'), findsOneWidget);
    expect(fake.sounds.values.single.source, 'assets/chime.wav');

    // Anchor buttons wait for an anchor.
    expect(
      tester.widget<FilledButton>(find.byKey(const Key('chimeAnchor'))).enabled,
      isFalse,
    );
    await _scrollTo(tester, 'trackingList', 'anchorAhead');
    await tester.tap(find.byKey(const Key('anchorAhead')));
    await tester.pumpAndSettle();
    await _scrollTo(tester, 'trackingList', 'soundStatus');
    await tester.tap(find.byKey(const Key('loopAnchor')));
    await tester.pumpAndSettle();
    expect(find.text('Last: spatial at Anchor 1, 1 looping'), findsOneWidget);
    expect(fake.playing.values.last.anchorId, fake.anchors.keys.single);

    await tester.tap(find.byKey(const Key('stopSounds')));
    await tester.pumpAndSettle();
    expect(fake.playing.values.where((s) => s.anchorId != null), isEmpty);
    expect(find.text('Last: spatial at Anchor 1'), findsOneWidget);
    // Loaded once, reused.
    expect(fake.requests.where((r) => r == 'loadSound'), hasLength(1));
  });

  testWidgets('looking up places the anchor along the gaze, upright', (
    tester,
  ) async {
    final fake = FakeXrKitPlatform.headset()
      ..grantedPermissions.addAll(XrPermission.values);
    // Facing forward (-z) and tilted 30° up (positive rotation about +x).
    fake.head = XrTrackedPose(
      XrPose(
        const XrVector3(0, 1.6, 0),
        XrQuaternion.axisAngle(const XrVector3(1, 0, 0), math.pi / 6),
      ),
      XrTrackingState.tracking,
    );
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Tracking');
    await tester.tap(find.byKey(const Key('anchorAhead')));
    await tester.pumpAndSettle();

    final pose = fake.anchors.values.single.pose;
    expect(pose.position.x, closeTo(0, 1e-9));
    expect(pose.position.y, closeTo(1.6 + 0.5, 1e-9)); // sin 30° up
    expect(pose.position.z, closeTo(-math.sqrt(3) / 2, 1e-9));
    // No pitch in the marker's orientation: its forward stays level.
    expect(pose.forward.y, closeTo(0, 1e-9));
  });

  testWidgets('a session change reloads the chime once', (tester) async {
    final fake = FakeXrKitPlatform.headset();
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Tracking');
    await _scrollTo(tester, 'trackingList', 'soundStatus');
    await tester.tap(find.byKey(const Key('chimePanel')));
    await tester.pumpAndSettle();

    fake.sounds.clear(); // as if the session ended
    await tester.tap(find.byKey(const Key('chimePanel')));
    await tester.pumpAndSettle();
    expect(fake.requests.where((r) => r == 'loadSound'), hasLength(2));
    expect(find.byKey(const Key('trackingError')), findsNothing);
  });

  testWidgets('cubes are placed ahead and at an anchor, turned and removed', (
    tester,
  ) async {
    final fake = FakeXrKitPlatform.headset()
      ..grantedPermissions.addAll(XrPermission.values);
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Tracking');

    // Home Space: placing fails with a visible error.
    await _scrollTo(tester, 'trackingList', 'modelStatus');
    await tester.tap(find.byKey(const Key('cubeAhead')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('trackingError')), findsOneWidget);
    expect(fake.placedModels, isEmpty);

    await fake.requestFullSpace();
    await tester.tap(find.byKey(const Key('cubeAhead')));
    await tester.pumpAndSettle();
    expect(find.text('1 placed: world'), findsOneWidget);
    final ahead = fake.modelPoses.values.single.$1;
    expect(ahead.position.z, closeTo(-1, 1e-9)); // 1 m along the gaze

    await _scrollTo(tester, 'trackingList', 'anchorAhead');
    await tester.tap(find.byKey(const Key('anchorAhead')));
    await tester.pumpAndSettle();
    await _scrollTo(tester, 'trackingList', 'modelStatus');
    await tester.tap(find.byKey(const Key('cubeAnchor')));
    await tester.pumpAndSettle();
    expect(find.text('2 placed: world, Anchor 1'), findsOneWidget);
    expect(fake.placedModels.values.last.anchorId, fake.anchors.keys.single);
    // Loaded once, reused.
    expect(fake.requests.where((r) => r == 'loadModel'), hasLength(1));

    await tester.tap(find.byKey(const Key('turnModels')));
    await tester.pumpAndSettle();
    expect(fake.requests.where((r) => r == 'moveModel'), hasLength(2));
    final turned = fake.modelPoses.values.first.$1;
    expect(turned.position, ahead.position);
    expect(turned.orientation, isNot(ahead.orientation));

    await tester.tap(find.byKey(const Key('removeModels')));
    await tester.pumpAndSettle();
    expect(fake.placedModels, isEmpty);
    expect(find.text('No cubes placed'), findsOneWidget);
  });

  testWidgets('detaching anchors drops their cubes from the list', (
    tester,
  ) async {
    final fake = FakeXrKitPlatform.headset()
      ..grantedPermissions.addAll(XrPermission.values);
    await fake.requestFullSpace();
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Tracking');
    await tester.tap(find.byKey(const Key('anchorAhead')));
    await tester.pumpAndSettle();
    await _scrollTo(tester, 'trackingList', 'modelStatus');
    await tester.tap(find.byKey(const Key('cubeAnchor')));
    await tester.pumpAndSettle();
    expect(find.text('1 placed: Anchor 1'), findsOneWidget);

    await _scrollTo(tester, 'trackingList', 'detachAnchors');
    await tester.tap(find.byKey(const Key('detachAnchors')));
    await tester.pumpAndSettle();
    await _scrollTo(tester, 'trackingList', 'modelStatus');
    expect(find.text('No cubes placed'), findsOneWidget);
    expect(fake.placedModels, isEmpty);
  });

  testWidgets('the depth-test switch sets the app\'s choice', (tester) async {
    final fake = FakeXrKitPlatform.headset();
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Tracking');
    await _scrollTo(tester, 'trackingList', 'panelDepthTest');
    expect(find.textContaining('xr_kit default'), findsOneWidget);
    await tester.tap(find.byKey(const Key('panelDepthTest')));
    await tester.pumpAndSettle();
    expect(fake.panelDepthTest, isTrue);
    expect(find.textContaining('Set by the app'), findsOneWidget);
  });

  testWidgets('surfaces are listed and a cube stands on the table', (
    tester,
  ) async {
    final fake = FakeXrKitPlatform.headset()
      ..grantedPermissions.addAll(XrPermission.values);
    await fake.requestFullSpace();
    fake.detectedPlanes.addAll(const [
      XrPlane(
        id: 'floor',
        type: XrPlaneType.horizontalUp,
        label: XrPlaneLabel.floor,
        centerPose: XrPose(XrVector3(0, 0, -1)),
        width: 4,
        depth: 3,
        trackingState: XrTrackingState.tracking,
      ),
      XrPlane(
        id: 'table',
        type: XrPlaneType.horizontalUp,
        label: XrPlaneLabel.table,
        centerPose: XrPose(XrVector3(0, 0.7, -1)),
        width: 1,
        depth: 0.6,
        trackingState: XrTrackingState.tracking,
      ),
    ]);
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Tracking');
    await _scrollTo(tester, 'trackingList', 'surfaceStatus');
    expect(find.text('No surfaces found yet'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('cubeOnSurface')))
          .enabled,
      isFalse,
    );

    await tester.tap(find.byKey(const Key('findSurfaces')));
    await tester.pumpAndSettle();
    expect(find.text('2 found'), findsOneWidget);
    // Largest first.
    expect(find.text('floor (horizontalUp)'), findsOneWidget);
    // A table wins over the larger floor.
    expect(find.text('Cube on the table'), findsOneWidget);

    await tester.tap(find.byKey(const Key('cubeOnSurface')));
    await tester.pumpAndSettle();
    final anchor = fake.anchors.values.single;
    expect(anchor.pose.position, const XrVector3(0, 0.7, -1));
    final cube = fake.placedModels.values.single;
    expect(cube.anchorId, anchor.id);
    expect(fake.modelPoses[cube.id]!.$1.position, const XrVector3(0, 0.1, 0));
    await _scrollTo(tester, 'trackingList', 'modelStatus');
    expect(find.text('1 placed: On table 1'), findsOneWidget);
  });

  testWidgets('a cube lands where the gaze meets the table', (tester) async {
    final fake = FakeXrKitPlatform.headset()
      ..grantedPermissions.addAll(XrPermission.values)
      // Looking 45 degrees down from 1.6 m.
      ..head = XrTrackedPose(
        XrPose(
          const XrVector3(0, 1.6, 0),
          XrQuaternion.axisAngle(const XrVector3(1, 0, 0), -math.pi / 4),
        ),
        XrTrackingState.tracking,
      );
    await fake.requestFullSpace();
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Tracking');
    await _scrollTo(tester, 'trackingList', 'cubeWhereLooking');

    await tester.tap(find.byKey(const Key('cubeWhereLooking')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing hit'), findsWidgets);
    expect(fake.anchors, isEmpty);

    fake.detectedPlanes.add(
      const XrPlane(
        id: 'table',
        type: XrPlaneType.horizontalUp,
        label: XrPlaneLabel.table,
        centerPose: XrPose(XrVector3(0, 0.7, -1)),
        width: 1,
        depth: 0.6,
        trackingState: XrTrackingState.tracking,
      ),
    );
    await tester.tap(find.byKey(const Key('cubeWhereLooking')));
    await tester.pumpAndSettle();
    final anchor = fake.anchors.values.single;
    expect(anchor.pose.position.y, closeTo(0.7, 1e-9));
    expect(anchor.pose.position.z, closeTo(-0.9, 1e-9));
    expect(fake.placedModels.values.single.anchorId, anchor.id);
    expect(find.textContaining('Last look hit 1.27 m away'), findsOneWidget);
  });

  testWidgets('a tapped cube turns and a dragged one stays put', (
    tester,
  ) async {
    final fake = FakeXrKitPlatform.headset()
      ..grantedPermissions.addAll(XrPermission.values);
    await fake.requestFullSpace();
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Tracking');
    await _scrollTo(tester, 'trackingList', 'cubeAhead');
    await tester.tap(find.byKey(const Key('cubeAhead')));
    await tester.pumpAndSettle();
    final cube = fake.placedModels.values.single;
    expect(fake.modelInteraction[cube.id], (true, true));

    const moved = XrPose(XrVector3(0.5, 1.2, -2));
    fake.dragModel(cube.id, moved);
    await tester.pumpAndSettle();

    fake.tapModel(cube.id);
    await tester.pumpAndSettle();
    final (pose, _) = fake.modelPoses[cube.id]!;
    expect(pose.position, moved.position);
    expect(pose.orientation.yawDegrees, closeTo(45, 1e-6));
    await _scrollTo(tester, 'trackingList', 'cubeTaps');
    expect(find.text('Cube taps: 1'), findsOneWidget);
  });

  testWidgets('a saved anchor comes back after a restart', (tester) async {
    final fake = FakeXrKitPlatform.headset()
      ..grantedPermissions.addAll(XrPermission.values);
    await fake.requestFullSpace();
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Tracking');
    await _scrollTo(tester, 'trackingList', 'saveAnchor');
    await tester.tap(find.byKey(const Key('saveAnchor')));
    await tester.pumpAndSettle();
    expect(fake.persistedAnchors, hasLength(1));

    // A new app instance: the anchor list starts empty.
    fake.simulateRestart();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Tracking');
    await _scrollTo(tester, 'trackingList', 'restoreAnchors');
    await tester.tap(find.byKey(const Key('restoreAnchors')));
    await tester.pumpAndSettle();
    final restored = fake.anchors.values.single;
    expect(restored.persistentId, fake.persistedAnchors.keys.single);

    await tester.tap(find.byKey(const Key('forgetSavedAnchors')));
    await tester.pumpAndSettle();
    expect(fake.persistedAnchors, isEmpty);
  });

  testWidgets('a cube stands on a QR code', (tester) async {
    final fake = FakeXrKitPlatform.headset()
      ..grantedPermissions.addAll(XrPermission.values);
    await fake.requestFullSpace();
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Tracking');
    await _scrollTo(tester, 'trackingList', 'qrStatus');
    expect(find.text('No QR codes found yet'), findsOneWidget);

    fake.visibleQrCodes.add(
      const XrQrCode(
        id: 'q1',
        data: 'hello aura',
        centerPose: XrPose(XrVector3(0, 0.8, -1)),
        width: 0.1,
        height: 0.1,
        trackingState: XrTrackingState.tracking,
      ),
    );
    await tester.tap(find.byKey(const Key('findQrCodes')));
    await tester.pumpAndSettle();
    expect(find.text('"hello aura"'), findsOneWidget);

    await tester.tap(find.byKey(const Key('cubeOnQrCode')));
    await tester.pumpAndSettle();
    final anchor = fake.anchors.values.single;
    expect(anchor.pose.position, const XrVector3(0, 0.8, -1));
    expect(fake.placedModels.values.single.anchorId, anchor.id);
  });

  testWidgets('the stay-put switch opens the side panel in activity space', (
    tester,
  ) async {
    final fake = FakeXrKitPlatform.headset();
    await fake.requestFullSpace();
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Diagnostics');
    await _scrollTo(tester, 'diagnosticsList', 'panelStaysPut');
    await tester.tap(find.byKey(const Key('panelStaysPut')));
    await tester.pumpAndSettle();
    await _scrollTo(tester, 'diagnosticsList', 'openPanelSurface');
    await tester.tap(find.byKey(const Key('openPanelSurface')));
    await tester.pumpAndSettle();
    expect(
      fake.experimentalPanels['side']!.parent,
      XrPanelParent.activitySpace,
    );
  });

  testWidgets('the pin switch opens the side panel pinnable', (tester) async {
    final fake = FakeXrKitPlatform.headset()
      ..grantedPermissions.addAll(XrPermission.values);
    await fake.requestFullSpace();
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Diagnostics');
    await _scrollTo(tester, 'diagnosticsList', 'pinToSurfaces');
    await tester.tap(find.byKey(const Key('pinToSurfaces')));
    await tester.pumpAndSettle();
    await _scrollTo(tester, 'diagnosticsList', 'openPanelSurface');
    await tester.tap(find.byKey(const Key('openPanelSurface')));
    await tester.pumpAndSettle();
    expect(fake.pinnedPanels, {'side'});
  });

  testWidgets('the room environment and passthrough controls', (tester) async {
    final fake = FakeXrKitPlatform.headset()
      ..modelSources.add('assets/room.glb');
    await fake.requestFullSpace();
    await tester.pumpWidget(XrKitExampleApp(platform: fake));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Tracking');
    await _scrollTo(tester, 'trackingList', 'passthroughStatus');

    await tester.tap(find.byKey(const Key('roomEnvironment')));
    await tester.pumpAndSettle();
    expect(fake.environment?.source, 'assets/room.glb');
    await tester.tap(find.byKey(const Key('roomEnvironment')));
    await tester.pumpAndSettle();
    expect(fake.environment, isNull);

    expect(find.text('Passthrough not read yet'), findsOneWidget);
    await tester.tap(find.byKey(const Key('passthrough-50%')));
    await tester.pumpAndSettle();
    expect(fake.requests, contains('passthrough:0.5'));
    expect(find.text('Passthrough now 50%'), findsOneWidget);
    await tester.tap(find.byKey(const Key('passthrough-Default')));
    await tester.pumpAndSettle();
    expect(find.text('Passthrough now 100%'), findsOneWidget);
  });
}

/// Accepts requests but never reports a mode change.
class _SilentHeadset extends FakeXrKitPlatform {
  _SilentHeadset() : super(initial: FakeXrKitPlatform.headsetCapabilities);

  @override
  Future<void> requestFullSpace() async => requests.add('full');

  @override
  Future<void> requestHomeSpace() async => requests.add('home');
}
