import 'package:livre/features/scanner/storage_service.dart';

/// Filtro de tipo de média no gestor do WhatsApp.
enum WhatsappMediaFilter { all, images, videos, audio, documents }

/// Ordenação dos ficheiros dentro de cada pasta.
enum WhatsappSort { sizeDesc, dateDesc, nameAsc }

extension WhatsappMediaFilterLabel on WhatsappMediaFilter {
  String get label {
    switch (this) {
      case WhatsappMediaFilter.all:
        return 'Tudo';
      case WhatsappMediaFilter.images:
        return 'Imagens';
      case WhatsappMediaFilter.videos:
        return 'Vídeos';
      case WhatsappMediaFilter.audio:
        return 'Áudio';
      case WhatsappMediaFilter.documents:
        return 'Documentos';
    }
  }
}

/// Item de média do WhatsApp (ficheiro, não pasta).
class WhatsappMediaItem {
  final String id;
  final String uri;
  final String displayName;
  final String? mime;
  final String? relativePath;
  final String? folderPath;
  final int sizeBytes;
  final DateTime? modifiedAt;
  final String mediaKind;
  final bool isDirectory;
  final bool fromSaf;
  final bool sizeKnown;

  const WhatsappMediaItem({
    required this.id,
    required this.uri,
    required this.displayName,
    this.mime,
    this.relativePath,
    this.folderPath,
    required this.sizeBytes,
    this.modifiedAt,
    required this.mediaKind,
    this.isDirectory = false,
    this.fromSaf = false,
    this.sizeKnown = true,
  });

  bool get isImage =>
      mediaKind == 'image' || (mime?.startsWith('image/') ?? false);
  bool get isVideo =>
      mediaKind == 'video' || (mime?.startsWith('video/') ?? false);
  bool get isAudio =>
      mediaKind == 'audio' || (mime?.startsWith('audio/') ?? false);
  bool get isDocument => !isImage && !isVideo && !isAudio;
}

/// Pasta da árvore de média do WhatsApp.
class WhatsappFolder {
  final String name;
  final String path;
  final List<WhatsappFolder> children;
  final List<WhatsappMediaItem> files;
  final int totalBytes;
  final int fileCount;
  final DateTime? latestModified;

  const WhatsappFolder({
    required this.name,
    required this.path,
    required this.children,
    required this.files,
    required this.totalBytes,
    required this.fileCount,
    this.latestModified,
  });

  bool get hasChildren => children.isNotEmpty;

  /// Todos os ficheiros desta pasta e subpastas (para selecionar em lote).
  List<WhatsappMediaItem> get allFiles {
    final result = <WhatsappMediaItem>[...files];
    for (final child in children) {
      result.addAll(child.allFiles);
    }
    return result;
  }
}

/// Fotografia do estado da média do WhatsApp acessível.
class WhatsappMediaSnapshot {
  final List<WhatsappFolder> folders;
  final int totalItems;
  final int totalBytes;
  final int filteredOut;
  final int unknownSizeItems;
  final bool truncated;
  final bool fromSaf;
  final String rootLabel;
  final List<String> notes;

  const WhatsappMediaSnapshot({
    required this.folders,
    required this.totalItems,
    required this.totalBytes,
    required this.filteredOut,
    required this.unknownSizeItems,
    required this.truncated,
    required this.fromSaf,
    required this.rootLabel,
    required this.notes,
  });

  bool get isEmpty => folders.isEmpty || totalItems == 0;

  /// Procura uma pasta pelo caminho estável (ex.: "WhatsApp Images/Sent").
  WhatsappFolder? findFolder(String path) {
    if (path.isEmpty) return null;
    final parts = path.split('/');
    var candidates = folders;
    WhatsappFolder? current;
    for (final part in parts) {
      current = null;
      for (final candidate in candidates) {
        if (candidate.name == part) {
          current = candidate;
          break;
        }
      }
      if (current == null) return null;
      candidates = current.children;
    }
    return current;
  }
}

