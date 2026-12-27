import 'package:flutter/material.dart';
import 'package:orbtr_link/orbtr_link.dart';
import 'package:provider/provider.dart';

import '../../services/orbtr_service.dart';
import '../../services/phone_alerts_service.dart';
import '../../services/clipboard_share_service.dart';
import '../theme/app_theme.dart';
import 'pc_connect_screen.dart';
import 'tag_toolkit_screen.dart' show askText, snack, confirm;

/// Your devices: paired ones, and ones nearby to pair with.
class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final o = context.read<OrbtrService>();
    o.start().then((_) => o.scan());
  }

  static IconData iconFor(DeviceType t) => switch (t) {
        DeviceType.phone => Icons.smartphone_rounded,
        DeviceType.tablet => Icons.tablet_android_rounded,
        DeviceType.laptop => Icons.laptop_rounded,
        DeviceType.desktop => Icons.desktop_windows_rounded,
        DeviceType.unknown => Icons.devices_other_rounded,
      };

  Future<void> _pair(DeviceLink? link, DiscoveredDevice? seen, String name) async {
    if (_busy) return;
    setState(() => _busy = true);
    final o = context.read<OrbtrService>();
    var dialogOpen = false;
    try {
      final ok = await o.pairWith(
        link: link,
        seen: seen,
        onCode: (code) {
          dialogOpen = true;
          showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (ctx) => AlertDialog(
              backgroundColor: AppColors.surfaceHigh,
              title: Text('Pair with $name'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Check that it shows the same code, then accept there.',
                      style: TextStyle(color: AppColors.textSecondary)),
                  const SizedBox(height: 18),
                  Text('${code.substring(0, 3)} ${code.substring(3)}',
                      style: const TextStyle(
                          fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: 2)),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          );
        },
      );
      if (dialogOpen && mounted) Navigator.of(context, rootNavigator: true).pop();
      if (mounted) snack(context, ok ? 'Paired with $name' : '$name said no', ok: ok);
    } catch (e) {
      if (dialogOpen && mounted) Navigator.of(context, rootNavigator: true).pop();
      if (mounted) snack(context, 'Couldn\'t pair: $e', ok: false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _byAddress() async {
    final host = await askText(context, title: 'Connect by address', hint: 'Shown on your computer, like 192.168.1.20');
    if (host == null || !mounted) return;
    final parts = host.split(':');
    try {
      final link = await context.read<OrbtrService>().connectTo(parts.first,
          port: parts.length > 1 ? int.tryParse(parts[1]) ?? 1816 : 1816);
      if (link != null && !link.trusted && mounted) {
        await _pair(link, null, link.peer.name);
      }
    } catch (e) {
      if (mounted) snack(context, 'Couldn\'t reach $host', ok: false);
    }
  }

  Future<void> _unpair(TrustedPeer p) async {
    final ok = await confirm(context,
        title: 'Unpair ${p.name}?',
        body: 'Tags won\'t run actions on it until you pair again.',
        action: 'Unpair');
    if (ok && mounted) await context.read<OrbtrService>().unpair(p.id);
  }

  @override
  Widget build(BuildContext context) {
    final o = context.watch<OrbtrService>();
    final nearby = o.nearby;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        title: const Text('Devices', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
              tooltip: 'Look again',
              onPressed: o.scan,
              icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => o.scan(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
          children: [
            if (o.me != null)
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 14),
                child: GestureDetector(
                  onTap: () async {
                    final n = await askText(context, title: 'Name this phone', hint: o.me!.name);
                    if (n != null) await o.rename(n);
                  },
                  child: Text('This phone: ${o.me!.name}  ✎',
                      style: const TextStyle(color: AppColors.textTertiary, fontSize: 12.5)),
                ),
              ),
            const _Label('PAIRED'),
            if (o.paired.isEmpty)
              const _Hint('Nothing paired yet. Open ORBTR on your computer on the same Wi-Fi, '
                  'and it shows up under Nearby.'),
            for (final p in o.paired)
              _DeviceTile(
                icon: iconFor(p.type),
                name: p.name,
                status: o.isOnline(p.id) ? 'Connected' : 'Offline',
                online: o.isOnline(p.id),
                trailing: IconButton(
                  tooltip: 'Unpair',
                  onPressed: () => _unpair(p),
                  icon: const Icon(Icons.link_off_rounded, color: AppColors.textTertiary),
                ),
              ),
            const SizedBox(height: 18),
            const _Label('NEARBY'),
            if (nearby.isEmpty)
              const _Hint('Looking on your Wi-Fi… Both devices need ORBTR running on the same network.'),
            for (final d in nearby)
              _DeviceTile(
                icon: iconFor(d.type),
                name: d.name,
                status: 'Not paired',
                online: true,
                trailing: FilledButton(
                  onPressed: _busy ? null : () => _pair(d.link, d.seen, d.name),
                  style: FilledButton.styleFrom(
                      backgroundColor: AppColors.accentWhite, foregroundColor: Colors.black),
                  child: const Text('Pair'),
                ),
              ),
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: _byAddress,
              icon: const Icon(Icons.lan_rounded, size: 18),
              label: const Text('Connect by address'),
            ),
            const SizedBox(height: 18),
            const _Label('IN THE BACKGROUND'),
            Container(
              decoration: BoxDecoration(color: AppColors.surfaceElevated, borderRadius: BorderRadius.circular(16)),
              child: SwitchListTile(
                value: o.stayConnected,
                onChanged: (on) => o.setStayConnected(on),
                activeThumbColor: AppColors.accentWhite,
                title: const Text('Stay connected in the background',
                    style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
                subtitle: const Text(
                    'Tags, PLANR and your computer reach this phone with ORBTR closed. A quiet notification shows while it does.',
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
              ),
            ),
            const SizedBox(height: 18),
            const _Label('SHARED CLIPBOARD'),
            const _ClipboardSection(),
            const SizedBox(height: 18),
            const _Label('ON YOUR COMPUTER'),
            const _PhoneAlertsSection(),
            const SizedBox(height: 18),
            const _Label('CLASSIC PC COMPANION'),
            _DeviceTile(
              icon: Icons.qr_code_rounded,
              name: 'NFCC PC companion (Windows)',
              status: 'The older Windows app, paired by QR code',
              online: false,
              onTap: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => const PcConnectScreen())),
              trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.textTertiary),
            ),
          ],
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(text,
            style: const TextStyle(
                color: AppColors.textTertiary,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.1)),
      );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
        child: Text(text,
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 13, height: 1.45)),
      );
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({
    required this.icon,
    required this.name,
    required this.status,
    required this.online,
    this.trailing,
    this.onTap,
  });
  final IconData icon;
  final String name;
  final String status;
  final bool online;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Icon(icon, color: online ? AppColors.nfcGlow : AppColors.textTertiary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name,
                            style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w600)),
                        Text(status,
                            style: TextStyle(
                                color: online ? AppColors.success : AppColors.textTertiary,
                                fontSize: 12)),
                      ],
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          ),
        ),
      );
}

