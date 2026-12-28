import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:livre/app/format/storage_size.dart';
import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/file_date.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/features/cleanup/cleanup_executor.dart';
import 'package:livre/features/cleanup/cleanup_report_store.dart';
import 'package:livre/features/cleanup/cleanup_sheet.dart';
import 'package:livre/features/cleanup/media_cleanup_builder.dart';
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
    setState(() => _busy = true);
    try {
      final outcome = await reviewAndRemove(
        context,
        executor: CleanupExecutor(repository: _repository),
        items: [
          for (final file in _markedFiles)
            CleanupItem(
              file: file,
              date: effectiveFileDate(
                file,
                paymentDate: _repository.paymentDateFor(file.id),
              ).date?.toLocal(),
            ),
        ],
        type: null,
        now: DateTime.now(),
        source: _title,
        onRemove: _removeMarked,
      );
      if (outcome != null) await _applyOutcome(outcome);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Fica só com o que continua no telefone; o que falhou mantém a marca.
  Future<void> _applyOutcome(CleanupOutcome outcome) async {
    final left = <String>{};
    for (final file in _files) {
      if (await _repository.getFile(file.id) != null) left.add(file.id);
    }
    if (!mounted) return;
    setState(() {
      _files.removeWhere((file) => !left.contains(file.id));
      _marked.retainAll(left);
      _kept.retainAll(left);
      _history.clear();
      _index = _index.clamp(0, _files.isEmpty ? 0 : _files.length - 1);
      _finished = _files.every(
        (file) => _marked.contains(file.id) || _kept.contains(file.id),
      );
    });
    if (outcome.failedCount > 0 && !outcome.isCancelled) {
      CleanupReportStore.shared.addAllPending(
        _markedFiles.map(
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
    if (_files.isEmpty) context.pop();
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
                            '${_marked.length} ${_marked.length == 1 ? 'marcado' : 'marcados'}',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            formatStorageSize(_markedBytes),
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
                          : const Text('Rever selecção'),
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
            '${formatStorageSize(file.sizeBytes ?? 0)} · '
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
                  : '${_marked.length} itens marcados · ${formatStorageSize(_markedBytes)}.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            if (_marked.isNotEmpty)
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _busy ? null : _confirmSelection,
                  child: const Text('Rever selecção'),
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