class _MutableNode {
  final String name;
  final String path;
  final Map<String, _MutableNode> children = {};
  final List<WhatsappMediaItem> files = [];

  _MutableNode({required this.name, required this.path});
}

/// Serviço de leitura da média do WhatsApp.
///
/// Fonte principal: MediaStore (funciona sem permissões especiais de pasta e
/// foi validado no dispositivo de teste). Fonte alternativa: SAF, em que o
/// utilizador escolhe explicitamente a pasta WhatsApp Media.
///
/// A Espaceiro não lê conversas, mensagens, bases de dados nem /Android/data.
class WhatsappMediaService {
  /// Carrega a média do WhatsApp via MediaStore.
  Future<WhatsappMediaSnapshot> loadFromMediaStore({
    WhatsappMediaFilter filter = WhatsappMediaFilter.all,
    int minSizeBytes = 0,
    DateTime? modifiedAfter,
    DateTime? modifiedBefore,
    WhatsappSort sort = WhatsappSort.sizeDesc,
    void Function(int listed)? onProgress,
  }) async {
    final raw = <Map<String, dynamic>>[];
    var truncated = false;

    if (await StorageService.isManageExternalStorageGranted()) {
      await for (final item in StorageService.queryAllSharedFiles()) {
        if (_isWhatsapp(item)) {
          raw.add(item);
          onProgress?.call(raw.length);
        }
      }
    } else {
      final mediaTypes = filter == WhatsappMediaFilter.all
          ? const ['image', 'video', 'audio', 'document']
          : [_mediaTypeForFilter(filter)!];
      for (final mediaType in mediaTypes) {
        try {
          await for (final item in StorageService.queryMediaPages(
            mediaTypes: [mediaType],
            whatsappOnly: true,
          )) {
            raw.add(item);
            onProgress?.call(raw.length);
          }
        } catch (_) {
          // Um tipo sem permissão não impede a leitura das restantes coleções.
          if (mediaType == 'document') truncated = true;
        }
      }
    }

    final seen = <String>{};
    final root = _MutableNode(name: '', path: '');
    var included = 0;
    var filteredOut = 0;
    var unknownSize = 0;

    for (final map in raw) {
      final uri = (map['uri'] as String?) ?? '';
      if (uri.isEmpty || !seen.add(uri)) continue;
      if (!_isWhatsapp(map)) continue;

      final item = _itemFromMediaStore(map);
      if (!_matchesFilter(item, filter) ||
          item.sizeBytes < minSizeBytes ||
          _outsideDateRange(item, modifiedAfter, modifiedBefore)) {
        filteredOut++;
        continue;
      }
      if (!item.sizeKnown) unknownSize++;

      final segments = WhatsappMediaService.folderSegmentsForPath(
        item.relativePath,
        map['bucket'] as String?,
      );
      _insert(root, segments, item);
      included++;
    }

    final folders = _freezeRoot(root, sort);
    final totalBytes = folders.fold<int>(
      0,
      (sum, folder) => sum + folder.totalBytes,
    );

    return WhatsappMediaSnapshot(
      folders: folders,
      totalItems: included,
      totalBytes: totalBytes,
      filteredOut: filteredOut,
      unknownSizeItems: unknownSize,
      truncated: truncated,
      fromSaf: false,
      rootLabel: 'WhatsApp — MediaStore',
      notes: _buildNotes(
        fromSaf: false,
        truncated: truncated,
        filteredOut: filteredOut,
        unknownSize: unknownSize,
      ),
    );
  }

