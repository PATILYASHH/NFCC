import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'identity.dart';
import 'packet.dart';
import 'trust.dart';

/// Protocol version spoken by this build.
const orbtrProtocolVersion = 1;

/// Who is on the other end of a link, as their hello and certificate say.
class PeerInfo {
  const PeerInfo({
    required this.id,
    required this.name,
    required this.type,
    required this.fingerprint,
    required this.certPem,
    required this.address,
    required this.port,
    this.protocol = orbtrProtocolVersion,
  });

  final String id;
  final String name;
  final DeviceType type;
  final String fingerprint;
  final String certPem;
  final InternetAddress address;

  /// The peer's own listening port (not this socket's remote port).
  final int port;
  final int protocol;
}

/// Something ORBTR found on the network but isn't connected to.
class DiscoveredDevice {
  const DiscoveredDevice(this.id, this.name, this.type, this.address, this.port);
  final String id;
  final String name;
  final DeviceType type;
  final InternetAddress address;
  final int port;
}

/// A peer asking to pair. Show [code] and ask the person to check that the
/// other screen shows the same six digits before they [accept].
class PairRequest {
  PairRequest._(this.link, this.code, this._answer);
  final DeviceLink link;
  final String code;
  final Future<void> Function(bool) _answer;
  bool _answered = false;

  PeerInfo get peer => link.peer;

  Future<void> accept() => _reply(true);
  Future<void> reject() => _reply(false);

  Future<void> _reply(bool yes) async {
    if (_answered) return;
    _answered = true;
    await _answer(yes);
  }
}

typedef PacketHandler = FutureOr<Packet?> Function(DeviceLink link, Packet packet);

/// One live, encrypted connection to a peer.
class DeviceLink {
  DeviceLink._(this._node, this._socket, this.peer, this.trusted);

  final OrbtrNode _node;
  final Socket _socket;
  final PeerInfo peer;

  /// True once the peer is paired with us and its certificate matches.
  bool trusted;

  final _pending = <String, Completer<Packet>>{};
  final _closed = Completer<void>();
  int _seq = 0;

  Future<void> get done => _closed.future;
  bool get isOpen => !_closed.isCompleted;

  void send(Packet p) {
    if (!isOpen) return;
    _socket.write('${p.encode()}\n');
  }

  /// Sends [p] with a fresh id and waits for the packet that answers it.
  Future<Packet> request(Packet p, {Duration timeout = const Duration(seconds: 15)}) {
    final id = '${_node.identity.id.substring(0, 6)}-${++_seq}';
    final c = Completer<Packet>();
    _pending[id] = c;
    send(Packet(p.type, p.body, id));
    return c.future.timeout(timeout, onTimeout: () {
      _pending.remove(id);
      throw TimeoutException('No answer from ${peer.name}', timeout);
    });
  }

  Future<void> close() async {
    if (!isOpen) return;
    try {
      await _socket.close();
    } catch (_) {}
    _socket.destroy();
    _finish();
  }

  void _finish() {
    if (_closed.isCompleted) return;
    _closed.complete();
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(StateError('Link to ${peer.name} closed'));
    }
    _pending.clear();
    _node._linkClosed(this);
  }

  void _onPacket(Packet p) {
    if (p.re != null) {
      final c = _pending.remove(p.re);
      if (c != null && !c.isCompleted) {
        c.complete(p);
        return;
      }
    }
    _node._dispatch(this, p);
  }
}

/// This device on the network: listens, announces itself, connects to
/// peers, pairs with them and routes packets to handlers.
///
/// Design follows KDE Connect (UDP announce, TLS, six-digit pairing,
/// typed packets), with its own code and ports so both can run side by side.
class OrbtrNode {
  OrbtrNode({
    required this.identity,
    required this.trust,
    this.udpPort = 1816,
    this.firstTcpPort = 1816,
    this.lastTcpPort = 1864,
    this.announceTargets = const [],
    this.handshakeTimeout = const Duration(seconds: 10),
  });

  final DeviceIdentity identity;
  final TrustStore trust;
  final int udpPort;
  final int firstTcpPort;
  final int lastTcpPort;

  /// Extra addresses to announce to besides the broadcast address, for
  /// networks that drop broadcasts (and for tests).
  final List<InternetAddress> announceTargets;
  final Duration handshakeTimeout;

  SecureServerSocket? _server;
  RawDatagramSocket? _udp;
  Timer? _announceTimer;

  final _links = <String, DeviceLink>{};
  final _connecting = <String>{};
  final _handlers = <String, PacketHandler>{};
  final _discovered = <String, DiscoveredDevice>{};

