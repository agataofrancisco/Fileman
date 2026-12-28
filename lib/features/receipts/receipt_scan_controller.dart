import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:livre/app/di/app_module.dart';
import 'package:livre/domain/entities/file_date.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/receipt_record.dart';
import 'package:livre/features/receipts/receipt_recognizer.dart';
import 'package:livre/features/scanner/scan_status_provider.dart';
import 'package:livre/features/scanner/scanner_service.dart';

enum ReceiptScanPhase { idle, running, paused, done, error }

class ReceiptScanState {
  final ReceiptScanPhase phase;
  final int done;
  final int total;
  final int unread;

  /// Comprovativos já gravados nesta sessão; muda quando há novos para mostrar.
  final int found;

  const ReceiptScanState({
    this.phase = ReceiptScanPhase.idle,
    this.done = 0,
    this.total = 0,
    this.unread = 0,
    this.found = 0,
  });

  bool get isPending =>
      phase == ReceiptScanPhase.running || phase == ReceiptScanPhase.paused;

  ReceiptScanState copyWith({
    ReceiptScanPhase? phase,
    int? done,
    int? total,
    int? unread,
    int? found,
  }) => ReceiptScanState(
    phase: phase ?? this.phase,
    done: done ?? this.done,
    total: total ?? this.total,
    unread: unread ?? this.unread,
    found: found ?? this.found,
  );
}

final receiptScanProvider =
    NotifierProvider<ReceiptScanController, ReceiptScanState>(
      ReceiptScanController.new,
    );

/// Reconhece comprovativos no telefone, um ficheiro de cada vez.
///
/// Só corre com a aplicação em primeiro plano e sem análise em curso. Guarda
/// apenas metadados: o texto lido nunca sai desta classe.
class ReceiptScanController extends Notifier<ReceiptScanState> {
  static const _batchSize = 25;

  /// Falhas seguidas do leitor (e não do ficheiro) antes de desistir.
  static const _maxEngineFailures = 10;

  final Set<String> _unread = {};
  bool _running = false;

  /// Pediram para continuar a meio de uma passagem: há outra a seguir.
  bool _runAgain = false;
  bool _background = false;
  bool _disposed = false;

  @override
  ReceiptScanState build() {
    final lifecycle = AppLifecycleListener(
      onHide: () => _background = true,
      onResume: () {
        _background = false;
        unawaited(resume());
      },
    );
    ref.listen(scanStatusProvider, (_, _) => unawaited(resume()));
    ref.onDispose(() {
      _disposed = true;
      lifecycle.dispose();
    });
    scheduleMicrotask(resume);
    return const ReceiptScanState();
  }

  bool get _canRun {
    if (_disposed || _background) return false;
    final scan = ref.read(scanStatusProvider);
    return scan != ScannerStatus.scanning && scan != ScannerStatus.paused;
  }

  /// Volta a tentar também os ficheiros que falharam nesta sessão.
  Future<void> retry() {
    _unread.clear();
    state = state.copyWith(unread: 0);
    return resume();
  }

  Future<void> resume() async {
    if (!_canRun) return;
    if (_running) {
      _runAgain = true;
      return;
    }
    _running = true;
    try {
      await _run();
    } catch (_) {
      if (!_disposed) state = state.copyWith(phase: ReceiptScanPhase.error);
    } finally {
      _running = false;
    }
    if (_runAgain) {
      _runAgain = false;
      await resume();
    }
  }

  Future<void> _run() async {
    final repository = ref.read(inventoryRepositoryProvider);
    final ocr = ref.read(ocrServiceProvider);
    final pending = <IndexedFile>[];
    var found = 0;

    for (final file in await repository.publishedFiles()) {
      if (_unread.contains(file.id) ||
          !isReceiptCandidate(file) ||
          !_needsReading(repository.receiptFor(file.id))) {
        continue;
      }
      final named = matchReceiptName(file.displayName ?? '');
      if (named == null) {
        pending.add(file);
      } else {
        await repository.saveReceipt(_record(file, named), persist: false);
        found++;
      }
    }
    if (_disposed) return;

    final queue = [
      ...sortIndexedFiles(pending.where(isPdf).toList()),
      ...sortIndexedFiles(pending.where((file) => !isPdf(file)).toList()),
    ];
    final alreadyDone = state.isPending ? state.done : 0;
    state = state.copyWith(
      phase: queue.isEmpty ? null : ReceiptScanPhase.running,
      done: alreadyDone,
      total: alreadyDone + queue.length,
    );

    Future<void> publish() async {
      await repository.flush();
      if (_disposed || found == 0) return;
      state = state.copyWith(found: state.found + found);
      found = 0;
    }

    if (found > 0) await publish();
    var engineFailures = 0;
    for (final (index, file) in queue.indexed) {
      if (!_canRun) {
        await publish();
        if (!_disposed) state = state.copyWith(phase: ReceiptScanPhase.paused);
        return;
      }
      final result = await ocr.recognizeTextFromUri(
        file.contentUri,
        isPdf: isPdf(file),
      );
      if (_disposed) break;
      if (result.success) {
        engineFailures = 0;
        // A pessoa pode ter indicado a data enquanto o ficheiro era lido.
        if (_needsReading(repository.receiptFor(file.id))) {
          final match = matchReceiptText(result.text);
          await repository.saveReceipt(_record(file, match), persist: false);
          if (match != null) found++;
        }
      } else {
        _unread.add(file.id);
        if (!result.isFileUnreadable &&
            ++engineFailures >= _maxEngineFailures) {
          // A culpa é do leitor: estes ficheiros continuam por ler.
          _unread.clear();
          await publish();
          state = state.copyWith(phase: ReceiptScanPhase.error, unread: 0);
          return;
        }
      }
      state = state.copyWith(done: state.done + 1, unread: _unread.length);
      if ((index + 1) % _batchSize == 0) await publish();
    }
    await publish();
    if (!_disposed) state = state.copyWith(phase: ReceiptScanPhase.done);
  }

  bool _needsReading(ReceiptRecord? record) =>
      record == null ||
      (!record.isReceipt &&
          !record.dateCorrectedByUser &&
          record.taxonomyVersion != localRulesVersion);

  ReceiptRecord _record(IndexedFile file, ReceiptMatch? match) => ReceiptRecord(
    fileId: file.id,
    category: match == null ? 'other' : 'receipt',
    paymentDate: match?.date,
    confidence: match == null ? 0 : 0.9,
    reasonCodes: [match?.reasonCode ?? 'sem-termos-de-comprovativo'],
    taxonomyVersion: localRulesVersion,
    updatedAt: DateTime.now(),
  );
}
