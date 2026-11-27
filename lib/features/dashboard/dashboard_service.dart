import 'dart:async';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/storage_source.dart';
import 'package:livre/domain/entities/storage_usage.dart';

/// Serviço do dashboard — agrega dados reais do repositório e do scanner.
class DashboardService {
  final StorageInventoryRepositoryImpl repository;

  DashboardService(this.repository);

  /// Obtém volumes de armazenamento (do repositório; em futuro via native).
  Future<List<VolumeSummary>> getVolumeSummaries() async {
    final volumes = await repository.listVolumes();
    return volumes.map((v) {
      final total = v.totalBytes ?? 0;
      final free = v.freeBytes ?? 0;
      final used = total - free;
      return VolumeSummary(
        volumeId: v.id,
        displayName: v.displayName,
        totalBytes: total,
        usedBytes: used > 0 ? used : 0,
        freeBytes: free,
        percentUsed: total > 0 ? (used / total) : 0.0,
      );
    }).toList();
  }

  /// Agrupa ficheiros indexados por categoria para o dashboard.
  Future<List<StorageUsage>> getUsageByCategory() async {
    final files = await repository.queryFiles(limit: 10000);
    final totalBytes = files.fold<int>(0, (sum, f) => sum + (f.sizeBytes ?? 0));

    final byCategory = <FileCategory, StorageUsage>{};
    for (final cat in FileCategory.values) {
      byCategory[cat] = StorageUsage(
        category: cat.name,
        label: cat.label,
        fileCount: 0,
        totalBytes: 0,
        percentOfTotal: 0.0,
        icon: cat.icon,
      );
    }

    for (final file in files) {
      final cat = _categorizeFile(file);
      final current = byCategory[cat]!;
      byCategory[cat] = StorageUsage(
        category: current.category,
        label: current.label,
        fileCount: current.fileCount + 1,
        totalBytes: current.totalBytes + (file.sizeBytes ?? 0),
        percentOfTotal: totalBytes > 0
            ? (current.totalBytes + (file.sizeBytes ?? 0)) / totalBytes
            : 0.0,
        icon: cat.icon,
      );
    }

    // Ordenar por totalBytes decrescente
    final result = byCategory.values.toList()
      ..sort((a, b) => b.totalBytes.compareTo(a.totalBytes));
    return result;
  }

  /// Número total de ficheiros indexados.
  Future<int> getIndexedCount() async {
    return repository.fileCount;
  }

  /// Cobertura da análise: percentual de fontes com permissão concedida.
  Future<double> getCoveragePercent() async {
    final sources = await repository.listSources();
    if (sources.isEmpty) return 0.0;
    final granted = sources.where((s) => s.permissionState == PermissionState.granted).length;
    return granted / sources.length;
  }

  /// Contagem de duplicados exatos (place holder até change 04).
  Future<int> getDuplicateCount() async {
    // Em produção, consultar tabela de grupos de duplicados
    return 0;
  }

  FileCategory _categorizeFile(IndexedFile file) {
    // Usar sourceKind para WhatsApp
    if (file.sourceKind == 'whatsapp_media') {
      return FileCategory.whatsapp;
    }
    // Usar mediaKind
    switch (file.mediaKind) {
      case MediaKind.image: return FileCategory.images;
      case MediaKind.video: return FileCategory.videos;
      case MediaKind.audio: return FileCategory.audio;
      case MediaKind.document: return FileCategory.documents;
      case MediaKind.other:
        final mime = file.mime ?? '';
        if (mime.contains('image')) return FileCategory.images;
        if (mime.contains('video')) return FileCategory.videos;
        if (mime.contains('audio')) return FileCategory.audio;
        return FileCategory.documents;
    }
  }
}
