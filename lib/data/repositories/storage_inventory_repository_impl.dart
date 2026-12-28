import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:livre/data/repositories/receipt_store.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/receipt_record.dart';
import 'package:livre/domain/entities/storage_source.dart';
import 'package:livre/domain/entities/storage_volume.dart';
import 'package:livre/domain/repositories/storage_inventory_repository.dart';

/// Inventário persistente local dos ficheiros analisados.
///
/// A versão publicada é a última análise concluída. Uma análise em curso
/// escreve numa área de preparação ([beginScan]/[stageFiles]) e só substitui a
/// versão publicada quando termina com sucesso ([publishScan]). Cancelar,
/// falhar ou fechar a app a meio conserva a análise anterior.
///
/// Os comprovativos já não são gravados em `inventory.json`. Têm o seu próprio
/// ficheiro (`receipts.jsonl`) gerido por [ReceiptStore].
class StorageInventoryRepositoryImpl extends StorageInventoryRepository {
  /// Instância partilhada pela app durante a sessão.
  static final StorageInventoryRepositoryImpl shared =
      StorageInventoryRepositoryImpl();

  static const int schemaVersion = 2;

  final Map<String, StorageVolume> _volumes = {};
  final Map<String, StorageSource> _sources = {};
  final Map<String, IndexedFile> _published = {};
  final Map<String, IndexedFile> _staged = {};
  final Map<String, ReceiptRecord> _receipts = {};
  final Set<String> _pendingReceipts = {};

  DateTime? _publishedAt;
  DateTime? _stagingStartedAt;
  bool _staging = false;

  Future<void>? _loadFuture;
  Future<void> _writeFuture = Future.value();
  Timer? _persistTimer;
  File? _indexFile;
  File? _receiptsFile;
  ReceiptStore? _receiptStore;
  final Directory? _storageDirectoryOverride;

  StorageInventoryRepositoryImpl({Directory? storageDirectory})
    : _storageDirectoryOverride = storageDirectory;

  Future<void> _ensureLoaded() => _loadFuture ??= _loadFromDisk();

  Future<void> _loadFromDisk() async {
    try {
      final directory =
          _storageDirectoryOverride ?? await getApplicationSupportDirectory();
      _indexFile = File(
        '${directory.path}${Platform.pathSeparator}inventory.json',
      );
      _receiptsFile = File(
        '${directory.path}${Platform.pathSeparator}receipts.jsonl',
      );
      _receiptStore = ReceiptStore(_receiptsFile!);

      if (!await _indexFile!.exists()) {
        // Não há inventário: não há nada para migrar nem carregar.
        return;
      }
      final decoded =
          jsonDecode(await _indexFile!.readAsString()) as Map<String, dynamic>;

      for (final raw in (decoded['volumes'] as List? ?? const [])) {
        final map = raw as Map<String, dynamic>;
        final volume = StorageVolume(
          id: map['id'] as String,
          displayName: map['displayName'] as String,
          totalBytes: map['totalBytes'] as int?,
          freeBytes: map['freeBytes'] as int?,
          kind: map['kind'] as String,
          mounted: map['mounted'] as bool,
        );
        _volumes[volume.id] = volume;
      }

      for (final raw in (decoded['sources'] as List? ?? const [])) {
        final map = raw as Map<String, dynamic>;
        final source = StorageSource(
          id: map['id'] as String,
          kind: StorageSourceKind.values.byName(map['kind'] as String),
          rootUri: map['rootUri'] as String?,
          permissionState: PermissionState.values.byName(
            map['permissionState'] as String,
          ),
          coverage: map['coverage'] as String? ?? 'unknown',
        );
        _sources[source.id] = source;
      }

      // O formato legado não tinha data de análise; nesse caso a origem fica
      // desconhecida em vez de inventar uma data.
      final publishedMs = decoded['publishedAt'];
      _publishedAt = publishedMs is int
          ? DateTime.fromMillisecondsSinceEpoch(publishedMs)
          : null;

      for (final raw in (decoded['files'] as List? ?? const [])) {
        final file = _fileFromJson(raw as Map<String, dynamic>);
        _published[file.id] = file;
      }

      // Migração: receitas antigas vindas do inventário passam para o ficheiro
      // próprio. Só acontece se receipts.jsonl ainda não existir.
      final legacyReceipts = <String, ReceiptRecord>{};
      for (final raw in (decoded['receipts'] as List? ?? const [])) {
        final record = ReceiptRecord.fromJson(raw as Map<String, dynamic>);
        if (record.fileId.isNotEmpty) legacyReceipts[record.fileId] = record;
      }

      if (!(await _receiptsFile!.exists()) && legacyReceipts.isNotEmpty) {
        // Escreve num temporário e substitui; só depois remove do inventário.
        await _receiptStore!.rewrite(legacyReceipts.values);
        _receipts.addAll(legacyReceipts);
        final updated = Map<String, dynamic>.from(decoded);
        updated.remove('receipts');
        final temporary = File('${_indexFile!.path}.tmp');
        await temporary.writeAsString(jsonEncode(updated), flush: true);
        await temporary.rename(_indexFile!.path);
      } else {
        // Carrega as receitas do ficheiro próprio.
        final loaded = await _receiptStore!.load();
        if (loaded != null) _receipts.addAll(loaded);
      }
    } on MissingPluginException {
      // Permite abrir o dashboard em testes sem plugin de sistema de ficheiros.
      _indexFile = null;
      _receiptsFile = null;
      _receiptStore = null;
    } catch (_) {
      // Uma base antiga/corrompida não bloqueia a abertura da app. A versão
      // anterior, se existir, continua intacta no ficheiro.
    }
  }

