import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/q2/q2_device_card.dart';
import 'package:flutter_hbb/desktop/q2/q2_models.dart';
import 'package:flutter_hbb/desktop/q2/q2_theme.dart';
import 'package:flutter_hbb/desktop/q2/q2_workspace_chrome.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget wrap(Widget child, {Size size = const Size(900, 600), bool dark = true}) {
    return MaterialApp(
      theme: dark ? ThemeData.dark() : ThemeData.light(),
      home: MediaQuery(
        data: MediaQueryData(size: size),
        child: Scaffold(body: child),
      ),
    );
  }

  testWidgets('online paired card shows Connect, Beside, Inside, Lent, Files',
      (tester) async {
    var connected = false;
    var lent = false;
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
      onInside: () {},
      onLent: () => lent = true,
      onFiles: () {},
      onPair: () {},
      onManage: () {},
    )));

    expect(find.text('Studio Mac'), findsOneWidget);
    expect(find.text('Beside active'), findsOneWidget);
    expect(find.text('Paired'), findsOneWidget);
    expect(find.text('Beside'), findsOneWidget);
    expect(find.text('Beside on'), findsNothing);
    expect(find.text('Connect'), findsOneWidget);
    expect(find.text('Inside'), findsOneWidget);
    expect(find.text('Lent'), findsOneWidget);
    expect(find.text('Files'), findsOneWidget);
    expect(find.text('Manage'), findsOneWidget);
    expect(find.text('Unpair'), findsOneWidget);
    expect(find.textContaining('Confirm Pair on Studio Mac'), findsOneWidget);
    expect(find.text('Wake'), findsNothing);

    await tester.tap(find.text('Connect'));
    expect(connected, isTrue);
    await tester.tap(find.text('Lent'));
    expect(lent, isTrue);
  });

  testWidgets('asleep unpaired card shows Wake, Pair, and mutual pairing hint',
      (tester) async {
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
    expect(find.text('Beside'), findsNothing);
    expect(find.text('Wake'), findsOneWidget);
    expect(find.text('Pair'), findsOneWidget);
    expect(find.text('Manage'), findsOneWidget);
    expect(find.text('Connect'), findsNothing);
    expect(find.text('Inside'), findsNothing);
    expect(find.text('Lent'), findsNothing);
    expect(find.textContaining('pair this computer'), findsOneWidget);
  });

  testWidgets('unpaired online card shows Online and Unpaired without Beside',
      (tester) async {
    await tester.pumpWidget(wrap(const Q2DeviceCard(
      data: Q2DeviceCardData(
        id: '100.120.145.30',
        name: 'Johans',
        platform: 'Windows',
        isLocal: false,
        online: true,
        paired: false,
        besideActive: false,
        placementLabel: 'Beside',
      ),
    )));

    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Unpaired'), findsOneWidget);
    expect(find.text('Beside'), findsNothing);
    expect(find.text('Beside active'), findsNothing);
    expect(find.text('Pair'), findsOneWidget);
    expect(find.text('Manage'), findsOneWidget);
    expect(find.text('Wake'), findsNothing);
    expect(find.text('Connect'), findsNothing);
  });

  testWidgets('waking card disables Wake and shows progress', (tester) async {
    await tester.pumpWidget(wrap(const Q2DeviceCard(
      data: Q2DeviceCardData(
        id: '100.82.184.123',
        name: 'Office PC',
        platform: 'Windows',
        isLocal: false,
        online: false,
        paired: true,
        besideActive: false,
        placementLabel: 'Beside',
        waking: true,
      ),
    )));

    expect(find.text('Waking'), findsOneWidget);
    expect(find.text('Waking…'), findsOneWidget);
  });

  testWidgets('status pill renders its label', (tester) async {
    await tester.pumpWidget(wrap(const Q2StatusPill(
      label: 'Tailscale · 3 online',
      color: Q2Theme.online,
    )));
    expect(find.text('Tailscale · 3 online'), findsOneWidget);
  });

  testWidgets('Tailscale banner and empty state stay readable in light mode',
      (tester) async {
    await tester.pumpWidget(wrap(
      const Column(
        children: [
          Q2NetBanner(
              message:
                  'Tailscale is not running. Install it from https://tailscale.com/download and sign in to your personal tailnet.'),
          Q2EmptyPeers(tailscaleDown: true),
        ],
      ),
      dark: false,
    ));

    expect(find.textContaining('Tailscale is not running'), findsOneWidget);
    expect(find.textContaining('until Tailscale is running'), findsOneWidget);
  });

  testWidgets('header and placement switcher fit a compact 900x600 window',
      (tester) async {
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(wrap(
      Column(
        children: [
          Q2WorkspaceHeader(
            tailscaleOk: false,
            onlineCount: 1,
            onDiagnostics: () {},
            onSettings: () {},
          ),
          const Q2PlacementSwitcher(kind: Q2PlacementKind.lent),
        ],
      ),
      size: const Size(900, 600),
    ));

    expect(tester.takeException(), isNull);
    expect(find.text('q2crazyDesk'), findsOneWidget);
    expect(find.text('Tailscale offline'), findsOneWidget);
    expect(find.text('Beside'), findsOneWidget);
    expect(find.text('Inside'), findsOneWidget);
    expect(find.text('Lent'), findsOneWidget);
  });

  testWidgets('header fits a wide 1920x1080 window', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(wrap(
      Q2WorkspaceHeader(
        tailscaleOk: true,
        onlineCount: 3,
        onDiagnostics: () {},
        onSettings: () {},
      ),
      size: const Size(1920, 1080),
    ));

    expect(tester.takeException(), isNull);
    expect(find.text('One desk across your computers'), findsOneWidget);
    expect(find.text('Diagnostics'), findsOneWidget);
  });
}
