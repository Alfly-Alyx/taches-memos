import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:taches_memos/l10n/tr.dart';

import 'storage_backend.dart';

/// Empreinte SHA-256 d'un certificat, au format des navigateurs et
/// d'OpenSSL (`openssl x509 -fingerprint -sha256`) : `AB:CD:…`.
String certificateFingerprint(X509Certificate c) => sha256
    .convert(c.der)
    .bytes
    .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
    .join(':');

/// Certificat que le système ne reconnaît pas (auto-signé, par exemple sur
/// un NAS à la maison). L'écran Compte montre l'empreinte et demande s'il
/// faut lui faire confiance ; elle est alors mémorisée avec le compte.
class UntrustedCertificateException extends StorageException {
  UntrustedCertificateException(this.host, this.fingerprint)
    : super(
        tr(
          'Le certificat de {host} n\'est pas reconnu par le système (certificat auto-signé ?). Empreinte SHA-256 : {fp}',
          {'host': host, 'fp': fingerprint},
        ),
      );

  final String host;
  final String fingerprint;
}

/// Décide, pour un certificat refusé par le système, s'il est accepté :
/// seulement s'il correspond à l'empreinte mémorisée ([trusted]). Sinon, son
/// empreinte est gardée dans [rejected] pour l'expliquer à l'utilisateur.
class CertificatePin {
  CertificatePin(this.trusted);

  final String? trusted;
  String? rejected;

  bool accept(X509Certificate cert) {
    final fp = certificateFingerprint(cert);
    if (trusted != null && fp == trusted) return true;
    rejected = fp;
    return false;
  }

  /// Exception à lever après un échec de la poignée de main TLS.
  StorageException handshakeError(String host, Object cause) {
    final fp = rejected;
    if (fp != null) {
      return trusted == null
          ? UntrustedCertificateException(host, fp)
          : StorageException(
              tr(
                'Le certificat de {host} a changé depuis la connexion de cet appareil. Si ce changement est prévu, déconnectez puis reconnectez le compte.',
                {'host': host},
              ),
              cause,
            );
    }
    return StorageException(
      tr('Connexion sécurisée refusée par {host} (certificat ?).', {
        'host': host,
      }),
      cause,
    );
  }
}
