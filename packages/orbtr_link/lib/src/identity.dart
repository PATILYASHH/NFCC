import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';
import 'package:crypto/crypto.dart';

/// What kind of device this is, for icons and defaults.
enum DeviceType { phone, tablet, desktop, laptop, unknown }

/// This device's long-lived identity: a random id and a self-signed
/// certificate. The certificate's SHA-256 fingerprint is what a paired
/// peer pins, so keep the key private and never regenerate it casually:
/// a new certificate means every peer has to pair again.
class DeviceIdentity {
  DeviceIdentity({
    required this.id,
    required this.name,
    required this.type,
    required this.certPem,
    required this.keyPem,
  });

  final String id;
  final String name;
  final DeviceType type;
  final String certPem;
  final String keyPem;

  /// SHA-256 of the certificate's DER bytes, lower-case hex.
  late final String fingerprint = fingerprintOfPem(certPem);

  /// A new identity with an EC P-256 key and a 10-year certificate.
  static DeviceIdentity generate({required String name, required DeviceType type}) {
    final id = _randomId();
    final pair = CryptoUtils.generateEcKeyPair(curve: 'prime256v1');
    final priv = pair.privateKey as ECPrivateKey;
    final pub = pair.publicKey as ECPublicKey;
    final csr = X509Utils.generateEccCsrPem({'CN': 'orbtr-$id', 'O': 'ORBTR'}, priv, pub);
    final cert = X509Utils.generateSelfSignedCertificate(priv, csr, 3650);
    return DeviceIdentity(
      id: id,
      name: name,
      type: type,
      certPem: cert,
      keyPem: CryptoUtils.encodeEcPrivateKeyToPem(priv),
    );
  }

  /// TLS context that presents this identity and trusts nobody by default;
  /// peers are checked by fingerprint instead.
  SecurityContext securityContext() => SecurityContext(withTrustedRoots: false)
    ..useCertificateChainBytes(utf8.encode(certPem))
    ..usePrivateKeyBytes(utf8.encode(keyPem));

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type.name,
        'cert': certPem,
        'key': keyPem,
      };

  factory DeviceIdentity.fromJson(Map<String, dynamic> j) => DeviceIdentity(
        id: j['id'] as String,
        name: j['name'] as String,
        type: DeviceType.values.asNameMap()[j['type']] ?? DeviceType.unknown,
        certPem: j['cert'] as String,
        keyPem: j['key'] as String,
      );

  DeviceIdentity rename(String newName) => DeviceIdentity(
      id: id, name: newName, type: type, certPem: certPem, keyPem: keyPem);

  static String _randomId() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }
}

String fingerprintOfDer(List<int> der) => sha256.convert(der).toString();

String fingerprintOfPem(String pem) {
  final body = pem
      .split(RegExp(r'\r?\n'))
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty && !l.startsWith('-----'))
      .join();
  return fingerprintOfDer(base64.decode(body));
}

/// The six digits both screens show while pairing. Same on both sides,
/// whichever device asked, and different for any other pair of keys, so a
/// match proves nobody sits in the middle.
String verificationCode(String fingerprintA, String fingerprintB) {
  final both = [fingerprintA, fingerprintB]..sort();
  final h = sha256.convert(utf8.encode(both.join(':'))).bytes;
  final n = ((h[0] << 24) | (h[1] << 16) | (h[2] << 8) | h[3]) & 0x7fffffff;
  return (n % 1000000).toString().padLeft(6, '0');
}

/// Signs [data] with this identity's key (ECDSA, SHA-256), base64.
String signWith(DeviceIdentity me, List<int> data) {
  final key = CryptoUtils.ecPrivateKeyFromPem(me.keyPem);
  final sig = CryptoUtils.ecSign(key, Uint8List.fromList(data),
      algorithmName: 'SHA-256/ECDSA');
  return CryptoUtils.ecSignatureToBase64(sig);
}

/// Checks a signature made by the key inside [certPem].
bool verifyWithCert(String certPem, List<int> data, String signatureB64) {
  try {
    final hex = X509Utils.x509CertificateFromPem(certPem).tbsCertificate!.subjectPublicKeyInfo.bytes!;
    final der = Uint8List.fromList([
      for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)
    ]);
    final key = CryptoUtils.ecPublicKeyFromDerBytes(der);
    return CryptoUtils.ecVerify(key, Uint8List.fromList(data),
        CryptoUtils.ecSignatureFromBase64(signatureB64),
        algorithm: 'SHA-256/ECDSA');
  } catch (_) {
    return false;
  }
}
