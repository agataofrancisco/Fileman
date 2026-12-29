import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:livre/data/repositories/inventory_store.dart';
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
/// A lista é lida e gravada por [InventoryStore]; os comprovativos têm ficheiro
/// próprio, gerido por [ReceiptStore].
class StorageInventoryRepositoryImpl extends StorageInventoryRepository {
  /// Instância partilhada pela app durante a sessão.
  static final StorageInventoryRepositoryImpl shared =
      StorageInventoryRepositoryImpl();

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
  InventoryStore? _inventoryStore;

  /// Há mudanças por gravar em `inventory.json`.
  bool _changed = false;

  /// O inventário existe mas não se conseguiu ler: só uma análise nova o
  /// substitui.
  bool _inventoryUnreadable = false;
  ReceiptStore? _receiptStore;
  bool _receiptsUnreadable = false;
  Future<void> _receiptWrite = Future.value();

  /// Enquanto for falso, `inventory.json` conserva os comprovativos antigos.
  bool _receiptsMigrated = false;

  /// Há registos apagados que ainda estão no ficheiro.
  bool _receiptsNeedRewrite = false;
  final Directory? _storageDirectoryOverride;

  StorageInventoryRepositoryImpl({Directory? storageDirectory})
    : _storageDirectoryOverride = storageDirectory;

  Future<void> _ensureLoaded() => _loadFuture ??= _loadFromDisk();

  Future<void> _loadFromDisk() async {
    try {
      final directory =
          _storageDirectoryOverride ?? await getApplicationSupportDirectory();
      _inventoryStore = InventoryStore(
        File('${directory.path}${Platform.pathSeparator}inventory.json'),
      );
      _receiptStore = ReceiptStore(
        File('${directory.path}${Platform.pathSeparator}receipts.jsonl'),
      );
    } on MissingPluginException {
      // Permite abrir o dashboard em testes sem plugin de sistema de ficheiros.
      return;
    }
    await _loadReceipts(await _loadInventory());
  }

  /// Devolve os comprovativos que ainda estejam no inventário.
  Future<List<ReceiptRecord>> _loadInventory() async {
    try {
      final snapshot = await _inventoryStore!.load();
      if (snapshot == null) return const [];
      _publishedAt = snapshot.publishedAt;
      for (final volume in snapshot.volumes) {
        _volumes[volume.id] = volume;
      }
      for (final source in snapshot.sources) {
        _sources[source.id] = source;
      }
      for (final file in snapshot.files) {
        _published[file.id] = file;
      }
      return [
        for (final record in snapshot.receipts)
          if (record.fileId.isNotEmpty) record,
      ];
    } catch (_) {
      // Uma base corrompida não bloqueia a abertura da app e continua intacta
      // no ficheiro.
      _inventoryUnreadable = true;
      return const [];
    }
  }

  Future<void> _loadReceipts(List<ReceiptRecord> legacy) async {
    try {
      final stored = await _receiptStore!.load();
      if (stored != null) {
        _receipts.addAll(stored);
        _receiptsMigrated = true;
        return;
      }
    } on FileSystemException {
      // Existe mas não se consegue ler: não escrever por cima.
      _receiptsUnreadable = true;
      return;
    }
    for (final record in legacy) {
      _receipts[record.fileId] = record;
    }
    if (legacy.isEmpty) {
      _receiptsMigrated = true;
      return;
    }
    try {
      await _writeReceipts();
      // A próxima gravação retira-os do inventário.
      _changed = true;
    } on FileSystemException {
      // Continuam no inventário; a próxima gravação volta a tentar.
    }
  }

