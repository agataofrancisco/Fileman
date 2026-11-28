import 'package:flutter_test/flutter_test.dart';
import 'package:livre/features/cleanup/cleanup_report_store.dart';

void main() {
  group('CleanupReportStore', () {
    late CleanupReportStore store;

    setUp(() {
      store = CleanupReportStore.shared;
      store.clearPending();
      store.clearHistory();
    });

    test('fila começa vazia', () {
      expect(store.pendingCount, 0);
      expect(store.pendingBytes, 0);
    });

    test('adicionar e remover itens da fila', () {
      final a = PendingCleanupItem(
        id: 'a', displayName: 'A.jpg', sizeBytes: 100,
        contentUri: 'content://media/a', category: 'large_files', source: 'Ficheiros grandes',
      );
      final b = PendingCleanupItem(
        id: 'b', displayName: 'B.jpg', sizeBytes: 200,
        contentUri: 'content://media/b', category: 'duplicates', source: 'Duplicados',
      );

      store.addAllPending([a, b]);
      expect(store.pendingCount, 2);
      expect(store.pendingBytes, 300);
      expect(store.isPending('a'), isTrue);

      store.removePending('a');
      expect(store.pendingCount, 1);
      expect(store.pendingBytes, 200);
      expect(store.isPending('a'), isFalse);
      expect(store.isPending('b'), isTrue);

      store.clearPending();
      expect(store.pendingCount, 0);
      expect(store.pendingBytes, 0);
    });

    test('registar operação no histórico', () {
      final results = [
        CleanupItemResult(uri: 'u1', success: true),
        CleanupItemResult(uri: 'u2', success: false, errorCode: 'ERR'),
      ];

      store.recordOperation(
        category: 'large_files',
        source: 'Ficheiros grandes',
        method: 'trash',
        itemCount: 2,
        selectedBytes: 500,
        success: false,
        results: results,
      );

      expect(store.history.length, 1);
      final op = store.history.first;
      expect(op.category, 'large_files');
      expect(op.method, 'trash');
      expect(op.itemCount, 2);
      expect(op.selectedBytes, 500);
      expect(op.success, isFalse);
      expect(op.anyFailure, isTrue);
      expect(op.results.length, 2);
      expect(store.lastOperation, op);

      store.clearHistory();
      expect(store.history.isEmpty, isTrue);
      expect(store.lastOperation, isNull);
    });

    test('histórico ordenado mais recente primeiro', () {
      store.recordOperation(
        category: 'a', source: 'a', method: 'trash',
        itemCount: 1, selectedBytes: 10, success: true, results: [],
      );
      store.recordOperation(
        category: 'b', source: 'b', method: 'trash',
        itemCount: 2, selectedBytes: 20, success: true, results: [],
      );

      expect(store.history.length, 2);
      expect(store.history.first.category, 'b');
    });
  });
}
