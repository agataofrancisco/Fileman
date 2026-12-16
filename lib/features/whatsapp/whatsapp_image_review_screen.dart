import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/features/cleanup/cleanup_report_store.dart';
import 'package:livre/features/scanner/storage_service.dart';
import 'package:livre/features/whatsapp/whatsapp_media_service.dart';
import 'package:livre/widgets/media_thumbnail.dart';

/// Revisão visual da média de imagens do WhatsApp acessível pelo MediaStore.
/// Deslizar para a direita mantém o ficheiro; para a esquerda põe-no na fila
/// de revisão. A eliminação só ocorre depois da confirmação do Android.
class WhatsappImageReviewScreen extends StatefulWidget {
  final String? treeUri;
  final WhatsappMediaFilter filter;
  final String? folderPath;

  const WhatsappImageReviewScreen({
    super.key,
    this.treeUri,
    this.filter = WhatsappMediaFilter.images,
    this.folderPath,
  });

  @override
  State<WhatsappImageReviewScreen> createState() =>
      _WhatsappImageReviewScreenState();
}

class _SwipeDecision {
  final WhatsappMediaItem item;
  final bool delete;

  const _SwipeDecision(this.item, this.delete);
}

class _WhatsappImageReviewScreenState extends State<WhatsappImageReviewScreen> {
  final WhatsappMediaService _service = WhatsappMediaService();
  final List<WhatsappMediaItem> _images = [];
  final List<WhatsappMediaItem> _toDelete = [];
  final List<_SwipeDecision> _undo = [];

