/// Interface do repositório de inventário de armazenamento.
library livre.domain.repositories.storage_inventory;

import '../entities/storage_volume.dart';
import '../entities/storage_source.dart';
import '../entities/indexed_file.dart';

abstract class StorageInventoryRepository {
  Future<List<StorageVolume>> listVolumes();
  Future<List<StorageSource>> listSources();
  Future<void> indexSource(StorageSource source);
  Future<List<IndexedFile>> queryFiles({
    String? sourceId,
    String? mime,
    int? minSize,
    int? maxSize,
    DateTime? before,
    DateTime? after,
    int? limit,
    int? offset,
    bool includeStaged = false,
  });
  Future<IndexedFile?> getFile(String id);
}