  /// Carrega a média de uma pasta escolhida via SAF (ex.: WhatsApp Media).
  ///
  /// Percorre todas as páginas da árvore escolhida. Há um limite de profundidade
  /// defensivo para evitar ciclos ou providers SAF malformados.
  Future<WhatsappMediaSnapshot> loadFromSaf({
    required String treeUri,
    WhatsappMediaFilter filter = WhatsappMediaFilter.all,
    int minSizeBytes = 0,
    DateTime? modifiedAfter,
    DateTime? modifiedBefore,
    WhatsappSort sort = WhatsappSort.sizeDesc,
    int maxDepth = 32,
    void Function(int listed)? onProgress,
  }) async {
    final root = _MutableNode(name: '', path: '');
    final visited = <String>{};
    var listed = 0;
    var included = 0;
    var filteredOut = 0;
    var unknownSize = 0;
    var truncated = false;

    Future<void> walk(String? parentUri, List<String> path, int depth) async {
      if (truncated) return;
      if (depth > maxDepth) {
        truncated = true;
        return;
      }
      if (parentUri != null && !visited.add(parentUri)) return;

      const pageSize = 250;
      var offset = 0;
      while (true) {
        List<Map<String, dynamic>> docs;
        try {
          docs = await StorageService.safListChildren(
            treeUri: treeUri,
            parentDocumentUri: parentUri,
            limit: pageSize,
            offset: offset,
          );
        } catch (_) {
          truncated = true;
          return;
        }

        for (final doc in docs) {
          final name = (doc['displayName'] as String?) ?? 'sem nome';
          final isDirectory = doc['isDirectory'] == true;
          final docUri = (doc['uri'] as String?) ?? '';

          if (isDirectory) {
            await walk(docUri, [...path, name], depth + 1);
          } else {
            listed++;
            onProgress?.call(listed);

            final item = _itemFromSaf(doc, [...path, name]);
            if (!_matchesFilter(item, filter) ||
                item.sizeBytes < minSizeBytes ||
                _outsideDateRange(item, modifiedAfter, modifiedBefore)) {
              filteredOut++;
              continue;
            }
            if (!item.sizeKnown) unknownSize++;
            _insert(root, [...path, name], item);
            included++;
          }
        }
        if (docs.length < pageSize) break;
        offset += docs.length;
      }
    }

    await walk(null, const [], 0);

    final folders = _freezeRoot(root, sort);
    final totalBytes = folders.fold<int>(
      0,
      (sum, folder) => sum + folder.totalBytes,
    );

    return WhatsappMediaSnapshot(
      folders: folders,
      totalItems: included,
      totalBytes: totalBytes,
      filteredOut: filteredOut,
      unknownSizeItems: unknownSize,
      truncated: truncated,
      fromSaf: true,
      rootLabel: 'Pasta selecionada — SAF',
      notes: _buildNotes(
        fromSaf: true,
        truncated: truncated,
        filteredOut: filteredOut,
        unknownSize: unknownSize,
        listed: listed,
      ),
    );
  }

  List<String> _buildNotes({
    required bool fromSaf,
    required bool truncated,
    required int filteredOut,
    required int unknownSize,
    int listed = 0,
  }) {
    final notes = <String>[
      'A Espaceiro só vê a média que o Android indexou e que as permissões '
          'permitem. Conversas, mensagens e bases de dados do WhatsApp não '
          'são acedidas.',
    ];
    if (fromSaf) {
      notes.add(
        'Tamanhos calculados a partir de $listed ficheiro(s) listados via SAF. '
        'Pode haver itens não contabilizados.',
      );
    }
    if (truncated) {
      notes.add(
        fromSaf
            ? 'Alguns itens não puderam ser lidos pelo provedor SAF. Verifica a '
                  'permissão e tenta selecionar uma pasta mais específica.'
            : 'A coleção de documentos não pôde ser lida com as permissões atuais. '
                  'Escolhe a pasta pelo seletor SAF para ampliar a cobertura.',
      );
    }
    if (filteredOut > 0) {
      notes.add('$filteredOut item(ns) ocultado(s) pelos filtros ativos.');
    }
    if (unknownSize > 0) {
      notes.add(
        '$unknownSize item(ns) sem tamanho reportado pelo sistema; os totais '
        'podem estar subestimados.',
      );
    }
    return notes;
  }

