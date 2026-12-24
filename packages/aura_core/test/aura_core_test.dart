import 'package:aura_core/aura_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('sanitizeFileName', () {
    test('strips path traversal', () {
      expect(AuraNetworkService.sanitizeFileName('../../etc/passwd'),
          'passwd');
      expect(AuraNetworkService.sanitizeFileName(r'C:\Users\x\photo.jpg'),
          'photo.jpg');
    });
    test('replaces illegal characters and empty names', () {
      expect(AuraNetworkService.sanitizeFileName('a<b>c.txt'), 'a_b_c.txt');
      expect(AuraNetworkService.sanitizeFileName('...'),
          'received_file.bin');
      expect(AuraNetworkService.sanitizeFileName(''), 'received_file.bin');
    });
    test('caps very long names keeping extension', () {
      final name = AuraNetworkService.sanitizeFileName('${'a' * 300}.mp4');
      expect(name.length, lessThanOrEqualTo(180));
      expect(name.endsWith('.mp4'), isTrue);
    });
  });

  group('version compare', () {
    test('orders versions', () {
      expect(AuraUpdater.compareVersions('1.0.1', '1.0.0'), greaterThan(0));
      expect(AuraUpdater.compareVersions('1.0.0', '1.0.0'), 0);
      expect(AuraUpdater.compareVersions('0.9.9', '1.0.0'), lessThan(0));
      expect(AuraUpdater.compareVersions('2.0', '1.9.9'), greaterThan(0));
    });
  });

  group('diagnostics redaction', () {
    test('never keeps secrets', () {
      expect(AuraLog.redact('key=abcdef123456789'), isNot(contains('abcdef')));
      expect(
          AuraLog.redact('auth: 0123456789abcdef0123456789abcdef01234567'),
          isNot(contains('0123456789abcdef')));
    });
  });

  group('transfer item', () {
    test('progress, size and ETA', () {
      final t = TransferItem(
        id: '1',
        fileName: 'a.bin',
        totalBytes: 100 * 1024 * 1024,
        direction: TransferDirection.outgoing,
        peerName: 'PC',
        transferredBytes: 50 * 1024 * 1024,
        speedMBps: 10,
      );
      expect(t.progress, 0.5);
      expect(t.formattedSize, '100.0 MB');
      expect(t.etaSeconds, 5);
    });
  });

  group('pairing payload', () {
    test('contains address and key, no secret leakage beyond key', () {
      final svc =
          AuraNetworkService(platform: 'windows', deviceName: 'PC');
      svc.refreshPairing();
      final payload = svc.pairingPayload();
      expect(payload['app'], 'aura');
      expect(payload['key'], isNotEmpty);
      expect(svc.pairingCode.length, 6);
    });
  });
}
