import 'dart:async';
import 'dart:io';

import 'package:orbtr_link/orbtr_link.dart';
import 'package:test/test.dart';

void main() {
  late DeviceIdentity a, b;
  setUpAll(() {
    a = DeviceIdentity.generate(name: 'Phone', type: DeviceType.phone);
    b = DeviceIdentity.generate(name: 'Laptop', type: DeviceType.laptop);
  });

  Future<(OrbtrNode, OrbtrNode)> nodes({TrustStore? ta, TrustStore? tb}) async {
    final na = OrbtrNode(identity: a, trust: ta ?? MemoryTrustStore(), firstTcpPort: 21816, lastTcpPort: 21900);
    final nb = OrbtrNode(identity: b, trust: tb ?? MemoryTrustStore(), firstTcpPort: 21816, lastTcpPort: 21900);
    await na.start(bindTcp: InternetAddress.loopbackIPv4, listenUdp: false);
    await nb.start(bindTcp: InternetAddress.loopbackIPv4, listenUdp: false);
    addTearDown(() async {
      await na.stop();
      await nb.stop();
    });
    return (na, nb);
  }

  test('verification code is the same on both sides and 6 digits', () {
    final x = verificationCode(a.fingerprint, b.fingerprint);
    expect(x, verificationCode(b.fingerprint, a.fingerprint));
    expect(x, matches(RegExp(r'^\d{6}$')));
  });

  test('identity survives a JSON round trip', () {
    final back = DeviceIdentity.fromJson(a.toJson());
    expect(back.fingerprint, a.fingerprint);
    expect(signWith(back, [1, 2, 3]), isNotEmpty);
    expect(verifyWithCert(a.certPem, [1, 2, 3], signWith(back, [1, 2, 3])), isTrue);
    expect(verifyWithCert(b.certPem, [1, 2, 3], signWith(back, [1, 2, 3])), isFalse);
  });

  test('connect, pair with matching codes, then run an action', () async {
    final (na, nb) = await nodes();
    nb.on(PacketType.actionRun, (link, p) => Packet(PacketType.actionResult,
        {'ok': true, 'ran': p.body['action'], 'from': link.peer.name}));

    final requests = <PairRequest>[];
    nb.onPairRequest.listen((r) {
      requests.add(r);
      r.accept();
    });

    final link = await na.connect(InternetAddress.loopbackIPv4, nb.tcpPort!);
    expect(link.peer.name, 'Laptop');
    expect(link.peer.fingerprint, b.fingerprint);
    expect(link.trusted, isFalse);

    // Unpaired: actions are ignored, so the request times out.
    await expectLater(
        link.request(Packet(PacketType.actionRun, {'action': 'lock'}),
            timeout: const Duration(milliseconds: 400)),
        throwsA(isA<TimeoutException>()));

    expect(await na.pair(link), isTrue);
    expect(requests.single.code, na.codeFor(link));
    expect(requests.single.peer.fingerprint, a.fingerprint);

    final r = await link.request(Packet(PacketType.actionRun, {'action': 'lock'}));
    expect(r.body, {'ok': true, 'ran': 'lock', 'from': 'Phone'});
  });

  test('a rejected pairing stays untrusted', () async {
    final (na, nb) = await nodes();
    nb.onPairRequest.listen((r) => r.reject());
    final link = await na.connect(InternetAddress.loopbackIPv4, nb.tcpPort!);
    expect(await na.pair(link), isFalse);
    expect(link.trusted, isFalse);
  });

  test('a paired device reconnects trusted; a new key with its id is refused', () async {
    final ta = MemoryTrustStore(), tb = MemoryTrustStore();
    final (na, nb) = await nodes(ta: ta, tb: tb);
    nb.onPairRequest.listen((r) => r.accept());
    var link = await na.connect(InternetAddress.loopbackIPv4, nb.tcpPort!);
    expect(await na.pair(link), isTrue);
    await link.close();

    link = await na.connect(InternetAddress.loopbackIPv4, nb.tcpPort!);
    expect(link.trusted, isTrue);
    final pong = await link.request(Packet(PacketType.ping));
    expect(pong.body['pong'], isTrue);

    // Someone with the laptop's id but another key.
    final fake = DeviceIdentity(
        id: b.id, name: 'Laptop', type: DeviceType.laptop,
        certPem: DeviceIdentity.generate(name: 'x', type: DeviceType.laptop).certPem,
        keyPem: '');
    final impostorKeys = DeviceIdentity.generate(name: 'x', type: DeviceType.laptop);
    final impostor = OrbtrNode(
        identity: DeviceIdentity(id: fake.id, name: fake.name, type: fake.type,
            certPem: impostorKeys.certPem, keyPem: impostorKeys.keyPem),
        trust: MemoryTrustStore(), firstTcpPort: 21900, lastTcpPort: 21950);
    await impostor.start(bindTcp: InternetAddress.loopbackIPv4, listenUdp: false);
    addTearDown(impostor.stop);
    await expectLater(na.connect(InternetAddress.loopbackIPv4, impostor.tcpPort!),
        throwsA(isA<HandshakeException>()));
  });

  test('a client that cannot sign for its certificate is dropped', () async {
    final (_, nb) = await nodes();
    final stolen = DeviceIdentity(
        id: 'thief', name: 'Thief', type: DeviceType.phone,
        certPem: a.certPem, // a's certificate…
        keyPem: DeviceIdentity.generate(name: 't', type: DeviceType.phone).keyPem); // …but not a's key
    final thief = OrbtrNode(identity: stolen, trust: MemoryTrustStore(),
        firstTcpPort: 21950, lastTcpPort: 21999);
    // The TLS layer itself rejects a key that doesn't match the certificate.
    await expectLater(
        () async {
          await thief.start(bindTcp: InternetAddress.loopbackIPv4, listenUdp: false);
          await thief.connect(InternetAddress.loopbackIPv4, nb.tcpPort!);
        }(),
        throwsA(anything));
    await thief.stop();
  });

  test('file trust store keeps paired devices across restarts', () async {
    final dir = await Directory.systemTemp.createTemp('orbtr');
    addTearDown(() => dir.delete(recursive: true));
    final f = File('${dir.path}/trust.json');
    await FileTrustStore(f).save(TrustedPeer(
        id: 'x', name: 'PC', type: DeviceType.desktop, fingerprint: 'ab', lastAddress: '10.0.0.2', lastPort: 1816));
    final back = await FileTrustStore(f).get('x');
    expect(back?.name, 'PC');
    expect(back?.lastPort, 1816);
  });

  test('packets round trip and reject junk', () {
    final p = Packet('orbtr.ping', {'a': 1}, 'id1', 're1');
    final q = Packet.decode(p.encode());
    expect([q.type, q.body, q.id, q.re], ['orbtr.ping', {'a': 1}, 'id1', 're1']);
    expect(() => Packet.decode('[1,2]'), throwsFormatException);
  });
}
