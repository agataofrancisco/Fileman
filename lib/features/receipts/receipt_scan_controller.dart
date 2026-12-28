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

  /// Fotos candidatas sem registo, ainda por ler.
  final int photosLeft;

  /// Se está a ler fotos (só a pedido da pessoa).
  final bool isReadingPhotos;

  const ReceiptScanState({
    this.phase = ReceiptScanPhase.idle,
    this.done = 0,
    this.total = 0,
    this.unread = 0,
    this.found = 0,
    this.photosLeft = 0,
    this.isReadingPhotos = false,
  });

  bool get isPending =>
      phase == ReceiptScanPhase.running || phase == ReceiptScanPhase.paused;

  ReceiptScanState copyWith({
    ReceiptScanPhase? phase,
    int? done,
    int? total,
    int? unread,
    int? found,
    int? photosLeft,
    bool? isReadingPhotos,
  }) => ReceiptScanState(
    phase: phase ?? this.phase,
    done: done ?? this.done,
    total: total ?? this.total,
    unread: unread ?? this.unread,
    found: found ?? this.found,
    photosLeft: photosLeft ?? this.photosLeft,
    isReadingPhotos: isReadingPhotos ?? this.isReadingPhotos,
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
///
/// PDFs são lidos automaticamente. Fotos só depois de [readPhotos].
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

  /// As fotos só são lidas depois de [readPhotos]. O pedido acaba ao parar,
  /// ao terminar ou ao fechar a aplicação.
  bool _readPhotosRequested = false;
  bool _stopPhotos = false;
  bool _retrying = false;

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
    _retrying = true;
    state = state.copyWith(unread: 0);
    // Se havia fotos por ler, volta a pedi-las.
    if (state.photosLeft > 0) _readPhotosRequested = true;
    return resume();
  }

  /// Pede para ler as fotos candidatas sem registo. Só começa depois dos PDF.
  /// O pedido vale até parar, terminar ou fechar a aplicação.
  Future<void> readPhotos() {
    _readPhotosRequested = true;
    return resume();
  }

  /// Para a leitura de fotos depois da foto em curso. Os registos já gravados
  /// ficam guardados.
  void stopPhotos() {
    _stopPhotos = true;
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
    if (_disposed) return;
    // Não deixa o microtask de build() sobrescrever um erro já apurado.
    // Só retry() pode relançar a partir de erro.
    if (state.phase == ReceiptScanPhase.error && !_retrying) return;
    _retrying = false;
    final repository = ref.read(inventoryRepositoryProvider);
    final ocr = ref.read(ocrServiceProvider);
    final pendingPdf = <IndexedFile>[];
    final pendingPhotos = <IndexedFile>[];
    var found = 0;

    for (final file in await repository.publishedFiles()) {
      if (_unread.contains(file.id) ||
          !isReceiptCandidate(file) ||
          !_needsReading(repository.receiptFor(file.id))) {
        continue;
      }
      final named = matchReceiptName(file.displayName ?? '');
      if (named == null) {
        if (isPdf(file)) {
          pendingPdf.add(file);
        } else {
          pendingPhotos.add(file);
        }
      } else {
        await repository.saveReceipt(_record(file, named));
        found++;
      }
    }
    if (_disposed) return;

    final queue = sortIndexedFiles(pendingPdf);
    final alreadyDone = state.isPending ? state.done : 0;
    state = state.copyWith(
      phase: queue.isEmpty && !_readPhotosRequested
          ? ReceiptScanPhase.done
          : ReceiptScanPhase.running,
      done: alreadyDone,
      total: alreadyDone + queue.length,
      photosLeft: pendingPhotos.length,
      isReadingPhotos: false,
    );

    Future<void> publish() async {
      await repository.flushReceipts();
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
        if (_needsReading(repository.receiptFor(file.id))) {
          final match = matchReceiptText(result.text);
          await repository.saveReceipt(_record(file, match));
          if (match != null) found++;
        }
      } else {
        _unread.add(file.id);
        if (!result.isFileUnreadable &&
            ++engineFailures >= _maxEngineFailures) {
          _unread.clear();
          await publish();
          state = state.copyWith(phase: ReceiptScanPhase.error, unread: 0);
          return;
        }
      }
      state = state.copyWith(
        done: state.done + 1,
        unread: _unread.length,
        photosLeft: pendingPhotos.length,
      );
      if ((index + 1) % _batchSize == 0) await publish();
    }
    await publish();

    // Depois dos PDF, lê as fotos se a pessoa pediu.
    if (_readPhotosRequested && pendingPhotos.isNotEmpty && !_disposed) {
      _readPhotosRequested = false;
      state = state.copyWith(
        phase: ReceiptScanPhase.running,
        isReadingPhotos: true,
      );
      final photoQueue = sortIndexedFiles(pendingPhotos);
      var photoEngineFailures = 0;
      for (final (index, file) in photoQueue.indexed) {
        if (!_canRun) {
          await publish();
          if (!_disposed) state = state.copyWith(phase: ReceiptScanPhase.paused);
          return;
        }
        if (_stopPhotos) {
          _stopPhotos = false;
          await publish();
          if (!_disposed) {
            state = state.copyWith(
              phase: ReceiptScanPhase.done,
              isReadingPhotos: false,
            );
          }
          return;
        }
        final result = await ocr.recognizeTextFromUri(
          file.contentUri,
          isPdf: false,
        );
        if (_disposed) break;
        if (result.success) {
          photoEngineFailures = 0;
          if (_needsReading(repository.receiptFor(file.id))) {
            final match = matchReceiptText(result.text);
            await repository.saveReceipt(_record(file, match));
            if (match != null) found++;
          }
        } else {
          _unread.add(file.id);
          if (!result.isFileUnreadable &&
              ++photoEngineFailures >= _maxEngineFailures) {
            _unread.clear();
            await publish();
            state = state.copyWith(phase: ReceiptScanPhase.error, unread: 0);
            return;
          }
        }
        state = state.copyWith(
          done: state.done + 1,
          unread: _unread.length,
          photosLeft: photoQueue.length - index - 1,
        );
        if ((index + 1) % _batchSize == 0) await publish();
      }
      await publish();
    }

    if (!_disposed && state.phase != ReceiptScanPhase.error) {
      state = state.copyWith(
        phase: ReceiptScanPhase.done,
        isReadingPhotos: false,
      );
    }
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
