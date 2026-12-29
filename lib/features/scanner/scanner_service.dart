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

/// Serviço de análise progressiva.
///
/// A leitura escreve numa área de preparação e só substitui a última análise
/// concluída quando todas as fontes autorizadas terminam. Cancelar, falhar ou
/// fechar a app conserva a versão anterior.
class ScannerService {
  /// Partilhado pelo Início e pelo ecrã de análise para que ambos vejam o mesmo
  /// progresso.
  static final ScannerService shared = ScannerService(
    StorageInventoryRepositoryImpl.shared,
  );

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

  /// Inicia ou retoma a análise das fontes autorizadas.
  Future<void> scan() async {
    if (_status == ScannerStatus.scanning) return;
    if (_status == ScannerStatus.paused) return resume();

    _status = ScannerStatus.scanning;
    _statusController.add(_status);
    _scanGeneration++;
    _seenCount = 0;
    _indexedCount = 0;
    _errorCount = 0;
    _bytesSeen = 0;
    _cancellationReason = null;

    await repository.beginScan();

    try {
      _phaseController.add(
        ScannerPhaseResult(phase: 'descoberta', itemsSeen: 0, itemsIndexed: 0),
      );

      final sources = await _discoverSources();
      await repository.setSources(sources);
      await _loadVolumes();

      final readable = sources.where(
        (source) =>
            (source.kind == StorageSourceKind.allFiles ||
                source.kind == StorageSourceKind.mediaStore) &&
            source.permissionState != PermissionState.denied &&
            source.permissionState != PermissionState.revoked,
      );

      if (readable.isEmpty) {
        throw const ScannerException(
          'sem_autorizacao',
          'Nenhuma fonte autorizada. Concede acesso para analisar.',
        );
      }

      for (final source in sources) {
        if (_status == ScannerStatus.cancelled) break;
        if (_status == ScannerStatus.paused) {
          await _awaitResume();
          if (_status == ScannerStatus.cancelled) break;
        }
        if (source.permissionState == PermissionState.denied ||
            source.permissionState == PermissionState.revoked) {
          continue;
        }

        _phaseController.add(
          ScannerPhaseResult(
            phase: 'metadados_${source.kind.name}',
            itemsSeen: _seenCount,
            itemsIndexed: _indexedCount,
          ),
        );

        await _indexSource(source);
      }

      if (_status == ScannerStatus.cancelled) {
        await repository.discardScan();
        _phaseController.add(
          ScannerPhaseResult(
            phase: 'cancelado',
            itemsSeen: _seenCount,
            itemsIndexed: _indexedCount,
          ),
        );
      } else if (_status == ScannerStatus.error) {
        await repository.discardScan();
      } else if (_errorCount > 0) {
        // Uma fonte falhou: conservar a última análise concluída em vez de
        // publicar uma cópia incompleta.
        await repository.discardScan();
        _status = ScannerStatus.error;
        _cancellationReason =
            'Uma fonte não pôde ser lida. A análise anterior foi conservada.';
      } else {
        final publishedAt = await repository.publishScan();
        _status = ScannerStatus.completed;
        _phaseController.add(
          ScannerPhaseResult(
            phase: 'concluido',
            itemsSeen: _seenCount,
            itemsIndexed: _indexedCount,
            completed: true,
          ),
        );
        _publishedAt = publishedAt;
      }
    } catch (e) {
      await repository.discardScan();
      _status = ScannerStatus.error;
      _cancellationReason = e is ScannerException ? e.message : e.toString();
    } finally {
      _statusController.add(_status);
    }
  }

  DateTime? _publishedAt;

  /// Data da última análise publicada, incluindo a lida do disco.
  DateTime? get publishedAt => _publishedAt ?? repository.publishedAt;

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
        const StorageSource(
          id: 'mediastore_external',
          kind: StorageSourceKind.mediaStore,
          permissionState: PermissionState.granted,
          coverage: 'media_store_accessible',
        ),
      );
    } else if (perms['denied'] == true) {
      sources.add(
        const StorageSource(
          id: 'mediastore_external',
          kind: StorageSourceKind.mediaStore,
          permissionState: PermissionState.denied,
          coverage: 'none',
        ),
      );
    } else {
      sources.add(
        const StorageSource(
          id: 'mediastore_external',
          kind: StorageSourceKind.mediaStore,
          permissionState: PermissionState.limited,
          coverage: 'partial',
        ),
      );
    }

    sources.add(
      const StorageSource(
        id: 'saf_tree',
        kind: StorageSourceKind.saf,
        permissionState: PermissionState.limited,
        coverage: 'partial',
      ),
    );

    return sources;
  }

  Future<void> _indexSource(StorageSource source) async {
    // A fonte SAF só é indexada quando o utilizador escolheu uma pasta. O
    // gestor do WhatsApp usa o seu próprio fluxo; não fingir cobertura.
    if (source.kind == StorageSourceKind.saf) {
      _phaseController.add(
        ScannerPhaseResult(
          phase: 'sem_pasta_${source.kind.name}',
          itemsSeen: _seenCount,
          itemsIndexed: _indexedCount,
        ),
      );
      return;
    }

    try {
      final staged = <IndexedFile>[];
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
          await _awaitResume();
          if (_status == ScannerStatus.cancelled) break;
        }

        _seenCount++;
        _bytesSeen += (item['sizeBytes'] as int? ?? 0);

        staged.add(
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
            volumeName: item['volumeName'] as String?,
          ),
        );

        if (staged.length >= 250) {
          await repository.stageFiles(staged);
          _indexedCount += staged.length;
          staged.clear();
          _phaseController.add(
            ScannerPhaseResult(
              phase: 'indexado_${source.kind.name}',
              itemsSeen: _seenCount,
              itemsIndexed: _indexedCount,
            ),
          );
        }
      }

      if (staged.isNotEmpty) {
        await repository.stageFiles(staged);
        _indexedCount += staged.length;
      }
      _phaseController.add(
        ScannerPhaseResult(
          phase: 'indexado_${source.kind.name}',
          itemsSeen: _seenCount,
          itemsIndexed: _indexedCount,
        ),
      );
    } catch (e) {
      _errorCount++;
      // Uma fonte com erro não invalida as restantes. Se a falha for da única
      // fonte disponível, a publicação é evitada porque não há itens lidos.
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

  Future<void> pause() async {
    if (_status == ScannerStatus.scanning) {
      _status = ScannerStatus.paused;
      _statusController.add(_status);
    }
  }

  Future<void> resume() async {
    if (_status == ScannerStatus.paused) {
      _status = ScannerStatus.scanning;
      _statusController.add(_status);
    }
  }

  /// Cancela a análise. A versão publicada conserva-se intacta.
  Future<void> cancel({String? reason}) async {
    if (_status != ScannerStatus.scanning &&
        _status != ScannerStatus.paused) {
      return;
    }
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

  /// Prepara uma nova análise sem apagar a versão publicada.
  Future<void> restart() async {
    if (_status == ScannerStatus.scanning ||
        _status == ScannerStatus.paused) {
      await cancel(reason: 'reiniciado');
    }
    await repository.discardScan();
    _seenCount = 0;
    _indexedCount = 0;
    _errorCount = 0;
    _bytesSeen = 0;
    _status = ScannerStatus.idle;
    _statusController.add(_status);
  }
}

class ScannerException implements Exception {
  final String code;
  final String message;
  const ScannerException(this.code, this.message);
  @override
  String toString() => message;
}
