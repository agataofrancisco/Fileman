import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';

void main() {
  test(
    'inventário permanece disponível após reiniciar o repositório',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'espaceiro-index-',
      );
      try {
        final firstRun = StorageInventoryRepositoryImpl(
          storageDirectory: directory,
        );
        await firstRun.setFiles([
          const IndexedFile(
            id: 'image-1',
            sourceId: 'all-files',
            contentUri: 'file:///storage/emulated/0/Pictures/image.jpg',
            displayName: 'image.jpg',
            mime: 'image/jpeg',
            sizeBytes: 1234,
            mediaKind: MediaKind.image,
            scanGeneration: 1,
          ),
        ]);
        await firstRun.flush();

        final nextRun = StorageInventoryRepositoryImpl(
          storageDirectory: directory,
        );
        final files = await nextRun.queryFiles();
        expect(files, hasLength(1));
        expect(files.single.displayName, 'image.jpg');
        expect(files.single.sizeBytes, 1234);
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );
}
