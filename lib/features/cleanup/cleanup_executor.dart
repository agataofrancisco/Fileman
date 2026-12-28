import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';

import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/features/cleanup/cleanup_report_store.dart';
import 'package:livre/features/scanner/storage_service.dart';

/// Como cada ficheiro pode ser removido, decidido antes de confirmar.
class CleanupPlan {
  /// Aceitam Reciclagem.
  final List<IndexedFile> recyclable;

  /// Só podem ser apagados de vez.
  final List<IndexedFile> permanentOnly;

  /// Já não existem no telefone.
  final List<IndexedFile> missing;

  /// Esta aplicação não os consegue apagar.
  final List<IndexedFile> unsupported;

  /// URI a usar no pedido ao Android, por ficheiro que aceita Reciclagem.
  final Map<String, String> targets;

  const CleanupPlan({
    this.recyclable = const [],
    this.permanentOnly = const [],
    this.missing = const [],
    this.unsupported = const [],
    this.targets = const {},
  });

  int get removableCount => recyclable.length + permanentOnly.length;

  bool contains(String id) => [
    recyclable,
    permanentOnly,
    missing,
    unsupported,
  ].any((files) => files.any((file) => file.id == id));

  CleanupPlan where(bool Function(IndexedFile file) test) => CleanupPlan(
    recyclable: recyclable.where(test).toList(),
    permanentOnly: permanentOnly.where(test).toList(),
    missing: missing.where(test).toList(),
    unsupported: unsupported.where(test).toList(),
    targets: targets,
  );
}

class CleanupOutcome {
  final Set<String> trashedIds;
  final Set<String> deletedIds;
  final int failedCount;

  /// A pessoa recusou no diálogo do Android e nada foi removido.
  final bool isCancelled;

  const CleanupOutcome({
    required this.trashedIds,
    required this.deletedIds,
    required this.failedCount,
    required this.isCancelled,
  });

  Set<String> get removedIds => {...trashedIds, ...deletedIds};
  int get trashedCount => trashedIds.length;
}

/// Único sítio que remove ficheiros escolhidos numa revisão.
///
/// Só considera removido o que o Android confirmou.
class CleanupExecutor {
  static const batchSize = 500;

  final StorageInventoryRepositoryImpl repository;
  final Duration responseTimeout;

  const CleanupExecutor({
    required this.repository,
    this.responseTimeout = const Duration(minutes: 1),
  });

  Future<CleanupPlan> plan(List<IndexedFile> files) async {
    final resolved = await StorageService.resolveRemovalTargets([
      for (final file in files) file.contentUri,
    ]);
    final byUri = {for (final entry in resolved) entry['uri']: entry};
    final groups = <String, List<IndexedFile>>{};
    final targets = <String, String>{};
    for (final file in files) {
      final entry = byUri[file.contentUri];
      final target = entry?['target'] as String?;
      var kind = entry?['kind'] as String? ?? 'unsupported';
      if (kind == 'media' && target == null) kind = 'unsupported';
      if (kind == 'media') targets[file.id] = target!;
      groups.putIfAbsent(kind, () => []).add(file);
    }
    return CleanupPlan(
      recyclable: groups['media'] ?? const [],
      permanentOnly: groups['file'] ?? const [],
      missing: groups['missing'] ?? const [],
      unsupported: groups['unsupported'] ?? const [],
      targets: targets,
    );
  }

