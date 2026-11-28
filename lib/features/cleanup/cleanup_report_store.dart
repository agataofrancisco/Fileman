import 'dart:async';

/// Um item selecionado à espera de revisão na fila de limpeza.
///
/// Pode ser adicionado a partir de qualquer ecrã de seleção (ficheiros
/// grandes, duplicados, etc.) e depois revisto em conjunto no ecrã `/review`.
class PendingCleanupItem {
  final String id;
  final String displayName;
  final String? mime;
  final int? sizeBytes;
  final String contentUri;
  final String category; // p. ex. 'large_files', 'duplicates', 'whatsapp'
  final String source; // ecrã de origem, apresentado ao utilizador

  const PendingCleanupItem({
    required this.id,
    required this.displayName,
    this.mime,
    this.sizeBytes,
    required this.contentUri,
    required this.category,
    required this.source,
  });
}

/// Resultado de um único URI na operação de lixo/eliminação.
class CleanupItemResult {
  final String uri;
  final bool success;
  final String? errorCode;
  final String? errorMessage;

  const CleanupItemResult({
    required this.uri,
    required this.success,
    this.errorCode,
    this.errorMessage,
  });

  factory CleanupItemResult.fromMap(Map<String, dynamic> map) {
    return CleanupItemResult(
      uri: (map['uri'] as String?) ?? '',
      success: map['success'] == true,
      errorCode: map['errorCode'] as String?,
      errorMessage: map['errorMessage'] as String?,
    );
  }
}

/// Registo de uma operação de limpeza concluída (ou cancelada).
///
/// O campo `selectedBytes` é honesto: são os bytes que o utilizador selecionou,
 /// não bytes efetivamente libertados. O diálogo de lixo do MediaStore não
 /// devolve ao cliente a quantidade de bytes removida, pelo não prometemos
 /// "bytes libertados" sem medição direta.
class CleanupOperation {
  final String id;
  final DateTime timestamp;
  final String category;
  final String source;
  final String method; // 'trash' | 'delete' | 'clearCache'
  final int itemCount;
  final int selectedBytes;
  final bool success;
  final List<CleanupItemResult> results;

  const CleanupOperation({
    required this.id,
    required this.timestamp,
    required this.category,
    required this.source,
    required this.method,
    required this.itemCount,
    required this.selectedBytes,
    required this.success,
    required this.results,
  });

  bool get anyFailure => results.any((r) => !r.success);
}

/// Armazém em memória, apenas durante a sessão da app.
///
/// Não há persistência (Drift ainda não gerado): ao reiniciar a app, a fila e o
/// histórico são perdidos. Isto é intencional e é comunicado ao utilizador nos
/// ecrãs de revisão e relatório.
class CleanupReportStore {
  static final CleanupReportStore shared = CleanupReportStore._internal();
  CleanupReportStore._internal();

  final List<PendingCleanupItem> _pending = [];
  final List<CleanupOperation> _history = [];

  final StreamController<List<PendingCleanupItem>> _pendingController =
      StreamController<List<PendingCleanupItem>>.broadcast();
  final StreamController<List<CleanupOperation>> _historyController =
      StreamController<List<CleanupOperation>>.broadcast();

  String _nextId() => DateTime.now().millisecondsSinceEpoch.toString();

  /// Stream da fila de revisão (emite sempre que a fila muda).
  Stream<List<PendingCleanupItem>> get pendingStream => _pendingController.stream;

  /// Stream do histórico de operações (emite sempre que uma operação é registada).
  Stream<List<CleanupOperation>> get historyStream => _historyController.stream;

  /// Cópia imutável da fila atual.
  List<PendingCleanupItem> get pending => List.unmodifiable(_pending);

  /// Número de itens na fila.
  int get pendingCount => _pending.length;

  /// Soma dos bytes dos itens na fila (pode ser 0 se os tamanhos não forem conhecidos).
  int get pendingBytes =>
      _pending.fold(0, (sum, item) => sum + (item.sizeBytes ?? 0));

  /// Adiciona um item à fila de revisão.
  void addPending(PendingCleanupItem item) {
    _pending.add(item);
    _pendingController.add(List.unmodifiable(_pending));
  }

  /// Adiciona vários itens de uma só vez.
  void addAllPending(Iterable<PendingCleanupItem> items) {
    _pending.addAll(items);
    _pendingController.add(List.unmodifiable(_pending));
  }

  /// Remove um item da fila pelo id.
  void removePending(String id) {
    _pending.removeWhere((item) => item.id == id);
    _pendingController.add(List.unmodifiable(_pending));
  }

  /// Alterna um item na fila (adiciona se não estiver, remove se estiver).
  void togglePending(PendingCleanupItem item) {
    final index = _pending.indexWhere((i) => i.id == item.id);
    if (index >= 0) {
      _pending.removeAt(index);
    } else {
      _pending.add(item);
    }
    _pendingController.add(List.unmodifiable(_pending));
  }

  /// Limpa toda a fila de revisão.
  void clearPending() {
    _pending.clear();
    _pendingController.add(List.unmodifiable(_pending));
  }

  /// Verifica se um id está na fila.
  bool isPending(String id) => _pending.any((item) => item.id == id);

  /// Regista uma operação de limpeza no histórico.
  void recordOperation({
    required String category,
    required String source,
    required String method,
    required int itemCount,
    required int selectedBytes,
    required bool success,
    required List<CleanupItemResult> results,
  }) {
    final operation = CleanupOperation(
      id: _nextId(),
      timestamp: DateTime.now(),
      category: category,
      source: source,
      method: method,
      itemCount: itemCount,
      selectedBytes: selectedBytes,
      success: success,
      results: List.unmodifiable(results),
    );
    _history.add(operation);
    _historyController.add(List.unmodifiable(_history.reversed));
  }

  /// Cópia imutável do histórico, mais recente primeiro.
  List<CleanupOperation> get history => List.unmodifiable(_history.reversed);

  /// A última operação registada, ou null.
  CleanupOperation? get lastOperation => _history.isEmpty ? null : _history.last;

  /// Limpa o histórico de operações.
  void clearHistory() {
    _history.clear();
    _historyController.add(List.unmodifiable(_history.reversed));
  }

  void dispose() {
    _pendingController.close();
    _historyController.close();
  }
}
