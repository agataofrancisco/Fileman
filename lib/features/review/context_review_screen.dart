import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/file_date.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/features/cleanup/cleanup_report_store.dart';
import 'package:livre/features/scanner/storage_service.dart';
import 'package:livre/widgets/media_thumbnail.dart';

/// Revisão contextual de fotos, vídeos, áudios e documentos.
///
/// Começa no item e na lista recebidos, percorre apenas essa seleção na ordem
/// apresentada, permite desfazer e só remove depois de confirmação explícita.
class ContextReviewScreen extends StatefulWidget {
  final Map<String, dynamic>? arguments;

  const ContextReviewScreen({super.key, this.arguments});

  @override
  State<ContextReviewScreen> createState() => _ContextReviewScreenState();
}

class _ContextReviewScreenState extends State<ContextReviewScreen> {
  final StorageInventoryRepositoryImpl _repository =
      StorageInventoryRepositoryImpl.shared;

  List<IndexedFile> _files = [];
  final Set<String> _marked = {};
  final Set<String> _kept = {};
  final List<_Decision> _history = [];
  int _index = 0;
  int _missing = 0;
  bool _loading = true;
  bool _busy = false;
  bool _finished = false;
  String _title = 'Revisão';
  String? _error;

  @override
  void initState() {
    super.initState();
    final arguments = widget.arguments ?? const <String, dynamic>{};
    _title = (arguments['title'] as String?) ?? 'Revisão';
    final ids = (arguments['fileIds'] as List?) ?? const [];
    _index = (arguments['startIndex'] as num?)?.toInt() ?? 0;
    _load(ids.map((id) => id.toString()).toList());
  }

  Future<void> _load(List<String> ids) async {
    final loaded = <IndexedFile>[];
    var missing = 0;
    for (final id in ids) {
      final file = await _repository.getFile(id);
      if (file == null) {
        missing++;
      } else {
        loaded.add(file);
      }
    }
    if (!mounted) return;
    setState(() {
      _files = loaded;
      _missing = missing;
      _index = _index.clamp(0, loaded.isEmpty ? 0 : loaded.length - 1);
      _loading = false;
    });
  }

  IndexedFile? get _current =>
      _index >= 0 && _index < _files.length ? _files[_index] : null;

  List<IndexedFile> get _markedFiles =>
      _files.where((file) => _marked.contains(file.id)).toList();

  int get _markedBytes =>
      _markedFiles.fold(0, (sum, file) => sum + (file.sizeBytes ?? 0));

  bool get _allTrash => _markedFiles.isNotEmpty &&
      _markedFiles.every((file) => !file.contentUri.startsWith('file:'));

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String _formatDate(DateTime? date) {
    if (date == null) return 'Sem data';
    final local = date.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/'
        '${local.month.toString().padLeft(2, '0')}/${local.year}';
  }

  void _decide({required bool marked}) {
    final file = _current;
    if (file == null || _busy) return;
    setState(() {
      _history.add(_Decision(fileId: file.id, index: _index, marked: marked));
      if (marked) {
        _marked.add(file.id);
      } else {
        _kept.add(file.id);
      }
      _advance();
    });
  }

  void _advance() {
    var next = _index + 1;
    while (next < _files.length &&
        (_marked.contains(_files[next].id) || _kept.contains(_files[next].id))) {
      next++;
    }
    if (next >= _files.length) {
      _finished = true;
    } else {
      _index = next;
    }
  }

  void _undo() {
    if (_history.isEmpty) return;
    setState(() {
      final last = _history.removeLast();
      _marked.remove(last.fileId);
      _kept.remove(last.fileId);
      _index = last.index;
      _finished = false;
    });
  }

  void _removeMarked(String id) {
    setState(() {
      _marked.remove(id);
      _history.removeWhere(
        (decision) => decision.fileId == id && decision.marked,
      );
    });
  }

