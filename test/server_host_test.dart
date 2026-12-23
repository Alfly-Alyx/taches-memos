import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/sync/account.dart';

void main() {
  test('adresse du serveur nettoyée', () {
    const ovh = 'ftp.cluster010.hosting.ovh.net';
    for (final v in [
      ovh,
      '  $ovh  ',
      'https://$ovh',
      'sftp://utilisateur@$ovh:22/taches-memos',
      'FTP.Cluster010.Hosting.OVH.net.',
      'https://net2ftp.cluster010.hosting.ovh.net',
      'net2ftp.cluster010.hosting.ovh.net/index.php',
    ]) {
      expect(cleanServerHost(v), ovh, reason: v);
    }
    expect(cleanServerHost('nas.local:2222'), 'nas.local');
    expect(cleanServerHost('192.168.1.10'), '192.168.1.10');
    expect(cleanServerHost(''), '');
  });
}