  IndexedFile _fileFromJson(Map<String, dynamic> map) {
    return IndexedFile(
      id: map['id'] as String,
      sourceId: map['sourceId'] as String,
      contentUri: map['contentUri'] as String,
      displayName: map['displayName'] as String?,
      relativePath: map['relativePath'] as String?,
      mime: map['mime'] as String?,
      sizeBytes: (map['sizeBytes'] as num?)?.toInt(),
      modifiedAt: _date(map['modifiedAt']),
      capturedAt: _date(map['capturedAt']),
      addedAt: _date(map['addedAt']),
      durationMs: (map['durationMs'] as num?)?.toInt(),
      width: (map['width'] as num?)?.toInt(),
      height: (map['height'] as num?)?.toInt(),
      mediaKind: MediaKind.values.byName(map['mediaKind'] as String),
      fingerprint: map['fingerprint'] as String?,
      protected: map['protected'] as bool? ?? false,
      accessStatus: AccessStatus.values.byName(map['accessStatus'] as String),
      scanGeneration: (map['scanGeneration'] as num?)?.toInt() ?? 0,
      contentSignature: map['contentSignature'] as String?,
      sourceKind: map['sourceKind'] as String?,
      volumeName: map['volumeName'] as String?,
    );
  }

  static Map<String, dynamic> _fileToJson(IndexedFile f) {
    return {
      'id': f.id,
      'sourceId': f.sourceId,
      'contentUri': f.contentUri,
      'displayName': f.displayName,
      'relativePath': f.relativePath,
      'mime': f.mime,
      'sizeBytes': f.sizeBytes,
      'modifiedAt': f.modifiedAt?.millisecondsSinceEpoch,
      'capturedAt': f.capturedAt?.millisecondsSinceEpoch,
      'addedAt': f.addedAt?.millisecondsSinceEpoch,
      'durationMs': f.durationMs,
      'width': f.width,
      'height': f.height,
      'mediaKind': f.mediaKind.name,
      'fingerprint': f.fingerprint,
      'protected': f.protected,
      'accessStatus': f.accessStatus.name,
      'scanGeneration': f.scanGeneration,
      'contentSignature': f.contentSignature,
      'sourceKind': f.sourceKind,
      if (f.volumeName != null) 'volumeName': f.volumeName,
    };
  }

  static DateTime? _date(dynamic milliseconds) =>
      milliseconds is num
      ? DateTime.fromMillisecondsSinceEpoch(milliseconds.toInt())
      : null;