  Future<void> _preview(IndexedFile file) async {
    final mime = file.mime ?? '';
    if (file.mediaKind == MediaKind.image) {
      await showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          backgroundColor: Colors.black,
          insetPadding: const EdgeInsets.all(12),
          child: InteractiveViewer(
            child: MediaThumbnail(
              uri: file.contentUri,
              size: MediaQuery.sizeOf(context).width,
              fallbackIcon: Icons.image_outlined,
              fallbackColor: AppColors.textMuted,
              borderRadius: 0,
            ),
          ),
        ),
      );
      return;
    }
    try {
      await StorageService.openMedia(file.contentUri, mime);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível abrir o ficheiro: $e')),
      );
    }
  }

  Future<void> _confirmSelection() async {
    if (_marked.isEmpty || _busy) return;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _SelectionSheet(
        files: _markedFiles,
        totalBytes: _markedBytes,
        allTrash: _allTrash,
        formatBytes: _formatBytes,
        onRemove: (id) {
          _removeMarked(id);
          Navigator.pop(context, false);
        },
        onConfirm: () => Navigator.pop(context, true),
      ),
    );
    if (confirmed == true && mounted) {
      await _executeRemoval();
    }
  }

  Future<void> _executeRemoval() async {
    final files = _markedFiles;
    if (files.isEmpty) return;
    setState(() => _busy = true);

    final trash = files
        .where((file) => !file.contentUri.startsWith('file:'))
        .toList();
    final permanent = files
        .where((file) => file.contentUri.startsWith('file:'))
        .toList();

    final results = <CleanupItemResult>[];
    try {
      if (trash.isNotEmpty) {
        results.addAll(await _trash(trash));
      }
      if (permanent.isNotEmpty) {
        final raw = await StorageService.deleteSharedFiles(
          permanent.map((file) => file.contentUri).toList(),
        );
        results.addAll(raw.map(CleanupItemResult.fromMap));
      }
    } catch (e) {
      results.addAll(
        files.map(
          (file) => CleanupItemResult(
            uri: file.contentUri,
            success: false,
            errorCode: 'EXCEPTION',
            errorMessage: e.toString(),
          ),
        ),
      );
    }

    if (!mounted) return;

    final byUri = {for (final result in results) result.uri: result};
    final succeededIds = <String>[];
    final failed = <IndexedFile>[];
    for (final file in files) {
      if (byUri[file.contentUri]?.success == true) {
        succeededIds.add(file.id);
      } else {
        failed.add(file);
      }
    }

    if (succeededIds.isNotEmpty) {
      await _repository.removeFiles(succeededIds);
    }

    CleanupReportStore.shared.recordOperation(
      category: trash.isNotEmpty && permanent.isEmpty ? 'review' : 'mixed',
      source: _title,
      method: permanent.isEmpty ? 'trash' : 'delete',
      itemCount: files.length,
      selectedBytes: _markedBytes,
      success: failed.isEmpty,
      results: results,
    );

    if (!mounted) return;
    setState(() {
      _busy = false;
      _files.removeWhere((file) => succeededIds.contains(file.id));
      _marked.removeAll(succeededIds);
      _kept.removeAll(succeededIds);
      _history.removeWhere(
        (decision) => succeededIds.contains(decision.fileId),
      );
      _index = _index.clamp(0, _files.isEmpty ? 0 : _files.length - 1);
      _finished = _files.isEmpty || _files.every(
        (file) => _marked.contains(file.id) || _kept.contains(file.id),
      );
    });

    if (failed.isNotEmpty) {
      CleanupReportStore.shared.addAllPending(
        failed.map(
          (file) => PendingCleanupItem(
            id: file.id,
            displayName: file.displayName ?? 'Sem nome',
            mime: file.mime,
            sizeBytes: file.sizeBytes,
            contentUri: file.contentUri,
            category: 'review',
            source: _title,
          ),
        ),
      );
    }

    await _showResult(
      total: files.length,
      success: succeededIds.length,
      failed: failed.length,
      method: permanent.isEmpty ? 'trash' : 'delete',
      hadFailures: failed.isNotEmpty,
    );
  }

  Future<List<CleanupItemResult>> _trash(List<IndexedFile> files) async {
    final uris = files.map((file) => file.contentUri).toList();
    final launched = await StorageService.trashUris(uris);
    if (launched['launched'] != true) {
      return files
          .map(
            (file) => CleanupItemResult(
              uri: file.contentUri,
              success: false,
              errorCode: 'DIALOG_NOT_LAUNCHED',
              errorMessage: 'O sistema não abriu o diálogo de lixo.',
            ),
          )
          .toList();
    }

    final completer = Completer<Map<String, dynamic>>();
    late StreamSubscription<Map<String, dynamic>> subscription;
    subscription = StorageService.trashResults.listen((event) {
      if (!completer.isCompleted) completer.complete(event);
    });
    try {
      final event = await completer.future.timeout(
        const Duration(minutes: 3),
        onTimeout: () => <String, dynamic>{'success': false, 'results': []},
      );
      final raw = (event['results'] as List?) ?? const [];
      final results = raw
          .map((entry) => CleanupItemResult.fromMap(entry as Map<String, dynamic>))
          .toList();
      if (results.isNotEmpty) return results;
      return files
          .map(
            (file) => CleanupItemResult(
              uri: file.contentUri,
              success: event['success'] == true,
              errorCode: event['success'] == true ? null : 'CANCELLED',
              errorMessage:
                  event['success'] == true ? null : 'Operação cancelada.',
            ),
          )
          .toList();
    } finally {
      await subscription.cancel();
    }
  }

  Future<void> _showResult({
    required int total,
    required int success,
    required int failed,
    required String method,
    required bool hadFailures,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(hadFailures ? 'Operação parcial' : 'Operação concluída'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$success de $total ${method == 'trash' ? 'itens enviados para a Reciclagem' : 'itens eliminados'}.',
            ),
            if (hadFailures) ...[
              const SizedBox(height: 8),
              Text(
                '$failed item(ns) não foram removidos e continuam disponíveis para nova revisão.',
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ],
            if (method == 'trash') ...[
              const SizedBox(height: 8),
              const Text(
                'Os ficheiros na Reciclagem podem continuar a ocupar espaço até serem eliminados definitivamente pelo sistema.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
            const SizedBox(height: 8),
            const Text(
              'O tamanho apresentado é o selecionado; não é uma medição de espaço efetivamente libertado.',
              style: TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ],
        ),
        actions: [
          if (hadFailures)
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                setState(() {
                  // As falhas continuam marcadas e voltam a estar disponíveis
                  // para nova revisão dentro desta mesma lista.
                  _finished = false;
                  _index = 0;
                });
              },
              child: const Text('Rever falhas'),
            ),
          if (method == 'trash')
            TextButton(
              onPressed: () async {
                final opened = await StorageService.openTrash();
                if (!context.mounted) return;
                if (!opened) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'A Reciclagem não está disponível neste dispositivo.',
                      ),
                    ),
                  );
                }
              },
              child: const Text('Ver Reciclagem'),
            ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              context.push('/cleanup-report');
            },
            child: const Text('Ver relatório'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Concluir'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (_files.isEmpty) {
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_title),
        actions: [
          if (_history.isNotEmpty)
            TextButton.icon(
              onPressed: _busy ? null : _undo,
              icon: const Icon(Icons.undo, size: 18),
              label: const Text('Desfazer'),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : _finished || _current == null
          ? _buildFinished()
          : _buildReviewer(),
      bottomNavigationBar: _marked.isEmpty
          ? null
          : SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  border: Border(top: BorderSide(color: AppColors.border)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${_marked.length} marcados',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            _formatBytes(_markedBytes),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    FilledButton(
                      onPressed: _busy ? null : _confirmSelection,
                      child: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text('Rever seleção'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildReviewer() {
    final file = _current!;
    final info = effectiveFileDate(
      file,
      paymentDate: _repository.paymentDateFor(file.id),
    );
    final isVideo = file.mediaKind == MediaKind.video;
    final isAudio = file.mediaKind == MediaKind.audio;
    final isDocument = file.mediaKind == MediaKind.document;

    return GestureDetector(
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        if (velocity < -250) {
          _decide(marked: true);
        } else if (velocity > 250) {
          _decide(marked: false);
        }
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Row(
            children: [
              Text(
                '${_index + 1} de ${_files.length}',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              if (_missing > 0) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '$_missing deixaram de estar disponíveis',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: () => _preview(file),
            child: Container(
              height: 320,
              decoration: BoxDecoration(
                color: AppColors.surfaceMuted,
                borderRadius: BorderRadius.circular(20),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MediaThumbnail(
                    uri: file.contentUri,
                    size: 320,
                    fallbackIcon: isVideo
                        ? Icons.videocam_outlined
                        : isAudio
                        ? Icons.audiotrack
                        : isDocument
                        ? Icons.description_outlined
                        : Icons.image_outlined,
                    fallbackColor: AppColors.textSecondary,
                    borderRadius: 0,
                  ),
                  if (isVideo || isAudio)
                    Center(
                      child: Container(
                        width: 66,
                        height: 66,
                        decoration: const BoxDecoration(
                          color: Colors.black54,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.play_arrow,
                          color: Colors.white,
                          size: 36,
                        ),
                      ),
                    ),
                  Positioned(
                    left: 14,
                    bottom: 14,
                    right: 14,
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          isVideo || isAudio ? 'Toca para reproduzir' : 'Toca para abrir',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            file.displayName ?? 'Sem nome',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 6),
          Text(
            '${_formatBytes(file.sizeBytes ?? 0)} · '
            '${_formatDate(info.date)} · ${info.origin.shortLabel}',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (file.protected) ...[
            const SizedBox(height: 6),
            Text(
              'Este ficheiro está protegido e não deve ser marcado.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.warning,
              ),
            ),
          ],
          const SizedBox(height: 28),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _decide(marked: false),
                  icon: const Icon(Icons.check, size: 18),
                  label: const Text('Manter'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _decide(marked: true),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Marcar'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.orange,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Desliza para a esquerda para marcar ou para a direita para manter.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _buildFinished() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.done_all, size: 54, color: AppColors.success),
            const SizedBox(height: 16),
            Text(
              _marked.isEmpty
                  ? 'Revisão concluída. Nada foi marcado.'
                  : 'Revisão concluída',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 8),
            Text(
              _marked.isEmpty
                  ? 'Todos os itens foram mantidos.'
                  : '${_marked.length} itens marcados · ${_formatBytes(_markedBytes)}.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            if (_marked.isNotEmpty)
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _busy ? null : _confirmSelection,
                  child: const Text('Rever seleção'),
                ),
              ),
            if (_history.isNotEmpty) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _undo,
                  icon: const Icon(Icons.undo, size: 18),
                  label: const Text('Desfazer última decisão'),
                ),
              ),
            ],
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => context.pop(),
                child: const Text('Voltar à lista'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Decision {
  final String fileId;
  final int index;
  final bool marked;

  const _Decision({
    required this.fileId,
    required this.index,
    required this.marked,
  });
}

class _SelectionSheet extends StatelessWidget {
  final List<IndexedFile> files;
  final int totalBytes;
  final bool allTrash;
  final String Function(int) formatBytes;
  final void Function(String id) onRemove;
  final VoidCallback onConfirm;

  const _SelectionSheet({
    required this.files,
    required this.totalBytes,
    required this.allTrash,
    required this.formatBytes,
    required this.onRemove,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Rever seleção',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${files.length} itens · ${formatBytes(totalBytes)}',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Fechar',
                  onPressed: () => Navigator.pop(context, false),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          const Divider(),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: files.length,
              separatorBuilder: (context, index) =>
                  const Divider(indent: 76),
              itemBuilder: (context, index) {
                final file = files[index];
                return ListTile(
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: MediaThumbnail(
                      uri: file.contentUri,
                      size: 46,
                      fallbackIcon: Icons.insert_drive_file_outlined,
                      fallbackColor: AppColors.textMuted,
                    ),
                  ),
                  title: Text(
                    file.displayName ?? 'Sem nome',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(formatBytes(file.sizeBytes ?? 0)),
                  trailing: IconButton(
                    tooltip: 'Retirar da seleção',
                    onPressed: () => onRemove(file.id),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                );
              },
            ),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  allTrash
                      ? 'Vai pedir ao sistema para mover os itens para a Reciclagem. Podem continuar a ocupar espaço até à eliminação definitiva.'
                      : 'Existem ficheiros que só suportam eliminação permanente. Esta ação não pode ser desfeita.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Text(
                  'O tamanho apresentado é o selecionado, não o espaço efetivamente libertado.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: onConfirm,
                    icon: Icon(
                      allTrash ? Icons.restore_from_trash : Icons.delete_forever,
                    ),
                    label: Text(
                      allTrash
                          ? 'Mover para a Reciclagem'
                          : 'Eliminar permanentemente',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
