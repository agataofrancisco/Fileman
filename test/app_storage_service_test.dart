import 'package:flutter_test/flutter_test.dart';
import 'package:livre/features/apps/app_storage_service.dart';

void main() {
  group('InstalledApp.fromMap', () {
    test('lê campos nativos e converte datas de milissegundos', () {
      final app = InstalledApp.fromMap({
        'packageName': 'com.example.app',
        'label': 'Exemplo',
        'versionName': '1.2.3',
        'isSystem': true,
        'apkSizeBytes': 123456,
        'installedAtMs': 1700000000000,
        'updatedAtMs': 1710000000000,
      });

      expect(app.packageName, 'com.example.app');
      expect(app.label, 'Exemplo');
      expect(app.versionName, '1.2.3');
      expect(app.isSystem, isTrue);
      expect(app.apkSizeBytes, 123456);
      expect(app.installedAt, DateTime.fromMillisecondsSinceEpoch(1700000000000));
      expect(app.updatedAt, DateTime.fromMillisecondsSinceEpoch(1710000000000));
    });

    test('usa o pacote como rótulo quando o nome está vazio', () {
      final app = InstalledApp.fromMap({
        'packageName': 'com.example.semNome',
        'label': '   ',
      });

      expect(app.label, 'com.example.semNome');
      expect(app.isSystem, isFalse);
      expect(app.apkSizeBytes, isNull);
      expect(app.installedAt, isNull);
    });

    test('identifica a própria LIVRE', () {
      final app = InstalledApp.fromMap({
        'packageName': 'ao.libre.fileman',
        'label': 'LIVRE',
      });

      expect(app.isOwnApp, isTrue);
    });
  });

  group('OwnStorageInfo', () {
    test('soma cache interna e externa', () {
      final info = OwnStorageInfo.fromMap({
        'cacheBytes': 100,
        'externalCacheBytes': 50,
        'filesBytes': 200,
        'apkBytes': 300,
      });

      expect(info.totalCacheBytes, 150);
      expect(info.totalAccessibleBytes, 650);
    });

    test('valores ausentes tornam-se zero', () {
      final info = OwnStorageInfo.fromMap({});

      expect(info.cacheBytes, 0);
      expect(info.externalCacheBytes, 0);
      expect(info.filesBytes, 0);
      expect(info.apkBytes, 0);
      expect(info.totalAccessibleBytes, 0);
    });
  });

  group('AppStorageService.formatBytes', () {
    test('formata bytes, KB, MB e GB', () {
      expect(AppStorageService.formatBytes(0), '0 B');
      expect(AppStorageService.formatBytes(-5), '0 B');
      expect(AppStorageService.formatBytes(512), '512 B');
      expect(AppStorageService.formatBytes(1024), '1.0 KB');
      expect(AppStorageService.formatBytes(1536 * 1024), '1.5 MB');
      expect(AppStorageService.formatBytes(2 * 1024 * 1024 * 1024), '2.00 GB');
    });
  });
}