  void _schedulePersist() {
    _changed = true;
    if (_inventoryStore == null) return;
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 800), () {
      // Se falhar, continua por gravar e a próxima gravação volta a tentar.
      unawaited(_persist().catchError((_) {}));
    });
  }

  /// Grava já o que estiver por gravar.
  Future<void> flush() async {
    await _ensureLoaded();
    _persistTimer?.cancel();
    if (_inventoryStore == null) return;
    await _persist();
  }

  /// Uma gravação de cada vez, e só se algo mudou desde a última.
  Future<void> _persist() {
    final write = _writeFuture.then((_) async {
      final store = _inventoryStore;
      if (store == null || !_changed || _inventoryUnreadable) return;
      _changed = false;
      try {
        await store.save(
          InventorySnapshot(
            publishedAt: _publishedAt,
            volumes: _volumes.values.toList(),
            sources: _sources.values.toList(),
            files: _published.values.toList(),
            receipts: _receiptsMigrated ? const [] : _receipts.values.toList(),
          ),
        );
      } catch (_) {
        _changed = true;
        rethrow;
      }
    });
    _writeFuture = write.catchError((_) {});
    return write;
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

  bool get hasPublishedSnapshot =>
      _publishedAt != null || _published.isNotEmpty;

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
    _changed = true;
    _inventoryUnreadable = false;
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
    PermissionState state,
  ) async {
    await _ensureLoaded();
    final current = _sources[sourceId];
    // O Início confirma a permissão sempre que abre.
    if (current?.permissionState == state) return;
    if (current == null) {
      _sources[sourceId] = StorageSource(
        id: sourceId,
        kind: StorageSourceKind.mediaStore,
        permissionState: state,
      );
    } else {
      _sources[sourceId] = StorageSource(
        id: current.id,
        kind: current.kind,
        rootUri: current.rootUri,
        permissionState: state,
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
  }

  /// Acrescenta os registos por gravar a `receipts.jsonl`.
  Future<void> flushReceipts() async {
    await _ensureLoaded();
    await _writeReceipts();
  }

  /// Uma gravação de cada vez. Um registo só deixa de estar por gravar depois
  /// de escrito, e só se não mudou entretanto.
  Future<void> _writeReceipts() {
    final write = _receiptWrite.then((_) async {
      final store = _receiptStore;
      if (store == null) return;
      if (_receiptsUnreadable) {
        throw const FileSystemException('Registo de comprovativos ilegível');
      }
      final rewrites = _receiptsNeedRewrite || !_receiptsMigrated;
      final batch = rewrites
          ? _receipts.values.toList()
          : _pendingReceipts.map((id) => _receipts[id]).nonNulls.toList();
      if (rewrites) {
        _receiptsNeedRewrite = false;
        try {
          await store.rewrite(batch);
        } catch (_) {
          _receiptsNeedRewrite = true;
          rethrow;
        }
        _receiptsMigrated = true;
      } else if (batch.isNotEmpty) {
        await store.append(batch);
      }
      for (final record in batch) {
        if (identical(_receipts[record.fileId], record)) {
          _pendingReceipts.remove(record.fileId);
        }
      }
    });
    _receiptWrite = write.catchError((_) {});
    return write;
  }

  /// Guarda já; se o disco falhar, segue com a próxima gravação.
  Future<void> _saveNow() async {
    try {
      await _writeReceipts();
    } on FileSystemException {
      // O registo continua em memória e por gravar.
    }
  }

  Future<void> removeFiles(Iterable<String> ids) async {
    await _ensureLoaded();
    var hadReceipt = false;
    for (final id in ids) {
      if (_published.remove(id) != null) _changed = true;
      _staged.remove(id);
      // Outro ficheiro pode vir a ocupar o mesmo caminho.
      hadReceipt = _receipts.remove(id) != null || hadReceipt;
      _pendingReceipts.remove(id);
    }
    if (hadReceipt) {
      _receiptsNeedRewrite = true;
      // Os registos ainda por passar estão no inventário.
      if (!_receiptsMigrated) _changed = true;
    }
    try {
      if (hadReceipt) await _writeReceipts();
    } finally {
      await flush();
    }
  }

  // ----- Comprovativos e correções de data -----

  Map<String, ReceiptRecord> get receipts => Map.unmodifiable(_receipts);

  ReceiptRecord? receiptFor(String fileId) => _receipts[fileId];

  DateTime? paymentDateFor(String fileId) {
    final record = _receipts[fileId];
    return record?.paymentDate;
  }

  /// Com `persist: false`, quem grava muitos chama [flushReceipts] no fim.
  Future<void> saveReceipt(ReceiptRecord record, {bool persist = true}) async {
    await _ensureLoaded();
    if (record.fileId.isEmpty) return;
    _receipts[record.fileId] = record;
    _pendingReceipts.add(record.fileId);
    if (persist) await _saveNow();
  }

  /// Guarda a data de pagamento indicada pela pessoa, sem tocar no documento.
  /// Quem a indica confirma que é um comprovativo.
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
    await _saveNow();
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
