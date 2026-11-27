import 'dart:async';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/duplicate_group.dart';

/// Resultado da detecção de duplicados.
class DuplicateDetectionResult {
  final List<DuplicateGroup> exactGroups;
  final List<DuplicateGroup> similarGroups;
  final int totalCandidates;
  final int potentialSavingsBytes;

  DuplicateDetectionResult({
    required this.exactGroups,
    required this.similarGroups,
    required this.totalCandidates,
    required this.potentialSavingsBytes,
  });
}

/// Serviço de detecção de duplicados.
///
/// Estratégia:
/// 1. Pré-agrupar por sizeBytes (reduz candidatos drasticamente)
/// 2. Hash parcial (primeiros 64 KB) para filtrar candidatos
/// 3. Hash completo SHA-256 apenas em candidatos com hash parcial igual
/// 4. Nunca declarar duplicado exato por pHash ou nome
class DuplicateDetectorService {
  final StorageInventoryRepositoryImpl repository;
  static const int _partialHashSize = 64 * 1024; // 64 KB

  DuplicateDetectorService(this.repository);

  /// Detecta duplicados exatos entre ficheiros indexados.
  /// Retorna grupos organizados, com bytes potencialmente poupáveis.
  Future<DuplicateDetectionResult> detectExactDuplicates() async {
    final files = await _getAllIndexedFiles();
    if (files.isEmpty) {
      return DuplicateDetectionResult(
        exactGroups: [],
        similarGroups: [],
        totalCandidates: 0,
        potentialSavingsBytes: 0,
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
    final sizeCandidates = bySize.entries.where((e) => e.value.length > 1).toList();

    // 2. Hash parcial para filtrar
    final partialCandidates = <List<IndexedFile>>[];
    for (final entry in sizeCandidates) {
      final partialByHash = <String, List<IndexedFile>>{};
      for (final file in entry.value) {
        try {
          final partialHash = await _partialHash(file.contentUri);
          partialByHash.putIfAbsent(partialHash, () => []).add(file);
        } catch (_) {
          // Ficheiro ilegível — ignorar para detecção
        }
      }
      // Manter grupos com mesmo hash parcial
      partialCandidates.addAll(
        partialByHash.values.where((v) => v.length > 1),
      );
    }

    // 3. Hash completo SHA-256 para validar candidatos
    final exactGroups = <DuplicateGroup>[];
    int totalCandidates = 0;
    int potentialSavings = 0;

    for (final group in partialCandidates) {
      final fullByHash = <String, List<IndexedFile>>{};
      for (final file in group) {
        try {
          final fullHash = await _fullHash(file.contentUri);
          fullByHash.putIfAbsent(fullHash, () => []).add(file);
        } catch (_) {
          // Ignorar ficheiros ilegíveis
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
          id: 'dup_${entry.hashCode}',
          kind: DuplicateKind.exact,
          fileIds: filesInGroup.map((f) => f.id).toList(),
          candidateSavingsBytes: savings,
          verified: true, // hash completo SHA-256 válido
        ));
      }
    }

    // Ordenar por maior economia primeiro
    exactGroups.sort((a, b) => b.candidateSavingsBytes.compareTo(a.candidateSavingsBytes));

    return DuplicateDetectionResult(
      exactGroups: exactGroups,
      similarGroups: [], // similar (pHash) não implementado no MVP por segurança
      totalCandidates: totalCandidates,
      potentialSavingsBytes: potentialSavings,
    );
  }

  /// Hash parcial (primeiros _partialHashSize bytes) para reduzir I/O.
  Future<String> _partialHash(String uri) async {
    final file = File(uri);
    if (!await file.exists()) return '';
    final raf = file.openRead();
    final bytes = <int>[];
    int read = 0;
    await for (final chunk in raf) {
      bytes.addAll(chunk);
      read += chunk.length;
      if (read >= _partialHashSize) break;
    }
    return sha256.convert(bytes).toString();
  }

  /// Hash completo SHA-256 do ficheiro (streaming, sem carregar tudo na RAM).
  Future<String> _fullHash(String uri) async {
    final file = File(uri);
    if (!await file.exists()) return '';
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  /// Obtém todos os ficheiros indexados (sem limite para detecção completa).
  Future<List<IndexedFile>> _getAllIndexedFiles() async {
    // Consultar em lotes para não materializar tudo na RAM de uma vez
    final all = <IndexedFile>[];
    int offset = 0;
    const limit = 1000;
    while (true) {
      final batch = await repository.queryFiles(limit: limit, offset: offset);
      if (batch.isEmpty) break;
      all.addAll(batch.cast<IndexedFile>());
      offset += limit;
      if (batch.length < limit) break;
    }
    return all;
  }

  /// Retorna os ficheiros de um grupo para seleção no UI.
  Future<List<IndexedFile>> getFilesForGroup(DuplicateGroup group) async {
    final result = <IndexedFile>[];
    for (final id in group.fileIds) {
      final file = await _getFileById(id);
      if (file != null) result.add(file);
    }
    return result;
  }

  Future<IndexedFile?> _getFileById(String id) async {
    // Query por ID não é suportada diretamente; filtrar em memória
    // Em produção, adicionar getFile por ID ao repositório
    final files = await repository.queryFiles(limit: 10000);
    return files.firstWhere((f) => f.id == id, orElse: () => throw StateError('não encontrado'));
  }

  /// Sugere qual ficheiro manter em um grupo (maior resolução/qualidade, depois mais recente).
  IndexedFile suggestKeep(List<IndexedFile> files) {
    files.sort((a, b) {
      // Maior resolução primeiro
      final aRes = (a.width ?? 0) * (a.height ?? 0);
      final bRes = (b.width ?? 0) * (b.height ?? 0);
      if (aRes != bRes) return bRes.compareTo(aRes);
      // Depois mais recente
      final aDate = a.modifiedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bDate = b.modifiedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bDate.compareTo(aDate);
    });
    return files.first;
  }
}
