import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/q2/q2_device_card.dart';
import 'package:flutter_hbb/desktop/q2/q2_theme.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget wrap(Widget child) {
    return MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(body: child),
    );
  }

  testWidgets('online paired card shows Connect, Beside, Files, and Unpair',
      (tester) async {
    var connected = false;
    await tester.pumpWidget(wrap(Q2DeviceCard(
      data: const Q2DeviceCardData(
        id: '100.120.145.30',
        name: 'Studio Mac',
        platform: 'Mac OS',
        isLocal: false,
        online: true,
        paired: true,
        besideActive: true,
        placementLabel: 'Beside',
      ),
      onConnect: () => connected = true,
      onBeside: () {},
      onFiles: () {},
      onPair: () {},
      onManage: () {},
    )));

    expect(find.text('Studio Mac'), findsOneWidget);
    expect(find.text('Beside active'), findsOneWidget);
    expect(find.text('Paired'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
    expect(find.text('Files'), findsOneWidget);
    expect(find.text('Unpair'), findsOneWidget);
    expect(find.text('Wake'), findsNothing);

    await tester.tap(find.text('Connect'));
    expect(connected, isTrue);
  });

  testWidgets('asleep unpaired card shows Wake and Pair', (tester) async {
    await tester.pumpWidget(wrap(const Q2DeviceCard(
      data: Q2DeviceCardData(
        id: '100.82.184.123',
        name: 'Office PC',
        platform: 'Windows',
        isLocal: false,
        online: false,
        paired: false,
        besideActive: false,
        placementLabel: 'Beside',
      ),
    )));

    expect(find.text('Asleep'), findsOneWidget);
    expect(find.text('Unpaired'), findsOneWidget);
    expect(find.text('Wake'), findsOneWidget);
    expect(find.text('Pair'), findsOneWidget);
    expect(find.text('Connect'), findsNothing);
  });

  testWidgets('status pill renders its label', (tester) async {
    await tester.pumpWidget(wrap(const Q2StatusPill(
      label: 'Tailscale · 3 online',
      color: Q2Theme.online,
    )));
    expect(find.text('Tailscale · 3 online'), findsOneWidget);
  });
}
