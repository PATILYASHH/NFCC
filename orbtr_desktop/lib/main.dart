import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:orbtr_link/orbtr_link.dart';
import 'package:path_provider/path_provider.dart';

import 'actions.dart';
import 'clipboard_share.dart';
import 'phone_alerts.dart';
import 'system_notifier.dart';

/// ORBTR for Windows, macOS and Linux: pairs with your phone and runs what
/// its tags and PLANR ask for.
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const OrbtrDesktopApp());
}

const _bg = Color(0xFF05060A);
const _surface = Color(0xFF12141B);
const _border = Color(0xFF1E1E1E);
const _glow = Color(0xFF00B0FF);
const _muted = Color(0xFF9CA3AF);
const _faint = Color(0xFF4B5563);

class OrbtrDesktopApp extends StatelessWidget {
  const OrbtrDesktopApp({super.key, this.home});
  final Widget? home;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'ORBTR',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: _bg,
          colorScheme: const ColorScheme.dark(primary: _glow, surface: _surface),
          useMaterial3: true,
        ),
        home: home ?? const HomePage(),
      );
}

/// One line of the activity list.
class _Event {
  _Event(this.text, {this.ok = true}) : at = DateTime.now();
  final String text;
  final bool ok;
  final DateTime at;
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, this.node, this.alerts, this.clipboard});

  /// Injected in tests; otherwise made from the saved identity.
  final OrbtrNode? node;

  /// Injected in tests; otherwise shown as the computer's own notifications too.
  final PhoneAlerts? alerts;

  /// Injected in tests; otherwise the system clipboard.
  final DesktopClipboard? clipboard;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  OrbtrNode? _node;
  List<TrustedPeer> _paired = [];
  final _events = <_Event>[];
  final _actions = DesktopActions();
  bool _allowActions = true;
  List<String> _ips = [];
  String? _error;
  late final PhoneAlerts _alerts = widget.alerts ?? PhoneAlerts();
  DesktopClipboard? _clipboard;

  @override
  void initState() {
    super.initState();
    _alerts.addListener(_changed);
    _start();
  }

  @override
  void dispose() {
    _clipboard?.dispose();
    _alerts.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// From the computer's own notification: a button, or the notification itself.
  Future<void> _fromSystem(String alertId, String? action) async {
    final a = _alerts.byId(alertId);
    if (a == null || action == null) return;
    if (action == 'mute') return _mute(a);
    final b = action == 'answer' ? a.answer : action == 'decline' ? a.decline : null;
    if (b != null) await _press(a, b);
  }

  Future<void> _press(PhoneAlert a, AlertAction b) async {
    final error = await _alerts.press(a, b);
    _log(error == null ? '${a.title.isEmpty ? a.appName : a.title}: ${b.title}' : '${b.title}: $error', ok: error == null);
  }

  Future<void> _mute(PhoneAlert a) async {
    final error = await _alerts.mute(a);
    _log(error == null ? 'Muted the call on ${a.deviceName}' : 'Mute: $error', ok: error == null);
  }

  Future<void> _start() async {
    try {
      var node = widget.node;
      var clipboard = widget.clipboard;
      if (node == null) {
        final dir = Directory('${(await getApplicationSupportDirectory()).path}/orbtr');
        clipboard ??= DesktopClipboard(settings: File('${dir.path}/settings.json'));
        final identity = await loadOrCreateIdentity(File('${dir.path}/identity.json'),
            name: Platform.localHostname, type: DeviceType.desktop);
        node = OrbtrNode(identity: identity, trust: FileTrustStore(File('${dir.path}/trust.json')));
        await node.start();
      }
      node.onLinksChanged.listen((_) => _refresh());
      node.onDiscovered.listen((_) => _refresh());
      node.onPairRequest.listen(_onPairRequest);
      node.on(PacketType.actionRun, _onAction);
      node.on(PacketType.capabilities,
          (_, _) => Packet(PacketType.capabilities, {'actions': DesktopActions.supported}));
      node.on(PacketType.shareUrl, (link, p) async {
        final r = await _actions.run('openUrl', {'url': p.body['url']});
        _log('${link.peer.name} sent a link', ok: r.ok);
        return Packet(PacketType.actionResult, r.toJson());
      });
      _alerts.attach(node);
      clipboard ??= DesktopClipboard();
      clipboard.sync.received.listen((c) => _log('Clipboard from ${c.from}'));
      await clipboard.attach(node);
      _clipboard = clipboard;
      if (widget.alerts == null && LocalSystemNotifier.supported) {
        final system = LocalSystemNotifier((id, action) => _fromSystem(id, action));
        await system.init();
        _alerts.notifier = system;
      }
      _node = node;
      _ips = [
        for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4))
          for (final a in i.addresses)
            if (!a.isLoopback) a.address
      ];
      await _refresh();
      await node.reconnectKnown();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _refresh() async {
    final n = _node;
    if (n == null || !mounted) return;
    final p = await n.trust.all();
    if (mounted) setState(() => _paired = p);
  }

  void _log(String text, {bool ok = true}) {
    if (!mounted) return;
    setState(() {
      _events.insert(0, _Event(text, ok: ok));
      if (_events.length > 50) _events.removeLast();
    });
  }

  Future<Packet> _onAction(DeviceLink link, Packet p) async {
    final action = (p.body['action'] ?? '').toString();
    final params = p.body['params'] is Map<String, dynamic>
        ? p.body['params'] as Map<String, dynamic>
        : <String, dynamic>{};
    if (!_allowActions) {
      _log('Blocked $action from ${link.peer.name} (actions are off)', ok: false);
      return Packet(PacketType.actionResult,
          {'ok': false, 'error': 'Actions are turned off on this computer'});
    }
    final r = await _actions.run(action, params);
    _log('${link.peer.name}: $action${r.ok ? '' : ' — ${r.error}'}', ok: r.ok);
    return Packet(PacketType.actionResult, r.toJson());
  }

  Future<void> _onPairRequest(PairRequest r) async {
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text('Pair with ${r.peer.name}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Only accept if your phone shows this same code.',
                style: TextStyle(color: _muted)),
            const SizedBox(height: 16),
            _Code(r.code),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Reject')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Accept')),
        ],
      ),
    );
    if (ok == true) {
      await r.accept();
      _log('Paired with ${r.peer.name}');
    } else {
      await r.reject();
    }
    await _refresh();
  }

  Future<void> _pair(DiscoveredDevice seen) async {
    final n = _node!;
    var open = false;
    try {
      final link = n.linkTo(seen.id) ?? await n.connect(seen.address, seen.port);
      if (!mounted) return;
      final code = n.codeFor(link);
      open = true;
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AlertDialog(
          title: Text('Pair with ${seen.name}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Check that your phone shows this code, then accept there.',
                style: TextStyle(color: _muted)),
            const SizedBox(height: 16),
            _Code(code),
          ]),
        ),
      );
      final ok = await n.pair(link);
      if (open && mounted) Navigator.of(context, rootNavigator: true).pop();
      _log(ok ? 'Paired with ${seen.name}' : '${seen.name} said no', ok: ok);
    } catch (e) {
      if (open && mounted) Navigator.of(context, rootNavigator: true).pop();
      _log('Couldn\'t pair with ${seen.name}: $e', ok: false);
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final n = _node;
    final pairedIds = {for (final p in _paired) p.id};
    final nearby = n == null
        ? const <DiscoveredDevice>[]
        : n.discovered.where((d) => !pairedIds.contains(d.id)).toList();
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: n == null
              ? Center(child: Text(_error ?? 'Starting…', style: const TextStyle(color: _muted)))
              : ListView(
                  children: [
                    Row(children: [
                      const Text('ORBTR',
                          style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: _glow)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(n.identity.name, style: const TextStyle(color: _muted, fontSize: 14)),
                      ),
                      const Text('Actions from phones', style: TextStyle(color: _muted, fontSize: 13)),
                      Switch(value: _allowActions, onChanged: (v) => setState(() => _allowActions = v)),
                    ]),
                    Row(children: [
                      const Expanded(
                        child: Text(
                          'Shared clipboard: text you copy here goes to your paired devices, and theirs comes here.',
                          style: TextStyle(color: _faint, fontSize: 12.5),
                        ),
                      ),
                      const Text('Shared clipboard', style: TextStyle(color: _muted, fontSize: 13)),
                      Switch(
                        value: _clipboard?.on ?? false,
                        onChanged: _clipboard == null
                            ? null
                            : (v) async {
                                await _clipboard!.setOn(v);
                                if (mounted) setState(() {});
                              },
                      ),
                    ]),
                    const SizedBox(height: 4),
                    Text(
                      'Address for "Connect by address": '
                      '${_ips.isEmpty ? '—' : _ips.map((ip) => '$ip:${n.tcpPort}').join(', ')}',
                      style: const TextStyle(color: _faint, fontSize: 12.5),
                    ),
                    const SizedBox(height: 24),
                    if (_alerts.items.isNotEmpty) ...[
                      const _Label('FROM YOUR PHONE'),
                      for (final a in _alerts.items)
                        _AlertCard(
                          alert: a,
                          onPress: (b) => _press(a, b),
                          onMute: () => _mute(a),
                          onHide: () => _alerts.remove(a.id),
                        ),
                      const SizedBox(height: 20),
                    ],
                    const _Label('PAIRED'),
                    if (_paired.isEmpty)
                      const _Hint('Nothing paired yet. Open ORBTR on your phone on the same Wi-Fi.'),
                    for (final p in _paired)
                      _Tile(
                        icon: Icons.smartphone_rounded,
                        title: p.name,
                        subtitle: n.linkTo(p.id)?.isOpen == true ? 'Connected' : 'Offline',
                        online: n.linkTo(p.id)?.isOpen == true,
                        trailing: TextButton(
                          onPressed: () async {
                            await n.unpair(p.id);
                            await _refresh();
                          },
                          child: const Text('Unpair'),
                        ),
                      ),
                    const SizedBox(height: 20),
                    const _Label('NEARBY'),
                    if (nearby.isEmpty) const _Hint('Looking on your network…'),
                    for (final d in nearby)
                      _Tile(
                        icon: Icons.smartphone_rounded,
                        title: d.name,
                        subtitle: 'Not paired · ${d.address.address}',
                        online: true,
                        trailing: FilledButton(onPressed: () => _pair(d), child: const Text('Pair')),
                      ),
                    const SizedBox(height: 20),
                    const _Label('ACTIVITY'),
                    if (_events.isEmpty)
                      const _Hint('Actions your phone runs here show up in this list.'),
                    for (final e in _events)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(children: [
                          Icon(e.ok ? Icons.check_circle_rounded : Icons.error_rounded,
                              size: 16, color: e.ok ? Colors.greenAccent : Colors.redAccent),
                          const SizedBox(width: 8),
                          Text(
                              '${e.at.hour.toString().padLeft(2, '0')}:'
                              '${e.at.minute.toString().padLeft(2, '0')}  ',
                              style: const TextStyle(color: _faint, fontSize: 12.5)),
                          Expanded(child: Text(e.text, style: const TextStyle(fontSize: 13))),
                        ]),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _Code extends StatelessWidget {
  const _Code(this.code);
  final String code;
  @override
  Widget build(BuildContext context) => Text('${code.substring(0, 3)} ${code.substring(3)}',
      style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w800, letterSpacing: 2));
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text,
            style: const TextStyle(
                color: _faint, fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 1.1)),
      );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(text, style: const TextStyle(color: _muted)));
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.online,
    this.trailing,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final bool online;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        decoration: BoxDecoration(
          color: _surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _border),
        ),
        child: Row(children: [
          Icon(icon, color: online ? _glow : _faint),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              Text(subtitle, style: TextStyle(fontSize: 12, color: online ? Colors.greenAccent : _faint)),
            ]),
          ),
          ?trailing,
        ]),
      );
}

