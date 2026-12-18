import 'package:flutter_test/flutter_test.dart';
import 'package:jarvis_mock/jarvis_card_controller.dart';
import 'package:jarvis_mock/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xr_kit/testing/fake_xr_kit_platform.dart';
import 'package:xr_kit/xr_kit.dart';

const _tick = Duration(milliseconds: 10);

JarvisCardController _card() =>
    JarvisCardController(wordInterval: _tick, answers: ['One two three.']);

void main() {
  testWidgets('mic listens, then streams the answer word by word', (
    tester,
  ) async {
    final card = _card();
    await tester.pumpWidget(
      JarvisMockApp(platform: FakeXrKitPlatform(), card: card),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ready'), findsOneWidget);

    await tester.tap(find.byKey(const Key('mic')));
    await tester.pump();
    expect(card.phase, JarvisPhase.listening);

    await tester.tap(find.byKey(const Key('mic')));
    await tester.pump(_tick);
    expect(find.text('One'), findsOneWidget);
    await tester.pump(_tick);
    expect(find.text('One two'), findsOneWidget);
    await tester.pump(_tick);
    expect(find.text('One two three.'), findsOneWidget);
    expect(card.phase, JarvisPhase.done);
    card.dispose();
  });

  testWidgets('dismiss hides the card and Show brings it back', (tester) async {
    final card = _card();
    await tester.pumpWidget(
      JarvisMockApp(platform: FakeXrKitPlatform(), card: card),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('dismiss')));
    await tester.pump();
    expect(find.byKey(const Key('mic')), findsNothing);

    await tester.tap(find.byKey(const Key('showCard')));
    await tester.pump();
    expect(find.byKey(const Key('mic')), findsOneWidget);
    expect(card.phase, JarvisPhase.idle);
    card.dispose();
  });

  testWidgets('dismissing mid-answer stops streaming', (tester) async {
    final card = _card();
    await tester.pumpWidget(
      JarvisMockApp(platform: FakeXrKitPlatform(), card: card),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('mic')));
    await tester.tap(find.byKey(const Key('mic')));
    await tester.pump(_tick);

    await tester.tap(find.byKey(const Key('dismiss')));
    await tester.pump(_tick * 5);
    expect(card.phase, JarvisPhase.dismissed);
    expect(card.text, isEmpty);
    card.dispose();
  });

  testWidgets('phone: no space button, normal screen', (tester) async {
    await tester.pumpWidget(
      JarvisMockApp(platform: FakeXrKitPlatform(), card: _card()),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('space')), findsNothing);
    expect(find.textContaining('Not an XR device'), findsOneWidget);
  });

  testWidgets('headset: card moves to Full Space and back, keeping text', (
    tester,
  ) async {
    final fake = FakeXrKitPlatform.headset();
    final card = _card();
    await tester.pumpWidget(JarvisMockApp(platform: fake, card: card));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('mic')));
    await tester.tap(find.byKey(const Key('mic')));
    await tester.pump(_tick * 3);
    expect(find.text('One two three.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('space')));
    await tester.pumpAndSettle();
    expect(fake.current.spaceMode, XrSpaceMode.full);
    expect(find.text('Full Space'), findsOneWidget);

    await tester.tap(find.byKey(const Key('space')));
    await tester.pumpAndSettle();
    expect(fake.current.spaceMode, XrSpaceMode.home);
    expect(find.text('One two three.'), findsOneWidget);
    card.dispose();
  });
}