  bool _isWhatsapp(Map<String, dynamic> map) {
    final sourceKind = (map['sourceKind'] as String?) ?? '';
    final relative = ((map['relativePath'] as String?) ?? '').toLowerCase();
    final bucket = ((map['bucket'] as String?) ?? '').toLowerCase();
    final name = ((map['displayName'] as String?) ?? '').toLowerCase();
    return sourceKind == 'whatsapp_media' ||
        sourceKind == 'whatsapp' ||
        relative.contains('whatsapp') ||
        bucket.contains('whatsapp') ||
        name.contains('whatsapp');
  }

  WhatsappMediaItem _itemFromMediaStore(Map<String, dynamic> map) {
    final modifiedMs = (map['modifiedAt'] as num?)?.toInt();
    final size = (map['sizeBytes'] as num?)?.toInt() ?? 0;
    return WhatsappMediaItem(
      id: (map['id'] as String?) ?? '',
      uri: (map['uri'] as String?) ?? '',
      displayName: (map['displayName'] as String?) ?? 'sem nome',
      mime: map['mimeType'] as String?,
      relativePath: map['relativePath'] as String?,
      sizeBytes: size,
      modifiedAt: modifiedMs != null
          ? DateTime.fromMillisecondsSinceEpoch(modifiedMs)
          : null,
      mediaKind: (map['mediaKind'] as String?) ?? 'document',
      sizeKnown: true,
    );
  }

  WhatsappMediaItem _itemFromSaf(Map<String, dynamic> doc, List<String> path) {
    final modifiedMs = (doc['modifiedAt'] as num?)?.toInt();
    final rawSize = doc['sizeBytes'] as num?;
    return WhatsappMediaItem(
      id: (doc['id'] as String?) ?? '',
      uri: (doc['uri'] as String?) ?? '',
      displayName: (doc['displayName'] as String?) ?? 'sem nome',
      mime: doc['mimeType'] as String?,
      folderPath: path.join('/'),
      sizeBytes: rawSize?.toInt() ?? 0,
      modifiedAt: modifiedMs != null
          ? DateTime.fromMillisecondsSinceEpoch(modifiedMs)
          : null,
      mediaKind: (doc['mediaKind'] as String?) ?? 'document',
      fromSaf: true,
      sizeKnown: rawSize != null,
    );
  }

  bool _matchesFilter(WhatsappMediaItem item, WhatsappMediaFilter filter) {
    switch (filter) {
      case WhatsappMediaFilter.all:
        return true;
      case WhatsappMediaFilter.images:
        return item.isImage;
      case WhatsappMediaFilter.videos:
        return item.isVideo;
      case WhatsappMediaFilter.audio:
        return item.isAudio;
      case WhatsappMediaFilter.documents:
        return item.isDocument;
    }
  }

  bool _outsideDateRange(
    WhatsappMediaItem item,
    DateTime? after,
    DateTime? before,
  ) {
    final modified = item.modifiedAt;
    if (modified == null) return false;
    if (after != null && modified.isBefore(after)) return true;
    if (before != null && modified.isAfter(before)) return true;
    return false;
  }

  String? _mediaTypeForFilter(WhatsappMediaFilter filter) {
    switch (filter) {
      case WhatsappMediaFilter.images:
        return 'image';
      case WhatsappMediaFilter.videos:
        return 'video';
      case WhatsappMediaFilter.audio:
        return 'audio';
      case WhatsappMediaFilter.documents:
        return 'document';
      case WhatsappMediaFilter.all:
        return null;
    }
  }