/// Calls and notifications from this phone, shown on paired computers.
class _PhoneAlertsSection extends StatefulWidget {
  const _PhoneAlertsSection();

  @override
  State<_PhoneAlertsSection> createState() => _PhoneAlertsSectionState();
}

class _PhoneAlertsSectionState extends State<_PhoneAlertsSection> with WidgetsBindingObserver {
  final _alerts = PhoneAlertsService();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _alerts.refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from Android's notification access screen.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _alerts.refresh();
  }

  Future<void> _turn(Future<void> Function(bool) set, bool on) async {
    await set(on);
    if (on && !_alerts.access && mounted) {
      final go = await confirm(context,
          title: 'Allow notification access',
          body: 'Android lets ORBTR see calls and notifications only with notification access. '
              'On the next screen, find ORBTR and turn it on. ORBTR only sends what you switch on here, '
              'and only to computers you paired.',
          action: 'Open settings');
      if (go) await _alerts.openAccess();
    }
  }

  Future<void> _pickApps() async {
    final apps = await _alerts.installedApps();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceElevated,
      builder: (_) => _AppPicker(apps: apps, alerts: _alerts),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _alerts,
      builder: (context, _) {
        final a = _alerts;
        const titleStyle = TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600);
        const subStyle = TextStyle(color: AppColors.textSecondary, fontSize: 12);
        return Container(
          decoration: BoxDecoration(color: AppColors.surfaceElevated, borderRadius: BorderRadius.circular(16)),
          child: Column(children: [
            SwitchListTile(
              value: a.calls,
              onChanged: (on) => _turn(a.setCalls, on),
              activeThumbColor: AppColors.accentWhite,
              title: const Text('Show calls on my computer', style: titleStyle),
              subtitle: const Text(
                  'When this phone rings, your computer shows who is calling with Answer, Decline and Mute. '
                  'The call itself stays on the phone or your earphones.',
                  style: subStyle),
            ),
            SwitchListTile(
              value: a.notifications,
              onChanged: (on) => _turn(a.setNotifications, on),
              activeThumbColor: AppColors.accentWhite,
              title: const Text('Show notifications on my computer', style: titleStyle),
              subtitle: Text(
                  a.apps.isEmpty
                      ? 'Only from apps you pick. None picked yet.'
                      : 'From ${a.apps.length} app${a.apps.length == 1 ? '' : 's'} you picked.',
                  style: subStyle),
            ),
            if (a.notifications)
              ListTile(
                onTap: _pickApps,
                leading: const Icon(Icons.apps_rounded, color: AppColors.textSecondary),
                title: const Text('Pick apps', style: titleStyle),
                trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.textTertiary),
              ),
            if ((a.calls || a.notifications) && !a.access)
              ListTile(
                onTap: a.openAccess,
                leading: const Icon(Icons.warning_amber_rounded, color: Colors.amber),
                title: const Text('Notification access is off', style: titleStyle),
                subtitle: const Text('Tap to turn it on for ORBTR. Nothing shows on your computer until then.',
                    style: subStyle),
              ),
          ]),
        );
      },
    );
  }
}

