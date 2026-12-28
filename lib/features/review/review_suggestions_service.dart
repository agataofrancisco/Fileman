import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/review_suggestion.dart';
import 'package:livre/features/cleanup/media_cleanup_builder.dart';

/// Constrói os grupos explicáveis de **Para rever** a partir do índice local.
///
/// As sugestões são determinísticas, funcionam offline e nunca removem nada.
/// Só aparecem grupos com itens verificáveis; quando não existe nenhum, o
/// Início encaminha para a biblioteca em vez de mostrar uma limpeza vazia.
class ReviewSuggestionsService {
  static const int largeVideoThresholdBytes = 100 * 1024 * 1024;

  final StorageInventoryRepositoryImpl repository;

  ReviewSuggestionsService(this.repository);

  Future<ReviewOverview> build({DateTime? now}) async {
    final files = await repository.queryFiles();
    final reference = now ?? DateTime.now();

    final whatsapp = files
        .where(
          (file) => isWhatsappFile(
            sourceKind: file.sourceKind,
            relativePath: file.relativePath,
            displayName: file.displayName,
          ),
        )
        .toList();

    final suggestions = <ReviewSuggestion>[
      ReviewSuggestion(
        id: 'whatsapp',
        kind: SuggestionKind.whatsapp,
        title: 'WhatsApp',
        reason: whatsapp.isEmpty
            ? 'Sem média acessível nesta análise'
            : 'Média acessível, organizada por tipo e mês',
        count: whatsapp.length,
        bytes: _bytesOf(whatsapp),
        fileIds: whatsapp.map((file) => file.id).toList(),
      ),
    ];

    suggestions.addAll(_receiptSuggestions(files, reference));
    suggestions.addAll(_largeVideoSuggestions(files));
    suggestions.addAll(_screenshotSuggestions(files));
    suggestions.addAll(_verifiedDuplicateSuggestions(files));

    return ReviewOverview(
      suggestions: suggestions,
      totalFiles: files.length,
      totalBytes: _bytesOf(files),
      whatsappCount: whatsapp.length,
      whatsappBytes: _bytesOf(whatsapp),
      publishedAt: repository.publishedAt,
    );
  }

  List<ReviewSuggestion> _receiptSuggestions(
    List<IndexedFile> files,
    DateTime now,
  ) {
    final receipts = groupByType(
      files,
      repository.receipts,
      CleanupScope.allReceipts,
    )[CleanupType.receipts]!;
    final old = [
      for (final item in receipts)
        if (item.date != null && !isRecent(item.date!, now)) item,
    ];
    if (old.isEmpty) return const [];
    return [
      ReviewSuggestion(
        id: 'receipts',
        kind: SuggestionKind.receipts,
        title: 'Comprovativos com mais de 6 meses',
        reason: 'Do mais velho para o mais novo',
        count: old.length,
        bytes: bytesOf(old),
        fileIds: [for (final item in old) item.file.id],
      ),
    ];
  }

  List<ReviewSuggestion> _largeVideoSuggestions(List<IndexedFile> files) {
    final videos = files
        .where(
          (file) =>
              !file.protected &&
              file.mediaKind == MediaKind.video &&
              (file.sizeBytes ?? 0) >= largeVideoThresholdBytes,
        )
        .toList()
      ..sort((a, b) => (b.sizeBytes ?? 0).compareTo(a.sizeBytes ?? 0));
    if (videos.isEmpty) return const [];
    return [
      ReviewSuggestion(
        id: 'large_videos',
        kind: SuggestionKind.largeVideos,
        title: 'Vídeos grandes',
        reason: 'Vídeos com mais de 100 MB',
        count: videos.length,
        bytes: _bytesOf(videos),
        fileIds: videos.map((file) => file.id).toList(),
      ),
    ];
  }

  List<ReviewSuggestion> _screenshotSuggestions(List<IndexedFile> files) {
    final screenshots = files
        .where(
          (file) =>
              !file.protected &&
              file.mediaKind == MediaKind.image &&
              looksLikeScreenshot(file),
        )
        .toList()
      ..sort((a, b) => (b.sizeBytes ?? 0).compareTo(a.sizeBytes ?? 0));
    if (screenshots.isEmpty) return const [];
    return [
      ReviewSuggestion(
        id: 'screenshots',
        kind: SuggestionKind.screenshots,
        title: 'Capturas de ecrã',
        reason: 'Imagens de ecrã encontradas no armazenamento',
        count: screenshots.length,
        bytes: _bytesOf(screenshots),
        fileIds: screenshots.map((file) => file.id).toList(),
      ),
    ];
  }

  /// Só sugere duplicados com identidade de conteúdo verificada (assinatura ou
  /// impressão digital calculada). Tamanho ou nome iguais não bastam.
  List<ReviewSuggestion> _verifiedDuplicateSuggestions(List<IndexedFile> files) {
    final groups = <String, List<IndexedFile>>{};
    for (final file in files) {
      if (file.protected) continue;
      final signature = file.contentSignature?.trim();
      final fingerprint = file.fingerprint?.trim();
      final key = (signature != null && signature.isNotEmpty)
          ? 'sig:$signature'
          : (fingerprint != null && fingerprint.isNotEmpty)
          ? 'fp:$fingerprint'
          : null;
      if (key == null) continue;
      groups.putIfAbsent(key, () => []).add(file);
    }

    final duplicates = groups.values.where((group) => group.length > 1).toList();
    if (duplicates.isEmpty) return const [];

    final redundantCount = duplicates.fold<int>(
      0,
      (sum, group) => sum + group.length - 1,
    );
    var redundantBytes = 0;
    final ids = <String>[];
    for (final group in duplicates) {
      final size = group.first.sizeBytes ?? 0;
      redundantBytes += size * (group.length - 1);
      ids.addAll(group.map((file) => file.id));
    }

    return [
      ReviewSuggestion(
        id: 'duplicates',
        kind: SuggestionKind.duplicates,
        title: 'Duplicados',
        reason: 'Conteúdo verificado idêntico; manter uma cópia',
        count: redundantCount,
        bytes: redundantBytes,
        fileIds: ids,
      ),
    ];
  }

  int _bytesOf(List<IndexedFile> files) =>
      files.fold(0, (sum, file) => sum + (file.sizeBytes ?? 0));
}