  /// Remove o que está no plano. Com [permanent], nada vai para a Reciclagem.
  Future<CleanupOutcome> run(
    CleanupPlan plan, {
    required bool permanent,
    required String source,
  }) async {
    final results = <CleanupItemResult>[];
    final trashed = <String>{};
    final deleted = <String>{};
    var stopped = false;
    var cancelled = false;

    for (
      var start = 0;
      start < plan.recyclable.length && !stopped;
      start += batchSize
    ) {
      final batch = plan.recyclable.sublist(
        start,
        min(start + batchSize, plan.recyclable.length),
      );
      final answer = await _askAndroid(batch, plan, permanent: permanent);
      results.addAll(answer);
      for (final (index, result) in answer.indexed) {
        if (result.success) {
          (permanent ? deleted : trashed).add(batch[index].id);
        }
      }
      // Quem recusa um lote não quer responder aos seguintes.
      stopped = answer.every((result) => !result.success);
      cancelled = answer.any((result) => result.errorCode == 'USER_CANCELLED');
    }

    for (
      var start = 0;
      start < plan.permanentOnly.length && !stopped;
      start += batchSize
    ) {
      final batch = plan.permanentOnly.sublist(
        start,
        min(start + batchSize, plan.permanentOnly.length),
      );
      final answer = await _deleteDirectly(batch);
      results.addAll(answer);
      for (final (index, result) in answer.indexed) {
        if (result.success) deleted.add(batch[index].id);
      }
    }

    final removed = {...trashed, ...deleted};
    try {
      await repository.removeFiles([
        ...removed,
        for (final file in plan.missing) file.id,
      ]);
    } on FileSystemException {
      // Os ficheiros já saíram do telefone e da lista em memória. A gravação
      // repete-se na próxima alteração ou análise.
    }
    final failedCount = plan.removableCount - removed.length;
    if (plan.removableCount > 0) {
      CleanupReportStore.shared.recordOperation(
        category: 'review',
        source: source,
        method: permanent || plan.recyclable.isEmpty ? 'delete' : 'trash',
        itemCount: plan.removableCount,
        selectedBytes: [
          ...plan.recyclable,
          ...plan.permanentOnly,
        ].fold(0, (sum, file) => sum + (file.sizeBytes ?? 0)),
        success: failedCount == 0,
        results: results,
      );
    }
    return CleanupOutcome(
      trashedIds: trashed,
      deletedIds: deleted,
      failedCount: failedCount,
      isCancelled: cancelled && removed.isEmpty,
    );
  }

  /// Um resultado por ficheiro de [batch], pela mesma ordem.
  Future<List<CleanupItemResult>> _askAndroid(
    List<IndexedFile> batch,
    CleanupPlan plan, {
    required bool permanent,
  }) async {
    final uris = [for (final file in batch) plan.targets[file.id]!];
    List<CleanupItemResult> allFailed(String code) => [
      for (final uri in uris)
        CleanupItemResult(uri: uri, success: false, errorCode: code),
    ];

    // Escuta antes de pedir, para não perder uma resposta rápida.
    final response = Completer<Map<String, dynamic>>();
    final subscription = StorageService.trashResults.listen((event) {
      if (!response.isCompleted) response.complete(event);
    });
    try {
      final launched = permanent
          ? await StorageService.deleteUrisPermanently(uris)
          : await StorageService.trashUris(uris);
      if (launched['launched'] != true) return allFailed('DIALOG_NOT_LAUNCHED');
      final event = await _waitForAnswer(response.future);
      final byUri = {
        for (final raw in (event['results'] as List? ?? const []))
          (raw as Map)['uri']: CleanupItemResult.fromMap(
            raw.cast<String, dynamic>(),
          ),
      };
      return [
        for (final uri in uris)
          byUri[uri] ??
              CleanupItemResult(
                uri: uri,
                success: false,
                errorCode: 'NO_RESULT',
              ),
      ];
    } on TimeoutException {
      return allFailed('NO_RESPONSE');
    } on StorageException {
      return allFailed('REQUEST_FAILED');
    } finally {
      unawaited(subscription.cancel());
    }
  }

  /// Enquanto o diálogo do Android está à frente, a pessoa ainda está a decidir
  /// e não há limite. O limite só conta com a aplicação outra vez activa.
  Future<Map<String, dynamic>> _waitForAnswer(
    Future<Map<String, dynamic>> answer,
  ) async {
    while (true) {
      try {
        return await answer.timeout(responseTimeout);
      } on TimeoutException {
        final lifecycle = WidgetsBinding.instance.lifecycleState;
        if (lifecycle == null || lifecycle == AppLifecycleState.resumed) {
          rethrow;
        }
      }
    }
  }

  Future<List<CleanupItemResult>> _deleteDirectly(
    List<IndexedFile> files,
  ) async {
    Map<String, CleanupItemResult> byUri;
    try {
      final raw = await StorageService.deleteSharedFiles([
        for (final file in files) file.contentUri,
      ]);
      byUri = {
        for (final entry in raw)
          entry['uri'] as String: CleanupItemResult.fromMap(entry),
      };
    } on StorageException {
      byUri = const {};
    }
    return [
      for (final file in files)
        byUri[file.contentUri] ??
            CleanupItemResult(
              uri: file.contentUri,
              success: false,
              errorCode: 'NOT_DELETED',
            ),
    ];
  }
}
