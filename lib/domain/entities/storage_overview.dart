const int _gigabyte = 1000000000;

/// Espaço do armazenamento interno face ao que se recomenda manter livre.
class SpaceStatus {
  final int totalBytes;
  final int freeBytes;

  const SpaceStatus({required this.totalBytes, required this.freeBytes});

  /// 15% da capacidade.
  int get recommendedFreeBytes => (totalBytes * 15 + 99) ~/ 100;

  /// Recomendação arredondada para cima ao GB, para mostrar.
  int get recommendedDisplayBytes => _ceilToGigabyte(recommendedFreeBytes);

  bool get isComfortable => freeBytes >= recommendedFreeBytes;

  /// Quanto falta libertar, arredondado para cima ao GB; zero com folga.
  int get missingBytes =>
      isComfortable ? 0 : _ceilToGigabyte(recommendedFreeBytes - freeBytes);

  int get usedBytes => (totalBytes - freeBytes).clamp(0, totalBytes);

  static int _ceilToGigabyte(int bytes) =>
      (bytes + _gigabyte - 1) ~/ _gigabyte * _gigabyte;
}

enum UsageCategory { apps, videos, photos, whatsapp, documents, audio, other }

class CategoryUsage {
  final UsageCategory category;

  /// `null` quando não foi possível medir; nunca zero nesse caso.
  final int? bytes;
  final List<String> fileIds;

  const CategoryUsage({
    required this.category,
    required this.bytes,
    this.fileIds = const [],
  });
}

class FolderUsage {
  final String path;
  final int bytes;
  final int count;

  const FolderUsage({
    required this.path,
    required this.bytes,
    required this.count,
  });
}
