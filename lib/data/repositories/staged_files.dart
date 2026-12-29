import 'package:livre/domain/entities/indexed_file.dart';

/// Ficheiros encontrados na análise em curso, sem repetidos.
class StagedFiles {
  final Map<String, IndexedFile> _files = {};

  /// Identidade de cada ficheiro, para achar o repetido sem percorrer a lista.
  final Map<String, String> _idByIdentity = {};

  Iterable<IndexedFile> get values => _files.values;

  int get length => _files.length;

  bool get isNotEmpty => _files.isNotEmpty;

  IndexedFile? operator [](String id) => _files[id];

  /// Entre repetidos fica o da melhor origem.
  void add(IndexedFile file) {
    final identity = fileIdentity(file);
    final existing = _files[_idByIdentity[identity]];
    if (existing != null) {
      if (sourceRank(file) >= sourceRank(existing)) return;
      remove(existing.id);
    }
    remove(file.id);
    _files[file.id] = file;
    _idByIdentity[identity] = file.id;
  }

  void remove(String id) {
    final file = _files.remove(id);
    if (file != null) _idByIdentity.remove(fileIdentity(file));
  }

  void clear() {
    _files.clear();
    _idByIdentity.clear();
  }
}

/// O mesmo valor para o mesmo ficheiro visto por origens diferentes.
String fileIdentity(IndexedFile file) {
  final signature = file.contentSignature?.trim();
  final fingerprint = file.fingerprint?.trim();
  final content = (signature != null && signature.isNotEmpty)
      ? 'sig:$signature'
      : (fingerprint != null && fingerprint.isNotEmpty)
      ? 'fp:$fingerprint'
      : null;

  if (content != null) {
    // A mesma cópia vista por outra fonte tem o mesmo conteúdo e o mesmo
    // caminho/nome. Cópias distintas do mesmo conteúdo (por exemplo em pastas
    // diferentes) continuam a ser entradas separadas para poderem ser
    // revistas como duplicados.
    final path = file.relativePath?.trim();
    final location = path != null && path.isNotEmpty
        ? path
        : file.displayName?.trim() ?? '';
    return location.isEmpty ? content : '$content|at:$location';
  }

  final uri = file.contentUri.trim();
  if (uri.isNotEmpty) return 'uri:$uri';
  return 'id:${file.id}';
}

/// Quanto menor, melhor a origem.
int sourceRank(IndexedFile file) {
  switch (file.sourceKind) {
    case 'whatsapp_media':
    case 'whatsapp':
      return 0;
    case 'media_store':
    case 'mediastore':
      return 1;
    case 'shared_storage_all_files':
    case 'all_files':
      return 2;
    case 'saf':
      return 3;
    default:
      return 4;
  }
}
