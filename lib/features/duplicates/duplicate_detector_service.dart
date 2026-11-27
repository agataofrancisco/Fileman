import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/duplicate_group.dart';
import 'package:livre/features/scanner/storage_service.dart';

/// Resultado da detecção de duplicados.
class DuplicateDetectionResult {
  final List<DuplicateGroup> exactGroups;
  final List<DuplicateGroup> similarGroups;
  final int totalCandidates;
  final int potentialSavingsBytes;
  final int filesConsidered;
  final int unreadableFiles;

  DuplicateDetectionResult({
    required this.exactGroups,
    required this.similarGroups,
    required this.totalCandidates,
    required this.potentialSavingsBytes,
    this.filesConsidered = 0,
    this.unreadableFiles = 0,
  });
}

/// Serviço de detecção de duplicados.
///
/// Estratégia:
/// 1. Pré-agrupar por sizeBytes (reduz candidatos drasticamente)
/// 2. Hash parcial (primeiros 64 KB) via ContentResolver para filtrar
/// 3. Hash completo SHA-256 streaming apenas em candidatos com hash parcial igual
/// 4. Nunca declarar duplicado exato por pHash, nome ou data
///
/// Os ficheiros nunca são eliminados por este serviço. A decisão é do
/// utilizador no ecrã de revisão.
class DuplicateDetectorService {
  final StorageInventoryRepositoryImpl repository;
  static const int _partialHashSize = 64 * 1024; // 64 KB

  DuplicateDetectorService(this.repository);

  /// Detecta duplicados exatos entre ficheiros indexados.
  Future<DuplicateDetectionResult> detectExactDuplicates({
    void Function(int done, int total)? onProgress,
  }) async {
    final files = await _getAllIndexedFiles();
    if (files.isEmpty) {
      return DuplicateDetectionResult(
        exactGroups: [],
        similarGroups: [],
        totalCandidates: 0,
        potentialSavingsBytes: 0,
        filesConsidered: 0,
      );
    }

    // 1. Pré-agrupar por tamanho (apenas ficheiros com tamanho > 0)
    final bySize = <int, List<IndexedFile>>{};
    for (final file in files) {
      final size = file.sizeBytes;
      if (size == null || size == 0 || file.protected) continue;
      bySize.putIfAbsent(size, () => []).add(file);
    }

    // Manter apenas grupos com mais de 1 ficheiro do mesmo tamanho
    final sizeCandidates =
        bySize.entries.where((e) => e.value.length > 1).toList();

    // Total de hashes parciais a calcular (para progresso honesto)
    final totalPartialHashes = sizeCandidates.fold<int>(
      0,
      (sum, entry) => sum + entry.value.length,
    );
    var partialDone = 0;
    var unreadable = 0;

    // 2. Hash parcial para filtrar
    final partialCandidates = <List<IndexedFile>>[];
    for (final entry in sizeCandidates) {
      final partialByHash = <String, List<IndexedFile>>{};
      for (final file in entry.value) {
        try {
          final result = await StorageService.hashFile(
            uri: file.contentUri,
            maxBytes: _partialHashSize,
          );
          final hash = result['hash'] as String?;
          if (hash == null || hash.isEmpty) {
            unreadable++;
          } else {
            partialByHash.putIfAbsent(hash, () => []).add(file);
          }
        } catch (_) {
          unreadable++;
        }
        partialDone++;
        onProgress?.call(partialDone, totalPartialHashes);
      }
      // Manter grupos com mesmo hash parcial
      partialCandidates.addAll(
        partialByHash.values.where((v) => v.length > 1),
      );
    }

    // 3. Hash completo SHA-256 para validar candidatos
    final exactGroups = <DuplicateGroup>[];
    var totalCandidates = 0;
    var potentialSavings = 0;

    for (final group in partialCandidates) {
      final fullByHash = <String, List<IndexedFile>>{};
      for (final file in group) {
        try {
          final result = await StorageService.hashFile(
            uri: file.contentUri,
          );
          final hash = result['hash'] as String?;
          if (hash == null || hash.isEmpty) {
            unreadable++;
          } else {
            fullByHash.putIfAbsent(hash, () => []).add(file);
          }
        } catch (_) {
          unreadable++;
        }
      }

      for (final entry in fullByHash.entries) {
        final filesInGroup = entry.value;
        if (filesInGroup.length < 2) continue;

        totalCandidates += filesInGroup.length;
        final size = filesInGroup.first.sizeBytes ?? 0;
        // Bytes poupáveis = tamanho * (n-1) — manter um exemplar
        final savings = size * (filesInGroup.length - 1);
        potentialSavings += savings;

        exactGroups.add(DuplicateGroup(
          id: 'sha256_${entry.key}',
          kind: DuplicateKind.exact,
          fileIds: filesInGroup.map((f) => f.id).toList(),
          candidateSavingsBytes: savings,
          verified: true, // hash completo SHA-256 válido
        ));
      }
    }

    // Ordenar por maior economia primeiro
    exactGroups.sort(
      (a, b) => b.candidateSavingsBytes.compareTo(a.candidateSavingsBytes),
    );

    return DuplicateDetectionResult(
      exactGroups: exactGroups,
      similarGroups: const [], // similar (pHash) não implementado por segurança
      totalCandidates: totalCandidates,
      potentialSavingsBytes: potentialSavings,
      filesConsidered: files.length,
      unreadableFiles: unreadable,
    );
  }

  /// Obtém todos os ficheiros indexados em lotes.
  Future<List<IndexedFile>> _getAllIndexedFiles() async {
    final all = <IndexedFile>[];
    var offset = 0;
    const limit = 1000;
    while (true) {
      final batch = await repository.queryFiles(limit: limit, offset: offset);
      if (batch.isEmpty) break;
      all.addAll(batch);
      offset += batch.length;
      if (batch.length < limit) break;
    }
    return all;
  }

  /// Retorna os ficheiros de um grupo para seleção no UI.
  Future<List<IndexedFile>> getFilesForGroup(DuplicateGroup group) async {
    final result = <IndexedFile>[];
    for (final id in group.fileIds) {
      final file = await repository.getFile(id);
      if (file != null) result.add(file);
    }
    return result;
  }

  /// Sugere qual ficheiro manter em um grupo.
  ///
  /// Prioridade: maior resolução, depois data mais recente, depois nome.
  /// Não altera a lista recebida.
  IndexedFile suggestKeep(List<IndexedFile> files) {
    final sorted = [...files];
    sorted.sort((a, b) {
      final aRes = (a.width ?? 0) * (a.height ?? 0);
      final bRes = (b.width ?? 0) * (b.height ?? 0);
      if (aRes != bRes) return bRes.compareTo(aRes);
      final aDate = a.modifiedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bDate = b.modifiedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      if (aDate != bDate) return bDate.compareTo(aDate);
      return (a.displayName ?? '').compareTo(b.displayName ?? '');
    });
    return sorted.first;
  }
}
