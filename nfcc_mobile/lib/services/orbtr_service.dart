import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:orbtr_link/orbtr_link.dart';
import 'package:path_provider/path_provider.dart';

import '../models/action_item.dart';

/// This phone on the ORBTR network: finds your computers, pairs with them
/// (six-digit check on both screens) and sends them actions over an
/// encrypted link. See packages/orbtr_link.
class OrbtrService extends ChangeNotifier {
  static final OrbtrService _instance = OrbtrService._();
  factory OrbtrService() => _instance;
  OrbtrService._();

  OrbtrNode? _node;
  final _pairRequests = StreamController<PairRequest>.broadcast();
  List<TrustedPeer> _paired = [];
  Future<void>? _starting;

  bool get started => _node != null;
  DeviceIdentity? get me => _node?.identity;

  /// Asks from other devices to pair; the UI shows the code and asks.
  Stream<PairRequest> get pairRequests => _pairRequests.stream;

  List<TrustedPeer> get paired => List.unmodifiable(_paired);
  List<DeviceLink> get links => _node?.links ?? const [];
  List<DiscoveredDevice> get discovered => _node?.discovered ?? const [];

  bool isOnline(String id) => _node?.linkTo(id)?.isOpen ?? false;
  DeviceLink? linkTo(String id) => _node?.linkTo(id);

  /// Nearby devices that aren't paired yet (seen or linked).
  List<({String id, String name, DeviceType type, DeviceLink? link, DiscoveredDevice? seen})>
      get nearby {
    final pairedIds = {for (final p in _paired) p.id};
    final out = <String, ({String id, String name, DeviceType type, DeviceLink? link, DiscoveredDevice? seen})>{};
    for (final d in discovered) {
      if (pairedIds.contains(d.id)) continue;
      out[d.id] = (id: d.id, name: d.name, type: d.type, link: linkTo(d.id), seen: d);
    }
    for (final l in links) {
      if (l.trusted || pairedIds.contains(l.peer.id)) continue;
      out[l.peer.id] = (id: l.peer.id, name: l.peer.name, type: l.peer.type, link: l, seen: out[l.peer.id]?.seen);
    }
    return out.values.toList();
  }

  Future<void> start() => _starting ??= _start();

  // ── For other features (phone alerts) ─────────────────────────────────

  final _handlers = <String, PacketHandler>{};
  final _computerLinked = StreamController<DeviceLink>.broadcast();
  Set<String> _openComputers = {};

  final _nodeUsers = <void Function(OrbtrNode)>[];

  /// Calls [use] with the running node, now if there is one and again whenever
  /// it is made anew (after a rename).
  void onNode(void Function(OrbtrNode) use) {
    _nodeUsers.add(use);
    final n = _node;
    if (n != null) use(n);
  }

  /// Answers [type] packets from paired devices, now and after a restart.
  void handle(String type, PacketHandler handler) {
    _handlers[type] = handler;
    _node?.on(type, handler);
  }

  /// A paired computer just came online.
  Stream<DeviceLink> get computerLinked => _computerLinked.stream;

  List<DeviceLink> get openComputers => [
        for (final l in links)
          if (l.trusted && l.isOpen && l.peer.type != DeviceType.phone && l.peer.type != DeviceType.tablet) l
      ];

  /// Sends [p] to every paired computer that is online now.
  void sendToComputers(Packet p) {
    for (final l in openComputers) {
      try {
        l.send(p);
      } catch (e) {
        debugPrint('ORBTR: send ${p.type} failed: $e');
      }
    }
  }

  void _linksChanged() {
    final now = openComputers;
    for (final l in now) {
      if (!_openComputers.contains(l.peer.id)) _computerLinked.add(l);
    }
    _openComputers = {for (final l in now) l.peer.id};
  }

  // ── In the background ─────────────────────────────────────────────────

  static const _background = MethodChannel('com.nfccontrol/background');
  bool _stayConnected = true;

  /// "Stay connected in the background": a quiet notification while ORBTR
  /// keeps its link with the app closed. On by default; only runs while a
  /// computer is paired.
  bool get stayConnected => _stayConnected;

  Future<void> setStayConnected(bool on) async {
    _stayConnected = on;
    notifyListeners();
    await _call('setWanted', {'on': on});
    await _syncBackground();
  }

  Future<void> _syncBackground() async {
    if (_stayConnected && hasPairedComputer) {
      await _call('start');
    } else {
      await _call('stop');
    }
  }

