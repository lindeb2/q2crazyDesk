import 'package:flutter_hbb/desktop/q2/q2_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Tailscale peer ids stay inside 100.64.0.0/10', () {
    expect(isTailscalePeerId('100.120.145.30'), isTrue);
    expect(isTailscalePeerId('100.82.184.123'), isTrue);
    expect(isTailscalePeerId('192.168.1.10'), isFalse);
    expect(isTailscalePeerId('2 632 375'), isFalse);
  });

  test('pairing list round-trips without empty entries', () {
    final ids = parsePairedIds(' 100.82.184.123,100.120.145.30, ');
    expect(ids, {'100.82.184.123', '100.120.145.30'});
    expect(encodePairedIds(ids), '100.120.145.30,100.82.184.123');
  });

  test('pairing list drops malformed and non-Tailscale entries', () {
    final ids = parsePairedIds(
        '100.120.145.30, macbook, 192.168.1.9, 100.200.1.1, , 100.82.184.123');
    expect(ids, {'100.120.145.30', '100.82.184.123'});
    expect(encodePairedIds({'win2', '100.82.184.123', '10.0.0.2'}),
        '100.82.184.123');
  });

  test('MAC lookup prefers stored option then q2-device-macs', () {
    expect(
      macForPeer(
        peerId: '100.120.145.30',
        deviceMacs: '100.82.184.123=11:22:33:44:55:66,100.120.145.30=AA:BB:CC:DD:EE:FF',
      ),
      'AA:BB:CC:DD:EE:FF',
    );
    expect(
      macForPeer(
        peerId: '100.120.145.30',
        deviceMacs: '',
        storedMac: '00:11:22:33:44:55',
      ),
      '00:11:22:33:44:55',
    );
  });

  test('layout parser accepts Versioned canvas JSON and legacy strings', () {
    const raw = '''
{
  "version": 4,
  "writer": "local",
  "value": {
    "monitors": [
      {
        "id": {"device": "local", "local_index": 0},
        "origin_mm": [10.0, 20.0],
        "physical_mm": {"width": 597.0, "height": 336.0},
        "pixels": {"width": 2560, "height": 1440},
        "scale": 1.0,
        "override_physical_mm": null
      }
    ],
    "placements": {
      "100.120.145.30": {
        "Inside": {
          "host": "local",
          "mode": "Windowed",
          "window_mm": null
        }
      },
      "100.82.184.123": "Beside"
    },
    "links": [],
    "version": 4
  }
}
''';
    final doc = parseLayoutDoc(raw);
    expect(doc.version, 4);
    expect(doc.monitors, hasLength(1));
    expect(doc.monitors.first.xMm, 10);
    expect(doc.placements['100.120.145.30']!.kind, Q2PlacementKind.insideWindow);
    expect(doc.placements['100.82.184.123']!.kind, Q2PlacementKind.beside);
  });

  test('broken layout JSON returns an empty document instead of throwing', () {
    final doc = parseLayoutDoc('{not json');
    expect(doc.monitors, isEmpty);
    expect(doc.version, 0);
  });

  test('encoded layout uses Rust Placement serde shapes', () {
    final json = encodeLayoutDoc(
      version: 2,
      writer: 'local',
      monitors: [
        Q2Monitor(
          device: 'local',
          index: 0,
          xMm: 0,
          yMm: 0,
          widthMm: 500,
          heightMm: 300,
          widthPx: 1920,
          heightPx: 1080,
        ),
        Q2Monitor(
          device: '100.120.145.30',
          index: 0,
          xMm: 508,
          yMm: 0,
          widthMm: 500,
          heightMm: 300,
          widthPx: 1920,
          heightPx: 1080,
        ),
      ],
      placements: {
        'local': const Q2Placement(kind: Q2PlacementKind.beside),
        '100.120.145.30':
            const Q2Placement(kind: Q2PlacementKind.insideWindow),
      },
    );
    expect(json.contains('"Beside"'), isTrue);
    expect(json.contains('"Inside"'), isTrue);
    expect(json.contains('"Windowed"'), isTrue);
    expect(json.contains('"from_edge":"Right"'), isTrue);
  });

  test('Lent placement round-trips Rust serde borrower and monitor', () {
    const lent = Q2Placement(
      kind: Q2PlacementKind.lent,
      host: 'local',
      hostMonitorIndex: 1,
      monitorDevice: '100.82.184.123',
    );
    final encoded = lent.toCanvasJson() as Map;
    expect(encoded['Lent']['borrower'], 'local');
    expect(encoded['Lent']['monitor']['device'], '100.82.184.123');
    expect(encoded['Lent']['monitor']['local_index'], 1);

    final parsed = Q2Placement.parse(encoded);
    expect(parsed.kind, Q2PlacementKind.lent);
    expect(parsed.host, 'local');
    expect(parsed.monitorDevice, '100.82.184.123');
    expect(parsed.hostMonitorIndex, 1);
  });

  test('pairing and Tailscale helpers explain the next step', () {
    expect(pairingHint(name: 'Mac', paired: false), contains('pair this computer'));
    expect(pairingHint(name: 'Mac', paired: true), contains('Confirm Pair on Mac'));
    expect(
      tailscaleBannerText(
          'Tailscale is not running. Install it from https://tailscale.com/download and sign in to your personal tailnet.'),
      contains('tailscale.com/download'),
    );
    expect(
      tailscaleBannerText('Tailscale did not answer. Check that it is running.'),
      contains('did not answer'),
    );
  });
}