  void _schedulePersist() {
    if (_indexFile == null) return;
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 800), () {
      _writeFuture = _writeFuture.then((_) => _persistSnapshot());
    });
  }

  Future<void> flush() async {
    await _ensureLoaded();
    _persistTimer?.cancel();
    if (_indexFile == null) return;
    _writeFuture = _writeFuture.then((_) => _persistSnapshot());
    await _writeFuture;
  }

  Future<void> _persistSnapshot() async {
    final file = _indexFile;
    if (file == null) return;
    final payload = <String, dynamic>{
      'schemaVersion': schemaVersion,
      'publishedAt': _publishedAt?.millisecondsSinceEpoch,
      'volumes': _volumes.values
          .map(
            (v) => {
              'id': v.id,
              'displayName': v.displayName,
              'totalBytes': v.totalBytes,
              'freeBytes': v.freeBytes,
              'kind': v.kind,
              'mounted': v.mounted,
            },
          )
          .toList(),
      'sources': _sources.values
          .map(
            (s) => {
              'id': s.id,
              'kind': s.kind.name,
              'rootUri': s.rootUri,
              'permissionState': s.permissionState.name,
              'coverage': s.coverage,
            },
          )
          .toList(),
      'files': _published.values.map(_fileToJson).toList(),
    };
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(jsonEncode(payload), flush: true);
    await temporary.rename(file.path);
  }

  // ----- Leitura -----

  @override
  Future<List<StorageVolume>> listVolumes() async {
    await _ensureLoaded();
    return _volumes.values.toList();
  }

  @override
  Future<List<StorageSource>> listSources() async {
    await _ensureLoaded();
    return _sources.values.toList();
  }

  @override
  Future<void> indexSource(StorageSource source) async {
    await _ensureLoaded();
    _sources[source.id] = source;
    _schedulePersist();
  }

  @override
  Future<List<IndexedFile>> queryFiles({
    String? sourceId,
    String? mime,
    int? minSize,
    int? maxSize,
    DateTime? before,
    DateTime? after,
    int? limit,
    int? offset,
    bool includeStaged = false,
  }) async {
    await _ensureLoaded();
    final source = includeStaged && _staged.isNotEmpty
        ? _mergeForPreview()
        : _published.values;
    var result = source.where((f) {
      if (!_sourceAuthorized(f)) return false;
      if (sourceId != null && f.sourceId != sourceId) return false;
      if (mime != null && f.mime != mime) return false;
      if (minSize != null && (f.sizeBytes ?? 0) < minSize) return false;
      if (maxSize != null && (f.sizeBytes ?? 0) > maxSize) return false;
      if (before != null && (f.modifiedAt ?? DateTime.now()).isAfter(before)) {
        return false;
      }
      if (after != null && (f.modifiedAt ?? DateTime.now()).isBefore(after)) {
        return false;
      }
      return true;
    }).toList();

    // Ordenação estável por data de modificação decrescente. A biblioteca
    // aplica a ordenação escolhida pelo utilizador.
    result.sort((a, b) {
      final da = a.modifiedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final db = b.modifiedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return db.compareTo(da);
    });

    if (offset != null) result = result.skip(offset).toList();
    if (limit != null) result = result.take(limit).toList();
    return result;
  }

  @override
  Future<IndexedFile?> getFile(String id) async {
    await _ensureLoaded();
    return _published[id] ?? _staged[id];
  }

  /// Versão publicada, independentemente da análise em curso.
  Future<List<IndexedFile>> publishedFiles() async {
    await _ensureLoaded();
    return _published.values.where(_sourceAuthorized).toList();
  }

  /// Ficheiros já encontrados na análise em curso (para exploração parcial).
  Future<List<IndexedFile>> stagedFiles() async {
    await _ensureLoaded();
    return _staged.values.where(_sourceAuthorized).toList();
  }

  DateTime? get publishedAt => _publishedAt;

  DateTime? get stagingStartedAt => _stagingStartedAt;

  bool get isStaging => _staging;

  bool get hasPublishedSnapshot => _publishedAt != null || _published.isNotEmpty;

  int get fileCount => _published.values.where(_sourceAuthorized).length;

  int get stagedFileCount => _staged.length;

  int get totalBytes => _published.values
      .where(_sourceAuthorized)
      .fold(0, (sum, f) => sum + (f.sizeBytes ?? 0));

  int get stagedBytes =>
      _staged.values.fold(0, (sum, f) => sum + (f.sizeBytes ?? 0));

  // ----- Preparação e publicação da análise -----

  Future<void> beginScan() async {
    await _ensureLoaded();
    _staged.clear();
    _staging = true;
    _stagingStartedAt = DateTime.now();
  }

  Future<void> stageFiles(Iterable<IndexedFile> files) async {
    await _ensureLoaded();
    _staging = true;
    for (final file in files) {
      final identity = _identity(file);
      final existing = _staged.values.where((f) => _identity(f) == identity);
      if (existing.isEmpty) {
        _staged[file.id] = file;
      } else if (_sourceRank(file) < _sourceRank(existing.first)) {
        _staged.remove(existing.first.id);
        _staged[file.id] = file;
      }
    }
  }

  /// Publica a análise preparada, deduplicando por identidade verificada.
  ///
  /// O identificador de um ficheiro já publicado é preservado para que
  /// seleções e correções de data continuem a apontar para o mesmo item.
  Future<DateTime> publishScan() async {
    await _ensureLoaded();
    final previousIds = <String, String>{};
    for (final file in _published.values) {
      previousIds.putIfAbsent(_identity(file), () => file.id);
    }

    final byIdentity = <String, IndexedFile>{};
    for (final file in _staged.values) {
      final identity = _identity(file);
      final current = byIdentity[identity];
      if (current == null || _sourceRank(file) < _sourceRank(current)) {
        byIdentity[identity] = file;
      }
    }

    final published = <String, IndexedFile>{};
    for (final entry in byIdentity.entries) {
      final file = entry.value;
      final preservedId = previousIds[entry.key];
      var id = preservedId ?? file.id;
      if (published.containsKey(id)) {
        id = '${file.id}_${published.length}';
      }
      published[id] = preservedId == null || preservedId == file.id
          ? file
          : file.copyWith(id: id);
    }

    _published
      ..clear()
      ..addAll(published);
    _staged.clear();
    _staging = false;
    _stagingStartedAt = null;
    _publishedAt = DateTime.now();
    await flush();
    return _publishedAt!;
  }

  /// Descarta a análise em curso. A versão publicada fica intacta.
  Future<void> discardScan() async {
    await _ensureLoaded();
    _staged.clear();
    _staging = false;
    _stagingStartedAt = null;
  }

  // ----- Compatibilidade com o scanner e testes anteriores -----

  Future<void> setVolumes(List<StorageVolume> volumes) async {
    await _ensureLoaded();
    _volumes.clear();
    for (final v in volumes) {
      _volumes[v.id] = v;
    }
    _schedulePersist();
  }

  Future<void> setSources(List<StorageSource> sources) async {
    await _ensureLoaded();
    _sources.clear();
    for (final s in sources) {
      _sources[s.id] = s;
    }
    _schedulePersist();
  }

  Future<void> updateSourcePermission(
    String sourceId,
    PermissionState state, {
    String coverage = 'unknown',
  }) async {
    await _ensureLoaded();
    final current = _sources[sourceId];
    if (current == null) {
      _sources[sourceId] = StorageSource(
        id: sourceId,
        kind: StorageSourceKind.mediaStore,
        permissionState: state,
        coverage: coverage,
      );
    } else {
      _sources[sourceId] = StorageSource(
        id: current.id,
        kind: current.kind,
        rootUri: current.rootUri,
        permissionState: state,
        coverage: coverage,
      );
    }
    _schedulePersist();
  }

  /// Publica diretamente uma lista (usado em testes e migrações explícitas).
  Future<void> setFiles(List<IndexedFile> files) async {
    await _ensureLoaded();
    _staged
      ..clear()
      ..addEntries(files.map((f) => MapEntry(f.id, f)));
    _staging = true;
    await publishScan();
  }

  /// Acrescenta ficheiros à análise em curso.
  Future<void> addFiles(List<IndexedFile> files) => stageFiles(files);

  Future<void> clearFiles() async {
    await _ensureLoaded();
    _published.clear();
    _staged.clear();
    _staging = false;
    _publishedAt = null;
    _schedulePersist();
  }

  /// Mantém apenas os ficheiros indicados de uma fonte na análise em curso.
  Future<void> retainSourceFiles(String sourceId, Set<String> ids) async {
    await _ensureLoaded();
    _staged.removeWhere(
      (id, file) => file.sourceId == sourceId && !ids.contains(id),
    );
    _schedulePersist();
  }

  /// Acrescenta os registos pendentes ao ficheiro próprio (`receipts.jsonl`).
  /// Um registo só deixa de estar pendente depois de escrito.
  Future<void> flushReceipts() async {
    await _ensureLoaded();
    if (_receiptStore == null || _pendingReceipts.isEmpty) return;
    final paraGravar = _pendingReceipts
        .map((id) => _receipts[id])
        .nonNulls
        .toList();
    await _receiptStore!.append(paraGravar);
    _pendingReceipts.clear();
  }

  Future<void> removeFiles(Iterable<String> ids) async {
    await _ensureLoaded();
    for (final id in ids) {
      _published.remove(id);
      _staged.remove(id);
      _receipts.remove(id);
      _pendingReceipts.remove(id);
    }
    await flush();
    // Reescreve o ficheiro próprio sem os registos apagados.
    if (_receiptStore != null) {
      await _receiptStore!.rewrite(_receipts.values);
    }
  }

  // ----- Comprovativos e correções de data -----

  Map<String, ReceiptRecord> get receipts => Map.unmodifiable(_receipts);

  ReceiptRecord? receiptFor(String fileId) => _receipts[fileId];

  DateTime? paymentDateFor(String fileId) {
    final record = _receipts[fileId];
    return record?.paymentDate;
  }

  /// Guarda o registo em memória e o marca como pendente de escrita.
  /// Nunca escreve `inventory.json`.
  Future<void> saveReceipt(ReceiptRecord record) async {
    await _ensureLoaded();
    if (record.fileId.isEmpty) return;
    _receipts[record.fileId] = record;
    _pendingReceipts.add(record.fileId);
  }

  /// Guarda a data de pagamento indicada pela pessoa, sem tocar no documento.
  /// Quem a indica confirma que é um comprovativo. Marca como pendente.
  Future<void> setPaymentDate(String fileId, DateTime date) async {
    await _ensureLoaded();
    final current = _receipts[fileId];
    _receipts[fileId] = current == null
        ? ReceiptRecord(
            fileId: fileId,
            category: 'receipt',
            paymentDate: date,
            confidence: 1.0,
            reasonCodes: const ['data-corrigida-pelo-utilizador'],
            dateCorrectedByUser: true,
            updatedAt: DateTime.now(),
          )
        : current.copyWith(
            category: 'receipt',
            confidence: 1.0,
            paymentDate: date,
            dateCorrectedByUser: true,
            updatedAt: DateTime.now(),
          );
    _pendingReceipts.add(fileId);
  }

  // ----- Identidade e autorização -----

  String _identity(IndexedFile file) {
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

  int _sourceRank(IndexedFile file) {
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

  bool _sourceAuthorized(IndexedFile file) {
    if (_sources.isEmpty) return true;
    final source = _sources[file.sourceId];
    if (source == null) return true;
    return source.permissionState == PermissionState.granted ||
        source.permissionState == PermissionState.limited ||
        source.permissionState == PermissionState.unknown;
  }

  List<IndexedFile> _mergeForPreview() {
    final merged = <String, IndexedFile>{};
    final identities = <String, String>{};
    for (final file in [..._published.values, ..._staged.values]) {
      final identity = _identity(file);
      final existing = identities[identity];
      if (existing == null) {
        identities[identity] = file.id;
        merged[file.id] = file;
      } else {
        final current = merged[existing];
        if (current == null || _sourceRank(file) < _sourceRank(current)) {
          merged[existing] = file;
        }
      }
    }
    return merged.values.toList();
  }
}
