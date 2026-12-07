import 'dart:async';

import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/storage_source.dart';
import 'package:livre/domain/entities/storage_volume.dart';

import 'storage_service.dart';

/// Estado do scanner.
enum ScannerStatus { idle, scanning, paused, completed, cancelled, error }

/// Resultado de uma fase do scanner.
class ScannerPhaseResult {
  final String phase;
  final int itemsSeen;
  final int itemsIndexed;
  final bool completed;
  ScannerPhaseResult({
    required this.phase,
    required this.itemsSeen,
    required this.itemsIndexed,
    this.completed = false,
  });
}

/// Serviço de scanner incremental.
/// Orquestra a leitura de fontes (MediaStore, SAF) e persiste no repositório.
class ScannerService {
  final StorageInventoryRepositoryImpl repository;

  ScannerStatus _status = ScannerStatus.idle;
  int _scanGeneration = 0;
  int _seenCount = 0;
  int _indexedCount = 0;
  int _errorCount = 0;
  int _bytesSeen = 0;
  String? _cancellationReason;
  final StreamController<ScannerPhaseResult> _phaseController =
      StreamController<ScannerPhaseResult>.broadcast();
  final StreamController<ScannerStatus> _statusController =
      StreamController<ScannerStatus>.broadcast();

  ScannerService(this.repository);

  ScannerStatus get status => _status;
  int get scanGeneration => _scanGeneration;
  int get seenCount => _seenCount;
  int get indexedCount => _indexedCount;
  int get errorCount => _errorCount;
  int get bytesSeen => _bytesSeen;
  String? get cancellationReason => _cancellationReason;

  Stream<ScannerPhaseResult> get phaseStream => _phaseController.stream;
  Stream<ScannerStatus> get statusStream => _statusController.stream;

  bool get isScanning => _status == ScannerStatus.scanning;
  bool get isPaused => _status == ScannerStatus.paused;

  /// Inicia ou retoma a varredura de todas as fontes autorizadas.
  Future<void> scan() async {
    if (_status == ScannerStatus.scanning) return;

    _status = ScannerStatus.scanning;
    _statusController.add(_status);
    _scanGeneration++;
    _seenCount = 0;
    _indexedCount = 0;
    _errorCount = 0;
    _bytesSeen = 0;
    _cancellationReason = null;

    try {
      // Fase 1: descoberta de fontes
      _phaseController.add(
        ScannerPhaseResult(phase: 'descoberta', itemsSeen: 0, itemsIndexed: 0),
      );

      final sources = await _discoverSources();
      await repository.setSources(sources);
      await _loadVolumes();

      // Fase 2: metadados e indexação por fonte
      for (final source in sources) {
        if (_status == ScannerStatus.cancelled) break;
        if (_status == ScannerStatus.paused) {
          _awaitResume();
          if (_status == ScannerStatus.cancelled) break;
        }

        _phaseController.add(
          ScannerPhaseResult(
            phase: 'metadados_${source.kind}',
            itemsSeen: _seenCount,
            itemsIndexed: _indexedCount,
          ),
        );

        await _indexSource(source);
      }

      if (_status != ScannerStatus.cancelled) {
        _status = ScannerStatus.completed;
        _phaseController.add(
          ScannerPhaseResult(
            phase: 'concluido',
            itemsSeen: _seenCount,
            itemsIndexed: _indexedCount,
            completed: true,
          ),
        );
      }
    } catch (e) {
      _status = ScannerStatus.error;
      _cancellationReason = e.toString();
    } finally {
      _statusController.add(_status);
    }
  }

  Future<void> _awaitResume() async {
    while (_status == ScannerStatus.paused) {
      await Future.delayed(const Duration(milliseconds: 200));
      if (_status == ScannerStatus.cancelled) break;
    }
  }

  Future<void> _loadVolumes() async {
    try {
      final raw = await StorageService.getVolumes();
      final volumes = raw.map((volume) {
        return StorageVolume(
          id: (volume['id'] as String?) ?? 'primary',
          displayName: (volume['displayName'] as String?) ?? 'Armazenamento',
          totalBytes: (volume['totalBytes'] as num?)?.toInt(),
          freeBytes: (volume['freeBytes'] as num?)?.toInt(),
          kind: (volume['kind'] as String?) ?? 'internal',
          mounted: volume['mounted'] == true,
        );
      }).toList();
      await repository.setVolumes(volumes);
    } catch (_) {
      // Volumes são informativos; a análise pode continuar sem eles.
    }
  }

  Future<List<StorageSource>> _discoverSources() async {
    final perms = await StorageService.checkMediaPermissions();
    final sources = <StorageSource>[];
    final allFilesAccess =
        await StorageService.isManageExternalStorageGranted();

    if (allFilesAccess) {
      sources.add(
        const StorageSource(
          id: 'shared_storage_all_files',
          kind: StorageSourceKind.allFiles,
          permissionState: PermissionState.granted,
          coverage: 'shared_storage_all_files',
        ),
      );
      return sources;
    }

    if (perms['granted'] == true) {
      sources.add(
        StorageSource(
          id: 'mediastore_external',
          kind: StorageSourceKind.mediaStore,
          permissionState: PermissionState.granted,
          coverage: 'media_store_accessible',
        ),
      );
    } else if (perms['denied'] == true) {
      sources.add(
        StorageSource(
          id: 'mediastore_external',
          kind: StorageSourceKind.mediaStore,
          permissionState: PermissionState.denied,
          coverage: 'none',
        ),
      );
    } else {
      sources.add(
        StorageSource(
          id: 'mediastore_external',
          kind: StorageSourceKind.mediaStore,
          permissionState: PermissionState.limited,
          coverage: 'partial',
        ),
      );
    }

    sources.add(
      StorageSource(
        id: 'saf_tree',
        kind: StorageSourceKind.saf,
        permissionState: PermissionState.limited,
        coverage: 'partial',
      ),
    );

    return sources;
  }

