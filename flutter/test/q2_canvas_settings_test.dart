import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/pages/q2_beside_settings.dart';
import 'package:flutter_hbb/desktop/pages/q2_canvas_editor.dart';
import 'package:flutter_hbb/desktop/q2/q2_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget wrap(Widget child) {
    return MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(body: child),
    );
  }

  test('compact canvas tiles keep a physical gap at 72 percent zoom', () {
    const scale = 0.2;
    final screen1 = Q2Monitor(
      device: 'local',
      index: 0,
      name: 'Screen 1',
      xMm: 0,
      yMm: 0,
      widthMm: 287,
      heightMm: 510,
      widthPx: 1080,
      heightPx: 1920,
    );
    final screen2 = Q2Monitor(
      device: 'local',
      index: 1,
      name: 'Screen 2',
      xMm: 295,
      yMm: 40,
      widthMm: 531,
      heightMm: 299,
      widthPx: 1920,
      heightPx: 1080,
    );

    final a = canvasMonitorRect(screen1, scale: scale, pan: Offset.zero);
    final b = canvasMonitorRect(screen2, scale: scale, pan: Offset.zero);
    expect(canvasTilesOverlap(a, b), isFalse);
    expect(a.width, closeTo(287 * scale, 0.01));
    expect(b.left, greaterThan(a.right));
    expect(canvasTileIsCompact(a.size), isTrue);
  });

  test('default remote placement sits beside the local cluster', () {
    final origin = defaultPeerOriginMm([
      Q2Monitor(
        device: 'local',
        index: 0,
        xMm: 10,
        yMm: 20,
        widthMm: 287,
        heightMm: 510,
        widthPx: 1080,
        heightPx: 1920,
      ),
      Q2Monitor(
        device: 'local',
        index: 1,
        xMm: 305,
        yMm: 80,
        widthMm: 531,
        heightMm: 299,
        widthPx: 1920,
        heightPx: 1080,
      ),
    ]);
    expect(origin.dx, 305 + 531 + kCanvasPeerGapMm);
    expect(origin.dy, 20);
  });

  test('detached remote tiles are treated as far from the local cluster', () {
    final locals = [
      Q2Monitor(
        device: 'local',
        index: 0,
        xMm: 1687,
        yMm: 1369,
        widthMm: 287,
        heightMm: 510,
        widthPx: 1080,
        heightPx: 1920,
      ),
    ];
    final detached = Q2Monitor(
      device: '100.82.184.123',
      index: 0,
      xMm: 1223,
      yMm: 644,
      widthMm: 520,
      heightMm: 293,
      widthPx: 1920,
      heightPx: 1080,
    );
    expect(monitorNearCluster(detached, locals), isFalse);
  });

  testWidgets('default placement selector saves the backend option key',
      (tester) async {
    var saved = 'beside';
    await tester.pumpWidget(wrap(Q2DefaultPlacementSelector(
      value: saved,
      onChanged: (next) => saved = next,
    )));

    expect(find.text('Default placement'), findsOneWidget);
    expect(find.text('Beside'), findsOneWidget);
    expect(find.text('Inside (windowed)'), findsOneWidget);
    expect(find.text('Inside (fullscreen)'), findsOneWidget);
    expect(find.text('Lent'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.text('Inside (fullscreen)'));
    expect(saved, 'inside-fullscreen');
    await tester.tap(find.text('Lent'));
    expect(saved, 'lent');
  });

  test('pairing caption prefers hostname and falls back to the IP', () {
    expect(
      pairedPeerCaption(
        id: '100.82.184.123',
        hostname: 'MacBook Air som lithör Johan',
      ),
      'MacBook Air som lithör Johan · 100.82.184.123',
    );
    expect(pairedPeerCaption(id: '100.82.184.123'), '100.82.184.123');
  });
}
