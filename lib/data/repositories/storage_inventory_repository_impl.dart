import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:livre/domain/entities/storage_volume.dart';
import 'package:livre/domain/entities/storage_source.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/repositories/storage_inventory_repository.dart';

/// Inventário persistente local dos ficheiros analisados.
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
  Future<void>? _loadFuture;
  Future<void> _writeFuture = Future.value();
  Timer? _persistTimer;
  File? _indexFile;
  final Directory? _storageDirectory;

  StorageInventoryRepositoryImpl({Directory? storageDirectory})
    : _storageDirectory = storageDirectory;

  Future<void> _ensureLoaded() => _loadFuture ??= _loadFromDisk();

  Future<void> _loadFromDisk() async {
    try {
      final directory =
          _storageDirectory ?? await getApplicationSupportDirectory();
      _indexFile = File(
        '${directory.path}${Platform.pathSeparator}inventory.json',
      );
      if (!await _indexFile!.exists()) return;
      final decoded =
          jsonDecode(await _indexFile!.readAsString()) as Map<String, dynamic>;
      for (final raw in (decoded['volumes'] as List? ?? const [])) {
        final map = raw as Map<String, dynamic>;
        final volume = StorageVolume(
          id: map['id'] as String,
          displayName: map['displayName'] as String,
          totalBytes: map['totalBytes'] as int?,
          freeBytes: map['freeBytes'] as int?,
          kind: map['kind'] as String,
          mounted: map['mounted'] as bool,
        );
        _volumes[volume.id] = volume;
      }
      for (final raw in (decoded['sources'] as List? ?? const [])) {
        final map = raw as Map<String, dynamic>;
        final source = StorageSource(
          id: map['id'] as String,
          kind: StorageSourceKind.values.byName(map['kind'] as String),
          rootUri: map['rootUri'] as String?,
          permissionState: PermissionState.values.byName(
            map['permissionState'] as String,
          ),
          coverage: map['coverage'] as String? ?? 'unknown',
        );
        _sources[source.id] = source;
      }
      for (final raw in (decoded['files'] as List? ?? const [])) {
        final map = raw as Map<String, dynamic>;
        final file = IndexedFile(
          id: map['id'] as String,
          sourceId: map['sourceId'] as String,
          contentUri: map['contentUri'] as String,
          displayName: map['displayName'] as String?,
          relativePath: map['relativePath'] as String?,
          mime: map['mime'] as String?,
          sizeBytes: map['sizeBytes'] as int?,
          modifiedAt: _date(map['modifiedAt']),
          capturedAt: _date(map['capturedAt']),
          addedAt: _date(map['addedAt']),
          durationMs: map['durationMs'] as int?,
          width: map['width'] as int?,
          height: map['height'] as int?,
          mediaKind: MediaKind.values.byName(map['mediaKind'] as String),
          fingerprint: map['fingerprint'] as String?,
          protected: map['protected'] as bool? ?? false,
          accessStatus: AccessStatus.values.byName(
            map['accessStatus'] as String,
          ),
          scanGeneration: map['scanGeneration'] as int? ?? 0,
          contentSignature: map['contentSignature'] as String?,
          sourceKind: map['sourceKind'] as String?,
        );
        _files[file.id] = file;
      }
    } on MissingPluginException {
      // Permite abrir o dashboard em testes sem plugin de sistema de ficheiros.
      _indexFile = null;
    } catch (_) {
      // Uma base de dados antiga/corrompida não bloqueia a abertura da app.
    }
  }

  static DateTime? _date(dynamic milliseconds) => milliseconds is int
      ? DateTime.fromMillisecondsSinceEpoch(milliseconds)
      : null;

  void _schedulePersist() {
    if (_indexFile == null) return;
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 800), () {
      _writeFuture = _writeFuture.then((_) => _persistSnapshot());
    });
  }

  Future<void> flush() async {
    await _ensureLoaded();
    _persistTimer?.cancel();
    if (_indexFile == null) return;
    _writeFuture = _writeFuture.then((_) => _persistSnapshot());
    await _writeFuture;
  }

  Future<void> _persistSnapshot() async {
    final file = _indexFile;
    if (file == null) return;
    final payload = {
      'volumes': _volumes.values
          .map(
            (v) => {
              'id': v.id,
              'displayName': v.displayName,
              'totalBytes': v.totalBytes,
              'freeBytes': v.freeBytes,
              'kind': v.kind,
              'mounted': v.mounted,
            },
          )
          .toList(),
      'sources': _sources.values
          .map(
            (s) => {
              'id': s.id,
              'kind': s.kind.name,
              'rootUri': s.rootUri,
              'permissionState': s.permissionState.name,
              'coverage': s.coverage,
            },
          )
          .toList(),
      'files': _files.values
          .map(
            (f) => {
              'id': f.id,
              'sourceId': f.sourceId,
              'contentUri': f.contentUri,
              'displayName': f.displayName,
              'relativePath': f.relativePath,
              'mime': f.mime,
              'sizeBytes': f.sizeBytes,
              'modifiedAt': f.modifiedAt?.millisecondsSinceEpoch,
              'capturedAt': f.capturedAt?.millisecondsSinceEpoch,
              'addedAt': f.addedAt?.millisecondsSinceEpoch,
              'durationMs': f.durationMs,
              'width': f.width,
              'height': f.height,
              'mediaKind': f.mediaKind.name,
              'fingerprint': f.fingerprint,
              'protected': f.protected,
              'accessStatus': f.accessStatus.name,
              'scanGeneration': f.scanGeneration,
              'contentSignature': f.contentSignature,
              'sourceKind': f.sourceKind,
            },
          )
          .toList(),
    };
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(jsonEncode(payload), flush: true);
    await temporary.rename(file.path);
  }

  @override
  Future<List<StorageVolume>> listVolumes() async {
    await _ensureLoaded();
    return _volumes.values.toList();
  }

  @override
  Future<List<StorageSource>> listSources() async {
    await _ensureLoaded();
    return _sources.values.toList();
  }

  @override
  Future<void> indexSource(StorageSource source) async {
    await _ensureLoaded();
    _sources[source.id] = source;
    _schedulePersist();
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
    await _ensureLoaded();
    var result = _files.values.where((f) {
      if (sourceId != null && f.sourceId != sourceId) return false;
      if (mime != null && f.mime != mime) return false;
      if (minSize != null && (f.sizeBytes ?? 0) < minSize) return false;
      if (maxSize != null && (f.sizeBytes ?? 0) > maxSize) return false;
      if (before != null && (f.modifiedAt ?? DateTime.now()).isAfter(before))
        return false;
      if (after != null && (f.modifiedAt ?? DateTime.now()).isBefore(after))
        return false;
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
    await _ensureLoaded();
    return _files[id];
  }

  // ----- Métodos auxiliares para preenchimento (usados pelo scanner) -----

  Future<void> setVolumes(List<StorageVolume> volumes) async {
    await _ensureLoaded();
    _volumes.clear();
    for (final v in volumes) {
      _volumes[v.id] = v;
    }
    _schedulePersist();
  }

  Future<void> setSources(List<StorageSource> sources) async {
    await _ensureLoaded();
    _sources.clear();
    _sources.clear();
    for (final s in sources) {
      _sources[s.id] = s;
    }
    _schedulePersist();
  }

  Future<void> setFiles(List<IndexedFile> files) async {
    await _ensureLoaded();
    _files.clear();
    for (final f in files) {
      _files[f.id] = f;
    }
    _schedulePersist();
  }

  Future<void> addFiles(List<IndexedFile> files) async {
    await _ensureLoaded();
    for (final f in files) {
      _files[f.id] = f;
    }
    _schedulePersist();
  }

  Future<void> clearFiles() async {
    await _ensureLoaded();
    _files.clear();
    _schedulePersist();
  }

  Future<void> retainSourceFiles(String sourceId, Set<String> ids) async {
    await _ensureLoaded();
    _files.removeWhere(
      (id, file) => file.sourceId == sourceId && !ids.contains(id),
    );
    _schedulePersist();
  }

  int get fileCount => _files.length;
}