  Future<void> _indexSource(StorageSource source) async {
    // A fonte SAF só é indexada quando o utilizador escolheu uma pasta.
    // Nesta fase, o scanner não tem uma árvore SAF associada; não fingir
    // cobertura que não existe.
    if (source.kind == StorageSourceKind.saf) {
      _phaseController.add(
        ScannerPhaseResult(
          phase: 'sem_pasta_${source.kind}',
          itemsSeen: _seenCount,
          itemsIndexed: _indexedCount,
        ),
      );
      return;
    }

    try {
      final indexed = <IndexedFile>[];
      final scannedIds = <String>{};
      final Stream<Map<String, dynamic>> items;
      if (source.kind == StorageSourceKind.allFiles) {
        items = StorageService.queryAllSharedFiles();
      } else {
        items = StorageService.queryMediaPages(
          mediaTypes: const ['image', 'video', 'audio', 'document'],
        );
      }
      await for (final item in items) {
        if (_status == ScannerStatus.cancelled) break;
        if (_status == ScannerStatus.paused) {
          _awaitResume();
          if (_status == ScannerStatus.cancelled) break;
        }

        _seenCount++;
        _bytesSeen += (item['sizeBytes'] as int? ?? 0);
        scannedIds.add('file_${item['id']}');

        indexed.add(
          IndexedFile(
            id: 'file_${item['id']}',
            sourceId: source.id,
            contentUri: item['uri'] ?? '',
            displayName: item['displayName'],
            mime: item['mimeType'],
            sizeBytes: item['sizeBytes'],
            modifiedAt: item['modifiedAt'] != null
                ? DateTime.fromMillisecondsSinceEpoch(item['modifiedAt'])
                : null,
            capturedAt: item['capturedAt'] != null
                ? DateTime.fromMillisecondsSinceEpoch(item['capturedAt'])
                : null,
            addedAt: item['addedAt'] != null
                ? DateTime.fromMillisecondsSinceEpoch(item['addedAt'])
                : null,
            width: item['width'],
            height: item['height'],
            durationMs: item['durationMs'],
            mediaKind: _parseMediaKind(item['mediaKind']),
            protected: false,
            accessStatus: AccessStatus.accessible,
            scanGeneration: _scanGeneration,
            sourceKind: item['sourceKind'] as String?,
            relativePath: item['relativePath'] as String?,
          ),
        );

        if (indexed.length >= 250) {
          await repository.addFiles(indexed);
          _indexedCount += indexed.length;
          indexed.clear();
          _phaseController.add(
            ScannerPhaseResult(
              phase: 'indexado_${source.kind}',
              itemsSeen: _seenCount,
              itemsIndexed: _indexedCount,
            ),
          );
        }
      }

      if (indexed.isNotEmpty) {
        await repository.addFiles(indexed);
        _indexedCount += indexed.length;
      }
      if (_status != ScannerStatus.cancelled) {
        await repository.retainSourceFiles(source.id, scannedIds);
      }
      await repository.flush();

      _phaseController.add(
        ScannerPhaseResult(
          phase: 'indexado_${source.kind}',
          itemsSeen: _seenCount,
          itemsIndexed: _indexedCount,
        ),
      );
    } catch (e) {
      _errorCount++;
    }
  }

  MediaKind _parseMediaKind(dynamic value) {
    switch (value) {
      case 'image':
        return MediaKind.image;
      case 'video':
        return MediaKind.video;
      case 'audio':
        return MediaKind.audio;
      case 'document':
        return MediaKind.document;
      default:
        return MediaKind.other;
    }
  }

  /// Pausa o scanner em execução.
  Future<void> pause() async {
    if (_status == ScannerStatus.scanning) {
      _status = ScannerStatus.paused;
      _statusController.add(_status);
    }
  }

  /// Retoma o scanner pausado.
  Future<void> resume() async {
    if (_status == ScannerStatus.paused) {
      _status = ScannerStatus.scanning;
      _statusController.add(_status);
    }
  }

  /// Cancela o scanner. Resultados parciais são preservados.
  Future<void> cancel({String? reason}) async {
    _status = ScannerStatus.cancelled;
    _cancellationReason = reason;
    _statusController.add(_status);
    _phaseController.add(
      ScannerPhaseResult(
        phase: 'cancelado',
        itemsSeen: _seenCount,
        itemsIndexed: _indexedCount,
      ),
    );
  }

  /// Reinicia o scanner do zero (limpa resultados parciais).
  Future<void> restart() async {
    await cancel(reason: 'reiniciado');
    await repository.clearFiles();
    _seenCount = 0;
    _indexedCount = 0;
    _errorCount = 0;
    _bytesSeen = 0;
    _status = ScannerStatus.idle;
    _statusController.add(_status);
  }
}
