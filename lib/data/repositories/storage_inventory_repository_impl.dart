import 'package:livre/domain/entities/storage_volume.dart';
import 'package:livre/domain/entities/storage_source.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/repositories/storage_inventory_repository.dart';

/// Implementação em memória do repositório de inventário de armazenamento.
///
/// Substituir por implementação Drift/SQLite persistente quando o
//  build_runner gerar o código da base de dados (change 02 concluído).
class StorageInventoryRepositoryImpl extends StorageInventoryRepository {
  /// Instância partilhada pela app durante a sessão.
  ///
  /// O scanner, dashboard, duplicados, WhatsApp e explorer têm de ver os
  /// mesmos dados. A persistência definitiva (Drift/SQLite) virá depois.
  static final StorageInventoryRepositoryImpl shared =
      StorageInventoryRepositoryImpl();

  final Map<String, StorageVolume> _volumes = {};
  final Map<String, StorageSource> _sources = {};
  final Map<String, IndexedFile> _files = {};

  @override
  Future<List<StorageVolume>> listVolumes() async {
    return _volumes.values.toList();
  }

  @override
  Future<List<StorageSource>> listSources() async {
    return _sources.values.toList();
  }

  @override
  Future<void> indexSource(StorageSource source) async {
    _sources[source.id] = source;
  }

  @override
  Future<List<IndexedFile>> queryFiles({
    String? sourceId,
    String? mime,
    int? minSize,
    int? maxSize,
    DateTime? before,
    DateTime? after,
    int? limit,
    int? offset,
  }) async {
    var result = _files.values.where((f) {
      if (sourceId != null && f.sourceId != sourceId) return false;
      if (mime != null && f.mime != mime) return false;
      if (minSize != null && (f.sizeBytes ?? 0) < minSize) return false;
      if (maxSize != null && (f.sizeBytes ?? 0) > maxSize) return false;
      if (before != null && (f.modifiedAt ?? DateTime.now()).isAfter(before)) return false;
      if (after != null && (f.modifiedAt ?? DateTime.now()).isBefore(after)) return false;
      return true;
    }).toList();

    // Ordenar por data de modificação decrescente
    result.sort((a, b) {
      final da = a.modifiedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final db = b.modifiedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return db.compareTo(da);
    });

    if (offset != null) result = result.skip(offset).toList();
    if (limit != null) result = result.take(limit).toList();
    return result;
  }

  @override
  Future<IndexedFile?> getFile(String id) async {
    return _files[id];
  }

  // ----- Métodos auxiliares para preenchimento (usados pelo scanner) -----

  Future<void> setVolumes(List<StorageVolume> volumes) async {
    _volumes.clear();
    for (final v in volumes) {
      _volumes[v.id] = v;
    }
  }

  Future<void> setSources(List<StorageSource> sources) async {
    _sources.clear();
    for (final s in sources) {
      _sources[s.id] = s;
    }
  }

  Future<void> setFiles(List<IndexedFile> files) async {
    _files.clear();
    for (final f in files) {
      _files[f.id] = f;
    }
  }

  Future<void> addFiles(List<IndexedFile> files) async {
    for (final f in files) {
      _files[f.id] = f;
    }
  }

  Future<void> clearFiles() async {
    _files.clear();
  }

  int get fileCount => _files.length;
}