  /// Extrai os segmentos de pasta depois de ".../WhatsApp/Media/".
  ///
  /// Público para permitir testes de regressão: em
  /// `Android/media/com.whatsapp/...` o primeiro segmento "media" é o de
  /// `Android/media`, não a pasta `Media` do WhatsApp.
  static List<String> folderSegmentsForPath(
    String? relativePath,
    String? bucket,
  ) {
    final raw = relativePath?.trim() ?? '';
    if (raw.isEmpty) {
      final b = bucket?.trim() ?? '';
      return b.isEmpty ? const ['Média do WhatsApp'] : [b];
    }

    final segments = raw
        .replaceAll('\\', '/')
        .split('/')
        .where((segment) => segment.isNotEmpty)
        .toList();

    // Usar o ÚLTIMO segmento "Media": em `Android/media/com.whatsapp/...` o
    // primeiro "media" é o de `Android/media`, não a pasta Media do WhatsApp.
    final mediaIndex = segments.lastIndexWhere(
      (segment) => segment.toLowerCase() == 'media',
    );
    if (mediaIndex >= 0) {
      final tail = segments.sublist(mediaIndex + 1);
      return tail.isEmpty ? const ['Média do WhatsApp'] : tail;
    }

    final whatsappIndex = segments.lastIndexWhere(
      (segment) => segment.toLowerCase() == 'whatsapp',
    );
    if (whatsappIndex >= 0 && whatsappIndex + 1 < segments.length) {
      return segments.sublist(whatsappIndex + 1);
    }

    if (segments.length == 1) return segments;
    return [segments.last];
  }

  void _insert(
    _MutableNode root,
    List<String> segments,
    WhatsappMediaItem item,
  ) {
    var node = root;
    final pathParts = <String>[];
    for (final segment in segments) {
      pathParts.add(segment);
      node = node.children.putIfAbsent(
        segment,
        () => _MutableNode(name: segment, path: pathParts.join('/')),
      );
    }
    node.files.add(item);
  }

  List<WhatsappFolder> _freezeRoot(_MutableNode root, WhatsappSort sort) {
    final folders =
        root.children.values.map((child) => _freeze(child, sort)).toList()
          ..sort((a, b) => b.totalBytes.compareTo(a.totalBytes));

    if (root.files.isNotEmpty) {
      final loose = _freeze(
        _MutableNode(name: 'Ficheiros soltos', path: 'Ficheiros soltos')
          ..files.addAll(root.files),
        sort,
      );
      folders.insert(0, loose);
    }

    return folders;
  }

  WhatsappFolder _freeze(_MutableNode node, WhatsappSort sort) {
    final children =
        node.children.values.map((child) => _freeze(child, sort)).toList()
          ..sort((a, b) => b.totalBytes.compareTo(a.totalBytes));

    final files = [...node.files]..sort(_fileComparator(sort));

    var totalBytes = files.fold<int>(0, (sum, file) => sum + file.sizeBytes);
    var fileCount = files.length;
    DateTime? latest;

    for (final file in files) {
      final modified = file.modifiedAt;
      if (modified != null && (latest == null || modified.isAfter(latest))) {
        latest = modified;
      }
    }
    for (final child in children) {
      totalBytes += child.totalBytes;
      fileCount += child.fileCount;
      final childLatest = child.latestModified;
      if (childLatest != null &&
          (latest == null || childLatest.isAfter(latest))) {
        latest = childLatest;
      }
    }

    return WhatsappFolder(
      name: node.name,
      path: node.path,
      children: children,
      files: files,
      totalBytes: totalBytes,
      fileCount: fileCount,
      latestModified: latest,
    );
  }

  int Function(WhatsappMediaItem, WhatsappMediaItem) _fileComparator(
    WhatsappSort sort,
  ) {
    switch (sort) {
      case WhatsappSort.sizeDesc:
        return (a, b) => b.sizeBytes.compareTo(a.sizeBytes);
      case WhatsappSort.dateDesc:
        final epoch = DateTime.fromMillisecondsSinceEpoch(0);
        return (a, b) =>
            (b.modifiedAt ?? epoch).compareTo(a.modifiedAt ?? epoch);
      case WhatsappSort.nameAsc:
        return (a, b) =>
            a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    }
  }
}
