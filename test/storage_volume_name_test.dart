import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/features/scanner/scanner_service.dart';

const _channel = MethodChannel('ao.libre.fileman/storage');

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUp(() => directory = Directory.systemTemp.createTempSync('volume_name'));
  tearDown(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
    directory.deleteSync(recursive: true);
  });

  test('a análise guarda o volume e o inventário volta a lê-lo', () async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
      call,
    ) async {
      switch (call.method) {
        case 'checkMediaPermissions':
          return {'granted': true, 'denied': false, 'limited': false};
        case 'isManageExternalStorageGranted':
          return false;
        case 'getVolumes':
          return <Object>[];
        case 'queryMedia':
          final args = call.arguments as Map;
          if (args['mediaType'] != 'video' || (args['offset'] ?? 0) != 0) {
            return <Object>[];
          }
          return [
            {
              'id': '1',
              'uri': 'content://media/1',
              'displayName': 'a.mp4',
              'sizeBytes': 10,
              'mediaKind': 'video',
              'volumeName': '1a2b-3c4d',
            },
          ];
      }
      return null;
    });
    final repository = StorageInventoryRepositoryImpl(
      storageDirectory: directory,
    );
    final scanner = ScannerService(repository);
    await scanner.scan();
    expect(scanner.status, ScannerStatus.completed);
    await repository.flush();

    final reopened = StorageInventoryRepositoryImpl(
      storageDirectory: directory,
    );
    expect((await reopened.queryFiles()).single.volumeName, '1a2b-3c4d');
  });

  test('um inventário antigo sem volume continua a abrir', () async {
    File('${directory.path}/inventory.json').writeAsStringSync(
      jsonEncode({
        'schemaVersion': 2,
        'publishedAt': DateTime(2026).millisecondsSinceEpoch,
        'files': [
          {
            'id': 'file_1',
            'sourceId': 'mediastore_external',
            'contentUri': 'content://media/1',
            'mediaKind': MediaKind.video.name,
            'accessStatus': AccessStatus.accessible.name,
          },
        ],
      }),
    );
    final repository = StorageInventoryRepositoryImpl(
      storageDirectory: directory,
    );
    expect((await repository.queryFiles()).single.volumeName, isNull);
  });
}
