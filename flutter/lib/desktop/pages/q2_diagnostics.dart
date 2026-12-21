import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/q2/q2_models.dart';
import 'package:flutter_hbb/desktop/q2/q2_theme.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:url_launcher/url_launcher_string.dart';

/// In-app Diagnostics view. Values come from live config keys; nothing is invented.

class Q2DiagnosticsView extends StatefulWidget {
  const Q2DiagnosticsView({Key? key}) : super(key: key);

  @override
  State<Q2DiagnosticsView> createState() => _Q2DiagnosticsViewState();
}

class _Q2DiagnosticsViewState extends State<Q2DiagnosticsView> {
  String _opt(String key) {
    try {
      return bind.mainGetOptionSync(key: key);
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final netError = _opt('q2-net-error');
    final paired = parsePairedIds(_opt('q2-paired'));
    final layout = parseLayoutDoc(_opt('q2-layout-doc'));
    final placement = _opt('q2-placement-default');
    final lanFallback = _opt('q2-allow-lan-fallback') == 'Y';
    final logPath = _opt('q2-log-path');
    final peers = gFFI.lanPeersModel.peers;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
      children: [
        _section(context, 'Network', [
          _row(context, 'Transport', 'Tailscale direct IP, port 21118'),
          _row(context, 'Encryption', 'Tailscale WireGuard on 100.64.0.0/10'),
          _row(
            context,
            'LAN fallback',
            lanFallback ? 'Enabled — unencrypted' : 'Off',
            color: lanFallback ? Q2Theme.unpaired : Q2Theme.online,
          ),
          _row(
            context,
            'Tailscale',
            netError.isEmpty ? 'Running' : netError,
            color: netError.isEmpty ? Q2Theme.online : Q2Theme.danger,
          ),
        ]),
        _section(context, 'Computers', [
          _row(context, 'Paired', paired.isEmpty ? 'None' : paired.join(', ')),
          if (peers.isEmpty)
            _row(context, 'Discovered', 'No Tailscale peers listed yet')
          else
            ...peers.map((p) => _row(
                  context,
                  displayNameSafe(p.hostname, p.alias, p.id),
                  '${p.id} · ${p.online ? 'online' : 'asleep'} · ${paired.contains(p.id) ? 'paired' : 'unpaired'}',
                  color: p.online ? Q2Theme.online : Q2Theme.asleep,
                )),
        ]),
        _section(context, 'Layout', [
          _row(context, 'Document version',
              layout.version == 0 ? 'Not saved yet' : 'v${layout.version}'),
          _row(context, 'Writer', layout.writer),
          _row(context, 'Monitors in document', '${layout.monitors.length}'),
          _row(context, 'Default placement',
              placement.isEmpty ? 'beside' : placement),
        ]),
        _section(context, 'Input latency', [
          _row(context, 'Budget', 'Under 10 ms on the home network'),
          _row(
            context,
            'This session',
            'Not measured in the UI. Use a physical Beside crossing test.',
            color: Q2Theme.secondary(context),
          ),
        ]),
        _section(context, 'Virtual display', [
          _row(
            context,
            'Provider',
            Platform.isWindows
                ? 'Windows Virtual-Display-Driver'
                : Platform.isMacOS
                    ? 'macOS CGVirtualDisplay'
                    : 'Unavailable on this OS',
          ),
        ]),
        _section(context, 'Logs', [
          SelectableText(
            logPath.isEmpty ? 'Log path is not set yet.' : logPath,
            style: TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                color: Q2Theme.secondary(context)),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              Q2ActionButton(
                label: 'Open log folder',
                icon: Icons.folder_open,
                onPressed: logPath.isEmpty
                    ? null
                    : () async {
                        final folder = File(logPath).parent.path;
                        try {
                          if (Platform.isWindows) {
                            await Process.run('explorer.exe', [folder]);
                          } else if (Platform.isMacOS) {
                            await Process.run('open', [folder]);
                          } else {
                            await launchUrlString('file://$folder');
                          }
                        } catch (e) {
                          BotToast.showText(text: 'Could not open the log folder');
                        }
                      },
              ),
              Q2ActionButton(
                label: 'Copy path',
                icon: Icons.copy,
                onPressed: logPath.isEmpty
                    ? null
                    : () {
                        Clipboard.setData(ClipboardData(text: logPath));
                        BotToast.showText(text: 'Log path copied');
                      },
              ),
            ],
          ),
        ]),
      ],
    );
  }

  String displayNameSafe(String hostname, String alias, String id) {
    return displayNameFor(id: id, hostname: hostname, alias: alias);
  }

  Widget _section(BuildContext context, String title, List<Widget> children) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: Q2Theme.panel(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Q2Theme.text(context))),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _row(BuildContext context, String label, String value, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 160,
            child: Text(label,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Q2Theme.secondary(context))),
          ),
          Expanded(
            child: Text(value,
                style: TextStyle(
                    fontSize: 13, color: color ?? Q2Theme.text(context))),
          ),
        ],
      ),
    );
  }
}
