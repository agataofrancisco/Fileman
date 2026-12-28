import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/review_suggestion.dart';
import 'package:livre/domain/entities/storage_overview.dart';

/// Reparte o espaço usado pelas categorias do Início.
///
/// Cada ficheiro conta uma só vez; o que não foi medido fica em
/// [UsageCategory.other], sempre no fim da lista.
List<CategoryUsage> buildCategoryUsage({
  required List<IndexedFile> files,
  required SpaceStatus space,
  required int? appsBytes,
}) {
  final byCategory = <UsageCategory, List<IndexedFile>>{
    UsageCategory.videos: [],
    UsageCategory.photos: [],
    UsageCategory.whatsapp: [],
    UsageCategory.documents: [],
    UsageCategory.audio: [],
  };
  for (final file in files) {
    if (!_isOnInternalStorage(file)) continue;
    byCategory[_categoryOf(file)]?.add(file);
  }

  final measured = [
    for (final entry in byCategory.entries)
      CategoryUsage(
        category: entry.key,
        bytes: _bytesOf(entry.value),
        fileIds: [for (final file in entry.value) file.id],
      ),
    if (appsBytes != null)
      CategoryUsage(category: UsageCategory.apps, bytes: appsBytes),
  ]..sort((a, b) => b.bytes!.compareTo(a.bytes!));

  final measuredBytes = measured.fold<int>(0, (sum, e) => sum + e.bytes!);
  final otherBytes = space.usedBytes - measuredBytes;
  return [
    ...measured,
    if (appsBytes == null)
      const CategoryUsage(category: UsageCategory.apps, bytes: null),
    CategoryUsage(
      category: UsageCategory.other,
      bytes: otherBytes < 0 ? 0 : otherBytes,
    ),
  ];
}

/// Pastas que ocupam mais espaço, da maior para a menor.
List<FolderUsage> topFolders(Iterable<IndexedFile> files, {int limit = 5}) {
  final groups = <String, List<IndexedFile>>{};
  for (final file in files) {
    final folder = folderOf(file);
    if (folder != null) groups.putIfAbsent(folder, () => []).add(file);
  }
  final folders = [
    for (final entry in groups.entries)
      FolderUsage(
        path: entry.key,
        bytes: _bytesOf(entry.value),
        count: entry.value.length,
      ),
  ]..sort((a, b) => b.bytes.compareTo(a.bytes));
  return folders.take(limit).toList();
}

/// Pasta do ficheiro, ou `null` se o sistema não a indicou.
///
/// O MediaStore dá só a pasta; a leitura completa inclui o nome do ficheiro.
String? folderOf(IndexedFile file) {
  final path = file.relativePath;
  if (path == null) return null;
  final segments = path.split('/').where((part) => part.isNotEmpty).toList();
  if (!path.endsWith('/') &&
      segments.isNotEmpty &&
      segments.last == file.displayName) {
    segments.removeLast();
  }
  return segments.isEmpty ? null : segments.join('/');
}

UsageCategory _categoryOf(IndexedFile file) {
  if (isWhatsappFile(
    sourceKind: file.sourceKind,
    relativePath: file.relativePath,
    displayName: file.displayName,
  )) {
    return UsageCategory.whatsapp;
  }
  return switch (file.mediaKind) {
    MediaKind.video => UsageCategory.videos,
    MediaKind.image => UsageCategory.photos,
    MediaKind.audio => UsageCategory.audio,
    MediaKind.document => UsageCategory.documents,
    MediaKind.other => UsageCategory.other,
  };
}

/// Sem volume conhecido (Android 9 ou anterior), assume o interno.
bool _isOnInternalStorage(IndexedFile file) {
  final volume = file.volumeName;
  if (volume != null) return volume == 'external_primary';
  final uri = file.contentUri;
  return !uri.startsWith('file:') ||
      uri.startsWith('file:///storage/emulated/');
}

int _bytesOf(List<IndexedFile> files) =>
    files.fold(0, (sum, file) => sum + (file.sizeBytes ?? 0));
