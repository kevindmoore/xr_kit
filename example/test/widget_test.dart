import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xr_kit/testing/fake_xr_kit_platform.dart';
import 'package:xr_kit/xr_kit.dart';
import 'package:xr_kit_example/main.dart';
import 'package:xr_kit_example/second_panel.dart';

Future<void> _openTab(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
  );
  await tester.pumpAndSettle();
}

/// Scrolls the lazily built list [listKey] until [targetKey] is on screen.
Future<void> _scrollTo(
  WidgetTester tester,
  String listKey,
  String targetKey,
) async {
  await tester.scrollUntilVisible(
    find.byKey(Key(targetKey)),
    150,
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
      'Activity attached',
      'Space mode',
      'XR session',
      'Can request Full Space',
      'Can request Home Space',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Android XR device'), findsOneWidget);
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
    expect(
      find.textContaining('Second panel failed: unsupported'),
      findsWidgets,
    );

    await fake.requestFullSpace();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openPanelTexture')));
    await tester.pumpAndSettle();
    expect(fake.experimentalEntrypoint, 'secondPanelMain');
    expect(find.text('Open: texture, first frame in 1 ms'), findsOneWidget);

    await tester.tap(find.byKey(const Key('closePanel')));
    await tester.pumpAndSettle();
    expect(fake.experimentalPanel, isNull);
    expect(find.text('No second panel open'), findsOneWidget);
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
    expect(find.text('Open: surface, first frame in 1 ms'), findsOneWidget);

    // Home Space closes it; with the switch off, Full Space leaves it closed.
    await fake.requestHomeSpace();
    await tester.pumpAndSettle();
    expect(fake.experimentalPanel, isNull);
    await _scrollTo(tester, 'diagnosticsList', 'autoOpenPanel');
    await tester.tap(find.byKey(const Key('autoOpenPanel')));
    await tester.pumpAndSettle();
    fake.requests.clear();
    await fake.requestFullSpace();
    await tester.pumpAndSettle();
    expect(fake.requests, isNot(contains('openPanel')));
    expect(find.text('No second panel open'), findsOneWidget);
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
}

/// Accepts requests but never reports a mode change.
class _SilentHeadset extends FakeXrKitPlatform {
  _SilentHeadset() : super(initial: FakeXrKitPlatform.headsetCapabilities);

  @override
  Future<void> requestFullSpace() async => requests.add('full');

  @override
  Future<void> requestHomeSpace() async => requests.add('home');
}