  final _linksCtrl = StreamController<List<DeviceLink>>.broadcast();
  final _pairCtrl = StreamController<PairRequest>.broadcast();
  final _discoveredCtrl = StreamController<List<DiscoveredDevice>>.broadcast();

  /// The port this node listens on, once [start]ed.
  int? get tcpPort => _server?.port;

  /// Live links, paired or not.
  List<DeviceLink> get links => List.unmodifiable(_links.values);

  /// Peers seen on the network, including ones already linked.
  List<DiscoveredDevice> get discovered => List.unmodifiable(_discovered.values);

  Stream<List<DeviceLink>> get onLinksChanged => _linksCtrl.stream;
  Stream<PairRequest> get onPairRequest => _pairCtrl.stream;
  Stream<List<DiscoveredDevice>> get onDiscovered => _discoveredCtrl.stream;

  DeviceLink? linkTo(String deviceId) => _links[deviceId];

  /// Handles packets of [type] from paired peers. A returned packet is sent
  /// back as the answer.
  void on(String type, PacketHandler handler) => _handlers[type] = handler;

  Future<void> start({InternetAddress? bindTcp, bool listenUdp = true}) async {
    final ctx = identity.securityContext();
    for (var port = firstTcpPort; port <= lastTcpPort; port++) {
      try {
        _server = await SecureServerSocket.bind(
            bindTcp ?? InternetAddress.anyIPv4, port, ctx);
        break;
      } on SocketException {
        if (port == lastTcpPort) rethrow;
      }
    }
    _server!.listen(_accept, onError: (_) {});
    if (listenUdp) {
      try {
        _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, udpPort,
            reuseAddress: true);
        _udp!.broadcastEnabled = true;
        _udp!.listen(_onDatagram);
      } on SocketException {
        // Another app holds the port: we can still connect to peers we know
        // and announce from an ephemeral port.
        _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        _udp!.broadcastEnabled = true;
        _udp!.listen(_onDatagram);
      }
    }
    _announceTimer = Timer.periodic(const Duration(seconds: 30), (_) => announce());
    announce();
  }

  Future<void> stop() async {
    _announceTimer?.cancel();
    _udp?.close();
    await _server?.close();
    for (final l in List.of(_links.values)) {
      await l.close();
    }
  }

  // ── Discovery ──────────────────────────────────────────────────────────

  Map<String, dynamic> get _identityBody => {
        'id': identity.id,
        'name': identity.name,
        'type': identity.type.name,
        'protocol': orbtrProtocolVersion,
        'tcpPort': tcpPort,
      };

  /// Tells the network this device is here.
  void announce() {
    final udp = _udp;
    if (udp == null || tcpPort == null) return;
    final data = utf8.encode(Packet('orbtr.identity', _identityBody).encode());
    for (final to in [InternetAddress('255.255.255.255'), ...announceTargets]) {
      try {
        udp.send(data, to, udpPort);
      } catch (_) {}
    }
  }

  void _onDatagram(RawSocketEvent e) {
    if (e != RawSocketEvent.read) return;
    final d = _udp?.receive();
    if (d == null || d.data.length > 4096) return;
    Packet p;
    try {
      p = Packet.decode(utf8.decode(d.data));
    } catch (_) {
      return;
    }
    if (p.type != 'orbtr.identity') return;
    final id = p.body['id'];
    final port = p.body['tcpPort'];
    if (id is! String || id == identity.id || port is! int) return;
    final dev = DiscoveredDevice(
      id,
      (p.body['name'] as String?) ?? 'Device',
      DeviceType.values.asNameMap()[p.body['type']] ?? DeviceType.unknown,
      d.address,
      port,
    );
    final isNew = !_discovered.containsKey(id);
    _discovered[id] = dev;
    if (isNew) _discoveredCtrl.add(discovered);
    if (_links.containsKey(id)) return;
    // The smaller id dials, so two devices don't open two links. The other
    // one answers with its own identity so the dialer hears about it.
    if (identity.id.compareTo(id) < 0) {
      unawaited(connect(d.address, port).then((_) {}, onError: (_) {}));
    } else {
      try {
        _udp?.send(utf8.encode(Packet('orbtr.identity', _identityBody).encode()),
            d.address, udpPort);
      } catch (_) {}
    }
  }

  // ── Connecting ─────────────────────────────────────────────────────────

  /// Dials a peer at [address]:[port] (from discovery, or typed in).
  Future<DeviceLink> connect(InternetAddress address, int port) async {
    final key = '${address.address}:$port';
    if (!_connecting.add(key)) {
      throw StateError('Already connecting to $key');
    }
    try {
      String? serverFp;
      String? serverPem;
      final socket = await SecureSocket.connect(address, port,
          context: identity.securityContext(),
          timeout: handshakeTimeout, onBadCertificate: (cert) {
        // Self-signed by design: we accept here and pin by fingerprint
        // once we know who it is.
        serverFp = fingerprintOfDer(cert.der);
        serverPem = cert.pem;
        return true;
      });
      final cert = socket.peerCertificate;
      serverFp ??= cert == null ? null : fingerprintOfDer(cert.der);
      serverPem ??= cert?.pem;
      if (serverFp == null || serverPem == null) {
        socket.destroy();
        throw const HandshakeException('Peer sent no certificate');
      }
      final lines = _lines(socket);
      final challenge = await lines.next.timeout(handshakeTimeout);
      if (challenge.type != PacketType.challenge) {
        socket.destroy();
        throw const HandshakeException('Expected a challenge');
      }
      final nonce = challenge.body['nonce'] as String? ?? '';
      final sig = signWith(identity, utf8.encode('orbtr-v1|$serverFp|$nonce'));
      socket.write('${Packet(PacketType.hello, {
            ..._identityBody,
            'cert': identity.certPem,
            'sig': sig,
          }).encode()}\n');
      final hello = await lines.next.timeout(handshakeTimeout);
      if (hello.type != PacketType.hello) {
        socket.destroy();
        throw const HandshakeException('Expected a hello');
      }
      final peer = _peerFrom(hello.body, serverFp!, serverPem!, address);
      return await _adopt(socket, peer, lines);
    } finally {
      _connecting.remove(key);
    }
  }

  Future<void> _accept(SecureSocket socket) async {
    try {
      final nonce = _nonce();
      socket.write('${Packet(PacketType.challenge, {'nonce': nonce}).encode()}\n');
      final lines = _lines(socket);
      final hello = await lines.next.timeout(handshakeTimeout);
      final certPem = hello.body['cert'];
      final sig = hello.body['sig'];
      if (hello.type != PacketType.hello || certPem is! String || sig is! String) {
        socket.destroy();
        return;
      }
      final signed = utf8.encode('orbtr-v1|${identity.fingerprint}|$nonce');
      if (!verifyWithCert(certPem, signed, sig)) {
        socket.destroy();
        return;
      }
      socket.write('${Packet(PacketType.hello, _identityBody).encode()}\n');
      final peer = _peerFrom(hello.body, fingerprintOfPem(certPem), certPem,
          socket.remoteAddress);
      await _adopt(socket, peer, lines);
    } catch (_) {
      socket.destroy();
    }
  }

  PeerInfo _peerFrom(Map<String, dynamic> b, String fp, String pem, InternetAddress addr) {
    final id = b['id'];
    if (id is! String || id.isEmpty) throw const FormatException('Hello without id');
    return PeerInfo(
      id: id,
      name: (b['name'] as String?)?.trim().isNotEmpty == true ? b['name'] as String : 'Device',
      type: DeviceType.values.asNameMap()[b['type']] ?? DeviceType.unknown,
      fingerprint: fp,
      certPem: pem,
      address: addr,
      port: (b['tcpPort'] as int?) ?? 0,
      protocol: (b['protocol'] as int?) ?? 0,
    );
  }

  Future<DeviceLink> _adopt(Socket socket, PeerInfo peer, _Lines lines) async {
    final known = await trust.get(peer.id);
    if (known != null && known.fingerprint != peer.fingerprint) {
      // Same id, different key: someone pretending, or a reinstall. Either
      // way it must pair again; refuse rather than trust it.
      socket.destroy();
      throw HandshakeException('Certificate changed for ${peer.name}');
    }
    final old = _links.remove(peer.id);
    if (old != null) unawaited(old.close());
    final link = DeviceLink._(this, socket, peer, known != null);
    _links[peer.id] = link;
    if (known != null) {
      unawaited(trust.save(known.copyWith(
          name: peer.name, lastAddress: peer.address.address, lastPort: peer.port)));
    }
    lines.listen(link._onPacket, link._finish);
    _linksCtrl.add(links);
    return link;
  }

  void _linkClosed(DeviceLink l) {
    if (identical(_links[l.peer.id], l)) {
      _links.remove(l.peer.id);
      _linksCtrl.add(links);
    }
  }

  /// Reconnects to paired devices at their last known address.
  Future<void> reconnectKnown() async {
    for (final p in await trust.all()) {
      if (_links.containsKey(p.id) || p.lastAddress == null || p.lastPort == null) continue;
      unawaited(connect(InternetAddress(p.lastAddress!), p.lastPort!)
          .then((_) {}, onError: (_) {}));
    }
  }

  // ── Pairing ────────────────────────────────────────────────────────────

  /// Asks [link]'s device to pair. Resolves true once the person there
  /// accepted; both screens show [verificationCode] meanwhile.
  Future<bool> pair(DeviceLink link, {Duration timeout = const Duration(seconds: 60)}) async {
    final answer = await link.request(Packet(PacketType.pair, {'request': true}),
        timeout: timeout);
    if (answer.body['accept'] == true) {
      await _trust(link);
      return true;
    }
    return false;
  }

  String codeFor(DeviceLink link) =>
      verificationCode(identity.fingerprint, link.peer.fingerprint);

  Future<void> unpair(String deviceId) async {
    final l = _links[deviceId];
    if (l != null) {
      l.send(Packet(PacketType.unpair));
      l.trusted = false;
    }
    await trust.remove(deviceId);
    _linksCtrl.add(links);
  }

  Future<void> _trust(DeviceLink l) async {
    l.trusted = true;
    await trust.save(TrustedPeer(
      id: l.peer.id,
      name: l.peer.name,
      type: l.peer.type,
      fingerprint: l.peer.fingerprint,
      lastAddress: l.peer.address.address,
      lastPort: l.peer.port,
    ));
    _linksCtrl.add(links);
  }

  // ── Routing ────────────────────────────────────────────────────────────

  Future<void> _dispatch(DeviceLink link, Packet p) async {
    switch (p.type) {
      case PacketType.pair:
        if (p.body['request'] == true) {
          if (link.trusted) {
            link.send(Packet(PacketType.pair, {'accept': true}, null, p.id));
            return;
          }
          _pairCtrl.add(PairRequest._(link, codeFor(link), (yes) async {
            if (yes) await _trust(link);
            link.send(Packet(PacketType.pair, {'accept': yes}, null, p.id));
          }));
        }
        return;
      case PacketType.unpair:
        link.trusted = false;
        await trust.remove(link.peer.id);
        _linksCtrl.add(links);
        return;
      case PacketType.ping:
        if (link.trusted) link.send(Packet(PacketType.ping, {'pong': true}, null, p.id));
        return;
    }
    // Everything else only from paired devices.
    if (!link.trusted) return;
    final h = _handlers[p.type];
    if (h == null) {
      if (p.id != null) {
        link.send(Packet(p.type, {'ok': false, 'error': 'unsupported'}, null, p.id));
      }
      return;
    }
    try {
      final answer = await h(link, p);
      if (answer != null && p.id != null) {
        link.send(Packet(answer.type, answer.body, null, p.id));
      }
    } catch (e) {
      if (p.id != null) {
        link.send(Packet(p.type, {'ok': false, 'error': '$e'}, null, p.id));
      }
    }
  }

  static String _nonce() {
    final r = Random.secure();
    return base64Url.encode(List.generate(24, (_) => r.nextInt(256)));
  }
}

