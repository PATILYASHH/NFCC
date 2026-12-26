import 'dart:convert';
import 'dart:io';

import 'identity.dart';

/// A device the person paired with: its id and pinned certificate
/// fingerprint, plus where it was last seen.
class TrustedPeer {
  const TrustedPeer({
    required this.id,
    required this.name,
    required this.type,
    required this.fingerprint,
    this.lastAddress,
    this.lastPort,
  });

  final String id;
  final String name;
  final DeviceType type;
  final String fingerprint;
  final String? lastAddress;
  final int? lastPort;

  TrustedPeer copyWith({String? name, String? lastAddress, int? lastPort}) => TrustedPeer(
        id: id,
        name: name ?? this.name,
        type: type,
        fingerprint: fingerprint,
        lastAddress: lastAddress ?? this.lastAddress,
        lastPort: lastPort ?? this.lastPort,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type.name,
        'fingerprint': fingerprint,
        if (lastAddress != null) 'lastAddress': lastAddress,
        if (lastPort != null) 'lastPort': lastPort,
      };

  factory TrustedPeer.fromJson(Map<String, dynamic> j) => TrustedPeer(
        id: j['id'] as String,
        name: j['name'] as String? ?? 'Device',
        type: DeviceType.values.asNameMap()[j['type']] ?? DeviceType.unknown,
        fingerprint: j['fingerprint'] as String,
        lastAddress: j['lastAddress'] as String?,
        lastPort: j['lastPort'] as int?,
      );
}

abstract class TrustStore {
  Future<TrustedPeer?> get(String id);
  Future<List<TrustedPeer>> all();
  Future<void> save(TrustedPeer peer);
  Future<void> remove(String id);
}

class MemoryTrustStore implements TrustStore {
  final _peers = <String, TrustedPeer>{};
  @override
  Future<TrustedPeer?> get(String id) async => _peers[id];
  @override
  Future<List<TrustedPeer>> all() async => _peers.values.toList();
  @override
  Future<void> save(TrustedPeer peer) async => _peers[peer.id] = peer;
  @override
  Future<void> remove(String id) async => _peers.remove(id);
}

/// Paired devices kept in one JSON file (the app's private folder).
class FileTrustStore implements TrustStore {
  FileTrustStore(this.file);
  final File file;
  Map<String, TrustedPeer>? _cache;

  Future<Map<String, TrustedPeer>> _load() async {
    if (_cache != null) return _cache!;
    try {
      final list = jsonDecode(await file.readAsString()) as List;
      _cache = {
        for (final j in list.whereType<Map<String, dynamic>>())
          j['id'] as String: TrustedPeer.fromJson(j),
      };
    } catch (_) {
      _cache = {};
    }
    return _cache!;
  }

  Future<void> _write() async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode([for (final p in _cache!.values) p.toJson()]));
    await tmp.rename(file.path);
  }

  @override
  Future<TrustedPeer?> get(String id) async => (await _load())[id];
  @override
  Future<List<TrustedPeer>> all() async => (await _load()).values.toList();
  @override
  Future<void> save(TrustedPeer peer) async {
    (await _load())[peer.id] = peer;
    await _write();
  }

  @override
  Future<void> remove(String id) async {
    (await _load()).remove(id);
    await _write();
  }
}

/// Loads this device's identity from [file], making one the first time.
Future<DeviceIdentity> loadOrCreateIdentity(File file,
    {required String name, required DeviceType type}) async {
  try {
    final j = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    return DeviceIdentity.fromJson(j);
  } catch (_) {
    final id = DeviceIdentity.generate(name: name, type: type);
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(id.toJson()));
    return id;
  }
}

Future<void> saveIdentity(File file, DeviceIdentity identity) async {
  await file.parent.create(recursive: true);
  await file.writeAsString(jsonEncode(identity.toJson()));
}
