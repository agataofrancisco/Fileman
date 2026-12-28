import 'package:livre/domain/entities/indexed_file.dart';

/// Grupos de sugestões apresentados em **Para rever**.
enum SuggestionKind {
  whatsapp,
  receipts,
  largeVideos,
  screenshots,
  duplicates,
  largeFiles,
}

/// Uma sugestão explicável: motivo, dimensão observada e itens concretos.
class ReviewSuggestion {
  final String id;
  final SuggestionKind kind;
  final String title;
  final String reason;
  final int count;
  final int bytes;
  final List<String> fileIds;

  const ReviewSuggestion({
    required this.id,
    required this.kind,
    required this.title,
    required this.reason,
    required this.count,
    required this.bytes,
    this.fileIds = const [],
  });

  bool get isEmpty => count == 0;
}

/// Panorama usado pelo Início.
class ReviewOverview {
  final List<ReviewSuggestion> suggestions;
  final int totalFiles;
  final int totalBytes;
  final int whatsappCount;
  final int whatsappBytes;
  final DateTime? publishedAt;

  const ReviewOverview({
    required this.suggestions,
    required this.totalFiles,
    required this.totalBytes,
    required this.whatsappCount,
    required this.whatsappBytes,
    required this.publishedAt,
  });

  bool get hasPublishedSnapshot => publishedAt != null;

  ReviewSuggestion? suggestionFor(SuggestionKind kind) {
    for (final suggestion in suggestions) {
      if (suggestion.kind == kind) return suggestion;
    }
    return null;
  }
}

bool looksLikeScreenshot(IndexedFile file) {
  final haystack = '${file.displayName ?? ''} ${file.relativePath ?? ''}'
      .toLowerCase();
  return const [
    'screenshot',
    'screencap',
    'captura',
    'ecrã',
    'ecra',
  ].any(haystack.contains);
}

bool isWhatsappFile({
  String? sourceKind,
  String? relativePath,
  String? displayName,
}) {
  final kind = sourceKind?.toLowerCase() ?? '';
  if (kind == 'whatsapp_media' || kind == 'whatsapp') return true;
  final path = relativePath?.toLowerCase() ?? '';
  if (path.contains('whatsapp')) return true;
  final name = displayName?.toLowerCase() ?? '';
  return name.contains('whatsapp');
}