/// A call ringing on the phone, or one of its notifications.
class _AlertCard extends StatelessWidget {
  const _AlertCard({required this.alert, required this.onPress, required this.onMute, required this.onHide});
  final PhoneAlert alert;
  final void Function(AlertAction) onPress;
  final VoidCallback onMute;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
    final a = alert;
    final time = '${a.at.hour.toString().padLeft(2, '0')}:${a.at.minute.toString().padLeft(2, '0')}';
    final title = a.call ? 'Call from ${a.title.isEmpty ? 'unknown' : a.title}' : (a.title.isEmpty ? a.appName : a.title);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: a.call ? Colors.greenAccent : _border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(a.call ? Icons.call_rounded : Icons.notifications_rounded,
              size: 18, color: a.call ? Colors.greenAccent : _glow),
          const SizedBox(width: 8),
          Expanded(
            child: Text('${a.appName} · ${a.deviceName} · $time',
                style: const TextStyle(color: _faint, fontSize: 12)),
          ),
          IconButton(
            tooltip: 'Hide here',
            onPressed: onHide,
            icon: const Icon(Icons.close_rounded, size: 18, color: _faint),
          ),
        ]),
        Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        if (!a.call && a.text.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(a.text, style: const TextStyle(color: _muted, fontSize: 13)),
          ),
        if (a.call || a.actions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(spacing: 8, runSpacing: 6, children: [
              if (a.call && a.answer != null)
                FilledButton.icon(
                  onPressed: () => onPress(a.answer!),
                  style: FilledButton.styleFrom(backgroundColor: Colors.green),
                  icon: const Icon(Icons.call_rounded, size: 18),
                  label: Text(a.answer!.title.isEmpty ? 'Answer' : a.answer!.title),
                ),
              if (a.call && a.decline != null)
                FilledButton.icon(
                  onPressed: () => onPress(a.decline!),
                  style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
                  icon: const Icon(Icons.call_end_rounded, size: 18),
                  label: Text(a.decline!.title.isEmpty ? 'Decline' : a.decline!.title),
                ),
              if (a.call)
                OutlinedButton.icon(
                  onPressed: onMute,
                  icon: const Icon(Icons.volume_off_rounded, size: 18),
                  label: const Text('Mute'),
                ),
              if (!a.call)
                for (final b in a.actions)
                  OutlinedButton(onPressed: () => onPress(b), child: Text(b.title)),
            ]),
          ),
      ]),
    );
  }
}