  bool _loading = true;
  bool _limited = false;
  String? _error;
  int _index = 0;
  int _kept = 0;
  int _listed = 0;
  double _dragX = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _listed = 0;
    });
    try {
      final permission = await StorageService.checkMediaPermissions();
      final progress = (int count) {
        if (mounted) setState(() => _listed = count);
      };
      final snapshot = widget.treeUri == null
          ? await _service.loadFromMediaStore(
              filter: widget.filter,
              sort: WhatsappSort.dateDesc,
              onProgress: progress,
            )
          : await _service.loadFromSaf(
              treeUri: widget.treeUri!,
              filter: widget.filter,
              sort: WhatsappSort.dateDesc,
              onProgress: progress,
            );
      final selectedFolder =
          widget.folderPath == null || widget.folderPath!.isEmpty
          ? null
          : snapshot.findFolder(widget.folderPath!);
      final images =
          (selectedFolder == null
                  ? snapshot.folders.expand((folder) => folder.allFiles)
                  : selectedFolder.allFiles)
              .where((item) => item.uri.isNotEmpty)
              .toList();
      if (!mounted) return;
      setState(() {
        _images
          ..clear()
          ..addAll(images);
        _limited = permission['limited'] == true;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _decide(bool delete) {
    if (_index >= _images.length) return;
    final item = _images[_index];
    setState(() {
      _undo.add(_SwipeDecision(item, delete));
      if (delete) {
        _toDelete.add(item);
      } else {
        _kept++;
      }
      _index++;
      _dragX = 0;
    });
  }

  void _undoLast() {
    if (_undo.isEmpty) return;
    final decision = _undo.removeLast();
    setState(() {
      _index = math.max(0, _index - 1);
      if (decision.delete) {
        _toDelete.remove(decision.item);
      } else {
        _kept = math.max(0, _kept - 1);
      }
      _dragX = 0;
    });
  }

  int get _pendingBytes =>
      _toDelete.fold(0, (sum, item) => sum + item.sizeBytes);

  void _queueForReview() {
    final store = CleanupReportStore.shared;
    store.addAllPending(
      _toDelete
          .where((item) => !store.isPending(item.uri))
          .map(
            (item) => PendingCleanupItem(
              id: item.uri,
              displayName: item.displayName,
              mime: item.mime,
              sizeBytes: item.sizeBytes,
              contentUri: item.uri,
              category: 'whatsapp',
              source: 'WhatsApp — revisão por deslize',
            ),
          ),
    );
    context.push('/review');
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final finished = !_loading && _error == null && _index >= _images.length;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.filter == WhatsappMediaFilter.videos
              ? 'Rever vídeos'
              : widget.filter == WhatsappMediaFilter.images
              ? 'Rever imagens'
              : 'Rever ficheiros',
        ),
        backgroundColor: AppColors.background,
        actions: [
          IconButton(
            tooltip: 'Desfazer última escolha',
            onPressed: _undo.isEmpty || _loading ? null : _undoLast,
            icon: const Icon(Icons.undo),
          ),
        ],
      ),
      body: _loading
          ? _buildLoading()
          : _error != null
          ? _buildError()
          : _images.isEmpty
          ? _buildEmpty()
          : finished
          ? _buildFinished()
          : _buildReview(),
    );
  }

  Widget _buildLoading() => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 20),
          Text('A ler todos os itens acessíveis… $_listed lidos'),
          const SizedBox(height: 8),
          const Text(
            'O tempo depende da quantidade de imagens e das permissões do Android.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ],
      ),
    ),
  );

  Widget _buildError() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Não foi possível ler as imagens: $_error'),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            label: const Text('Tentar novamente'),
          ),
        ],
      ),
    ),
  );

  Widget _buildEmpty() => const Center(
    child: Padding(
      padding: EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.photo_library_outlined, size: 56),
          SizedBox(height: 16),
          Text(
            'Nenhum ficheiro do WhatsApp apareceu nesta pasta.',
            textAlign: TextAlign.center,
          ),
          SizedBox(height: 12),
          Text(
            'Confirma o acesso ao armazenamento para mostrar a média não indexada.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ],
      ),
    ),
  );

  Widget _buildReview() {
    final item = _images[_index];
    final progress = _index / _images.length;
    final dragLabel = _dragX < -20
        ? 'ELIMINAR'
        : _dragX > 20
        ? 'GUARDAR'
        : null;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: LinearProgressIndicator(value: progress)),
                const SizedBox(width: 12),
                Text('${_index + 1}/${_images.length}'),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Guardadas: $_kept',
                  style: const TextStyle(color: AppColors.success),
                ),
                Text(
                  'Para rever: ${_toDelete.length}',
                  style: const TextStyle(color: AppColors.error),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_limited)
              const Text(
                'Acesso parcial: só aparecem os ficheiros autorizados no Android.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.warning, fontSize: 12),
              ),
            Expanded(
              child: Center(
                child: GestureDetector(
                  onTap: item.isVideo
                      ? () => StorageService.openMedia(
                          item.uri,
                          item.mime ?? 'video/*',
                        )
                      : null,
                  onHorizontalDragUpdate: (details) =>
                      setState(() => _dragX += details.delta.dx),
                  onHorizontalDragEnd: (details) {
                    final velocity = details.primaryVelocity ?? 0;
                    if (_dragX < -100 || velocity < -600) {
                      _decide(true);
                    } else if (_dragX > 100 || velocity > 600) {
                      _decide(false);
                    } else {
                      setState(() => _dragX = 0);
                    }
                  },
                  child: Transform.translate(
                    offset: Offset(_dragX, 0),
                    child: Transform.rotate(
                      angle: (_dragX / 1800).clamp(-0.12, 0.12),
                      child: Card(
                        clipBehavior: Clip.antiAlias,
                        color: AppColors.surface,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Positioned.fill(
                              child: FittedBox(
                                fit: BoxFit.cover,
                                child: MediaThumbnail(
                                  key: ValueKey(item.uri),
                                  uri: item.uri,
                                  size: 440,
                                  fallbackIcon: item.isVideo
                                      ? Icons.video_file_outlined
                                      : Icons.image_outlined,
                                  fallbackColor: AppColors.orange,
                                  borderRadius: 0,
                                ),
                              ),
                            ),
                            if (item.isVideo)
                              const Center(
                                child: Icon(
                                  Icons.play_circle_fill,
                                  color: Colors.white,
                                  size: 68,
                                ),
                              ),
                            if (dragLabel != null)
                              Align(
                                alignment: dragLabel == 'ELIMINAR'
                                    ? Alignment.topRight
                                    : Alignment.topLeft,
                                child: Container(
                                  margin: const EdgeInsets.all(18),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: dragLabel == 'ELIMINAR'
                                        ? AppColors.error
                                        : AppColors.success,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    dragLabel,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              item.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              '${_formatBytes(item.sizeBytes)} • ${item.relativePath ?? 'WhatsApp'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _decide(true),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Eliminar'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.error,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _decide(false),
                    icon: const Icon(Icons.bookmark_outline),
                    label: const Text('Guardar'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.success,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Desliza para a esquerda para eliminar; para a direita para guardar.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFinished() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.check_circle_outline,
            size: 64,
            color: AppColors.success,
          ),
          const SizedBox(height: 16),
          Text('${_images.length} ficheiros revistos'),
          const SizedBox(height: 8),
          Text('Mantidas: $_kept'),
          Text(
            'Para revisão de eliminação: ${_toDelete.length} • ${_formatBytes(_pendingBytes)}',
          ),
          const SizedBox(height: 20),
          if (_toDelete.isNotEmpty)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _queueForReview,
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('Rever itens marcados para eliminar'),
              ),
            ),
          if (_toDelete.isEmpty)
            const Text('Nenhum ficheiro foi marcado para eliminação.'),
          const SizedBox(height: 12),
          const Text(
            'As escolhas para guardar só significam manter os ficheiros onde estão. Nada é apagado aqui.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
        ],
      ),
    ),
  );
}