/// Reads newline-delimited packets off a socket, with a size cap.
class _Lines {
  _Lines(Stream<List<int>> source) {
    _sub = source.listen(_onData, onDone: _onDone, onError: (_) => _onDone());
  }

  late final StreamSubscription<List<int>> _sub;
  final _buf = <int>[];
  final _queue = <Packet>[];
  Completer<Packet>? _waiter;
  void Function(Packet)? _sink;
  void Function()? _done;
  bool _ended = false;

  Future<Packet> get next {
    if (_queue.isNotEmpty) return Future.value(_queue.removeAt(0));
    if (_ended) return Future.error(const SocketException('Closed'));
    return (_waiter = Completer<Packet>()).future;
  }

  void listen(void Function(Packet) onPacket, void Function() onDone) {
    _sink = onPacket;
    _done = onDone;
    while (_queue.isNotEmpty) {
      onPacket(_queue.removeAt(0));
    }
    if (_ended) onDone();
  }

  void _onData(List<int> chunk) {
    for (final b in chunk) {
      if (b == 10) {
        final line = utf8.decode(_buf, allowMalformed: true).trim();
        _buf.clear();
        if (line.isEmpty) continue;
        try {
          _emit(Packet.decode(line));
        } catch (_) {
          // Ignore a malformed line rather than drop the link.
        }
      } else {
        _buf.add(b);
        if (_buf.length > Packet.maxLineBytes) {
          _sub.cancel();
          _onDone();
          return;
        }
      }
    }
  }

  void _emit(Packet p) {
    final w = _waiter;
    if (w != null && !w.isCompleted) {
      _waiter = null;
      w.complete(p);
    } else if (_sink != null) {
      _sink!(p);
    } else {
      _queue.add(p);
    }
  }

  void _onDone() {
    if (_ended) return;
    _ended = true;
    final w = _waiter;
    if (w != null && !w.isCompleted) w.completeError(const SocketException('Closed'));
    _done?.call();
  }
}

_Lines _lines(Socket s) => _Lines(s);