  Future<Object?> _call(String method, [Map<String, Object?>? args]) async {
    try {
      return await _background.invokeMethod<Object?>(method, args);
    } on MissingPluginException {
      return null; // tests, web, desktop
    } catch (e) {
      debugPrint('ORBTR: background $method failed: $e');
      return null;
    }
  }

  Future<void> _start() async {
    try {
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/orbtr');
      final identity = await loadOrCreateIdentity(File('${dir.path}/identity.json'),
          name: 'Android phone', type: DeviceType.phone);
      final node = OrbtrNode(identity: identity, trust: FileTrustStore(File('${dir.path}/trust.json')));
      node.onPairRequest.listen(_pairRequests.add);
      node.onLinksChanged.listen((_) {
        _linksChanged();
        _refresh();
      });
      _handlers.forEach(node.on);
      for (final use in _nodeUsers) {
        use(node);
      }
      node.onDiscovered.listen((_) => notifyListeners());
      // Many phones drop Wi-Fi broadcasts unless an app asks for them.
      await _call('multicast', {'on': true});
      await node.start();
      _node = node;
      _stayConnected = (await _call('wanted')) != false;
      await _refresh();
      await node.reconnectKnown();
    } catch (e) {
      debugPrint('ORBTR: start failed: $e');
      _starting = null;
    }
  }

  Future<void> _refresh() async {
    final n = _node;
    if (n == null) return;
    _paired = await n.trust.all();
    notifyListeners();
    await _syncBackground();
  }

  Future<void> rename(String name) async {
    final n = _node;
    if (n == null || name.trim().isEmpty) return;
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/orbtr');
    final renamed = n.identity.rename(name.trim());
    await saveIdentity(File('${dir.path}/identity.json'), renamed);
    await n.stop();
    _node = null;
    _starting = null;
    await start();
  }

  void scan() => _node?.announce();

  /// Connects to a device and asks it to pair. [onCode] gets the six digits
  /// to show while the other screen asks the person to confirm.
  Future<bool> pairWith(
      {DeviceLink? link, DiscoveredDevice? seen, required void Function(String code) onCode}) async {
    final n = _node;
    if (n == null) return false;
    link ??= n.linkTo(seen!.id) ?? await n.connect(seen.address, seen.port);
    onCode(n.codeFor(link));
    final ok = await n.pair(link);
    await _refresh();
    return ok;
  }

  /// For networks that block discovery: dial an address shown on the PC.
  Future<DeviceLink?> connectTo(String host, {int port = 1816}) async {
    final n = _node;
    if (n == null) return null;
    final addr = (await InternetAddress.lookup(host)).first;
    final l = await n.connect(addr, port);
    notifyListeners();
    return l;
  }

  Future<void> unpair(String id) async {
    await _node?.unpair(id);
    await _refresh();
  }

  /// True when a paired computer exists, even if it's offline now.
  bool get hasPairedComputer => _paired.any((p) => p.type != DeviceType.phone && p.type != DeviceType.tablet);

  /// Waits up to [timeout] for a paired computer to be online.
  Future<DeviceLink?> ensureLinked({Duration timeout = const Duration(seconds: 4)}) async {
    await start();
    final n = _node;
    if (n == null) return null;
    DeviceLink? pick() {
      for (final l in n.links) {
        if (l.trusted && l.isOpen && l.peer.type != DeviceType.phone) return l;
      }
      return null;
    }

    final now = pick();
    if (now != null) return now;
    await n.reconnectKnown();
    n.announce();
    final c = Completer<DeviceLink?>();
    late final StreamSubscription sub;
    sub = n.onLinksChanged.listen((_) {
      final l = pick();
      if (l != null && !c.isCompleted) c.complete(l);
    });
    final l = await c.future.timeout(timeout, onTimeout: () => pick());
    await sub.cancel();
    return l;
  }

  /// Runs a PC action on the paired computer. Null when none is reachable.
  Future<({bool ok, String? error})?> runAction(ActionItem action) async {
    if (!hasPairedComputer) return null;
    final link = await ensureLinked();
    if (link == null) return (ok: false, error: 'Your computer is offline');
    try {
      final r = await link.request(Packet(PacketType.actionRun,
          {'action': action.actionType, 'params': action.params}));
      return (ok: r.body['ok'] == true, error: r.body['error'] as String?);
    } catch (e) {
      return (ok: false, error: '$e');
    }
  }
}