class _AppPicker extends StatefulWidget {
  const _AppPicker({required this.apps, required this.alerts});
  final List<PhoneApp> apps;
  final PhoneAlertsService alerts;

  @override
  State<_AppPicker> createState() => _AppPickerState();
}

class _AppPickerState extends State<_AppPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final shown = widget.apps.where((a) => q.isEmpty || a.name.toLowerCase().contains(q)).toList()
      ..sort((x, y) {
        final px = widget.alerts.apps.contains(x.package), py = widget.alerts.apps.contains(y.package);
        if (px != py) return px ? -1 : 1;
        return x.name.toLowerCase().compareTo(y.name.toLowerCase());
      });
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 18, 20, 4),
            child: Text('Which apps can show on your computer?',
                style: TextStyle(color: AppColors.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              onChanged: (v) => setState(() => _q = v),
              style: const TextStyle(color: AppColors.textPrimary),
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded), hintText: 'Search apps', isDense: true),
            ),
          ),
          Expanded(
            child: widget.apps.isEmpty
                ? const Center(
                    child: Text('No apps found', style: TextStyle(color: AppColors.textSecondary)))
                : ListView.builder(
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final app = shown[i];
                      return CheckboxListTile(
                        value: widget.alerts.apps.contains(app.package),
                        onChanged: (on) async {
                          await widget.alerts.setApp(app.package, on == true);
                          if (mounted) setState(() {});
                        },
                        title: Text(app.name, style: const TextStyle(color: AppColors.textPrimary)),
                        subtitle: Text(app.package,
                            style: const TextStyle(color: AppColors.textTertiary, fontSize: 11)),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}

/// Shared clipboard with paired devices.
class _ClipboardSection extends StatelessWidget {
  const _ClipboardSection();

  @override
  Widget build(BuildContext context) {
    final c = ClipboardShareService();
    const titleStyle = TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600);
    const subStyle = TextStyle(color: AppColors.textSecondary, fontSize: 12);
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => Container(
        decoration: BoxDecoration(color: AppColors.surfaceElevated, borderRadius: BorderRadius.circular(16)),
        child: Column(children: [
          SwitchListTile(
            value: c.on,
            onChanged: c.setOn,
            activeThumbColor: AppColors.accentWhite,
            title: const Text('Share clipboard with my devices', style: titleStyle),
            subtitle: const Text(
                'Text copied on a paired computer lands on this phone. To send from the phone, use '
                'the "Send clipboard" quick settings tile, Share → ORBTR, or the button below.',
                style: subStyle),
          ),
          if (c.on)
            ListTile(
              leading: const Icon(Icons.send_rounded, color: AppColors.textSecondary),
              title: const Text('Send clipboard now', style: titleStyle),
              onTap: () async {
                final n = await c.sendClipboard();
                if (!context.mounted) return;
                snack(context, n > 0 ? 'Sent to $n device${n == 1 ? '' : 's'}' : 'Nothing sent: copy something first, with a paired device online');
              },
            ),
        ]),
      ),
    );
  }
}
