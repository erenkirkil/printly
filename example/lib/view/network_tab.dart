// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../viewmodel/network_view_model.dart';
import '../viewmodel/settings_view_model.dart';
import 'widgets/network_connect_card.dart';

/// Everything a network (Ethernet/Wi-Fi) printer needs in one screen: the
/// address, LAN discovery on TCP port 9100, the connection, and the prints
/// used to qualify a new device.
class NetworkTab extends StatefulWidget {
  const NetworkTab({required this.vm, required this.settings, super.key});

  final NetworkViewModel vm;
  final SettingsViewModel settings;

  @override
  State<NetworkTab> createState() => _NetworkTabState();
}

class _NetworkTabState extends State<NetworkTab> {
  late Listenable _merged;

  @override
  void initState() {
    super.initState();
    _merged = Listenable.merge(<Listenable>[widget.vm, widget.settings]);
  }

  @override
  void didUpdateWidget(NetworkTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.vm != widget.vm || oldWidget.settings != widget.settings) {
      _merged = Listenable.merge(<Listenable>[widget.vm, widget.settings]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final NetworkViewModel vm = widget.vm;
    final SettingsViewModel settings = widget.settings;
    return ListenableBuilder(
      listenable: _merged,
      builder: (BuildContext context, _) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            NetworkConnectCard(vm: vm),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: vm.ticketMode,
              onChanged: (bool v) => vm.ticketMode = v,
              title: const Text('Ticket mode (notched stock)'),
              subtitle: const Text(
                'Cuts each job on the ticket notch with Custom\'s ESC i. Leave '
                'off for continuous roll paper.',
              ),
            ),
            if (vm.ticketMode) ...<Widget>[
              Text(
                'The printer aligns loaded stock by itself. Use "Align '
                'ticket" only when the paper is left mid-ticket (a print with '
                'ticket mode off, or the FEED key) — on aligned paper it '
                'feeds one blank ticket.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton.icon(
                  onPressed: vm.canPrint ? vm.alignTicket : null,
                  icon: const Icon(Icons.vertical_align_top),
                  label: const Text('Align ticket'),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Text('Test prints', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Paper width comes from the Settings tab '
              '(${settings.paperWidth.dots} dots). Turkish here goes through '
              'the raster path (GS v 0); the code-page (CP857) variant of the '
              'same receipt is on the Print tab.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: <Widget>[
                FilledButton.tonalIcon(
                  onPressed: vm.canPrint ? vm.printTextTest : null,
                  icon: const Icon(Icons.text_fields),
                  label: const Text('Text + layout'),
                ),
                FilledButton.tonalIcon(
                  onPressed: vm.canPrint ? vm.printTurkishRaster : null,
                  icon: const Icon(Icons.translate),
                  label: const Text('Turkish (raster)'),
                ),
                FilledButton.tonalIcon(
                  onPressed: vm.canPrint ? vm.printQrTest : null,
                  icon: const Icon(Icons.qr_code_2),
                  label: const Text('QR'),
                ),
                FilledButton.tonalIcon(
                  onPressed: vm.canPrint ? vm.printCutTest : null,
                  icon: const Icon(Icons.content_cut),
                  label: const Text('Cut'),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Setup notes', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 8),
                    Text(
                      'The printer must be reachable from this device on the '
                      'same LAN. "Scan LAN" sweeps the local /24 subnet on '
                      'TCP port 9100 with a zero-write handshake (~1.2 s). If '
                      'a saved DHCP IP goes stale after moving the printer or '
                      'rebooting the router, a failed "Connect" re-scans the '
                      'LAN and lists what answered under "Discovered" — pick '
                      'one only after checking it is this counter\'s printer '
                      '(its self-test page shows the IP).',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Android needs android.permission.INTERNET in the app '
                      'manifest. iOS needs NSLocalNetworkUsageDescription in '
                      'Info.plist — without it the local-network prompt never '
                      'appears and the connect fails. Both are declared in '
                      'this example.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
