import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/widgets/media_thumbnail.dart';

/// Ecrã de ficheiros grandes — lista ordenada por tamanho.
class LargeFilesScreen extends StatefulWidget {
  const LargeFilesScreen({super.key});

  @override
  State<LargeFilesScreen> createState() => _LargeFilesScreenState();
}

class _LargeFilesScreenState extends State<LargeFilesScreen> {
  final StorageInventoryRepositoryImpl repository =
      StorageInventoryRepositoryImpl.shared;

  List<IndexedFile> _files = [];
  bool _loading = true;
  String? _error;
  final int _minSizeMB = 50; // filtro padrão: ficheiros > 50 MB
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _loadLargeFiles();
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _loadLargeFiles() async {
    setState(() => _loading = true);
    try {
      final minSizeBytes = _minSizeMB * 1024 * 1024;
      final files = await repository.queryFiles(
        minSize: minSizeBytes,
      );
      // Ordenar por tamanho decrescente
      files.sort((a, b) {
        final sa = a.sizeBytes ?? 0;
        final sb = b.sizeBytes ?? 0;
        return sb.compareTo(sa);
      });
      setState(() {
        _files = files;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  void _toggle(IndexedFile file) {
    setState(() {
      if (_selected.contains(file.id)) {
        _selected.remove(file.id);
      } else {
        _selected.add(file.id);
      }
    });
  }

  int get _selectedBytes {
    var total = 0;
    for (final file in _files) {
      if (_selected.contains(file.id)) total += file.sizeBytes ?? 0;
    }
    return total;
  }

  Future<void> _confirmTrash() async {
    if (_selected.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rever seleção'),
        content: Text(
          '${_selected.length} ficheiro(s) (${_formatBytes(_selectedBytes)}) '
          'vão abrir na revisão, um a um. Nada é eliminado sem confirmação.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.visibility_outlined),
            label: const Text('Abrir revisão'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final ids = _files
        .where((file) => _selected.contains(file.id))
        .map((file) => file.id)
        .toList();
    if (ids.isEmpty || !mounted) return;
    context.push(
      '/review/context',
      extra: {'title': 'Ficheiros grandes', 'fileIds': ids},
    );
  }

  String _formatDate(DateTime? date) {
    if (date == null) return 'data desconhecida';
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ficheiros grandes')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _buildError()
              : Column(
                  children: [
                    // Filtro de tamanho
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          const Text(
                            'Mínimo: ',
                            style: TextStyle(color: AppColors.textSecondary),
                          ),
                          Text('$_minSizeMB MB',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.orange)),
                          const Spacer(),
                          Text('${_files.length} ficheiros encontrados',
                              style: const TextStyle(
                                  color: AppColors.textMuted, fontSize: 12)),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _files.isEmpty
                          ? const Center(
                              child: Text('Nenhum ficheiro grande encontrado',
                                  style: TextStyle(color: AppColors.textSecondary)),
                            )
                          : ListView.builder(
                              itemCount: _files.length,
                              itemBuilder: (context, index) {
                                final file = _files[index];
                                return ListTile(
                                  leading: MediaThumbnail(
                                    uri: file.contentUri,
                                    size: 48,
                                    fallbackIcon: Icons.insert_drive_file,
                                    fallbackColor: AppColors.textMuted,
                                  ),
                                  title: Text(file.displayName ?? 'sem nome',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                  subtitle: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${_formatBytes(file.sizeBytes ?? 0)} • ${file.sourceKind ?? 'desconhecido'}',
                                        style: const TextStyle(
                                            color: AppColors.textMuted,
                                            fontSize: 12),
                                      ),
                                      Text(_formatDate(file.modifiedAt),
                                          style: const TextStyle(
                                              color: AppColors.textMuted,
                                              fontSize: 11)),
                                      if (file.protected)
                                        const Text('Protegido',
                                            style: TextStyle(
                                                color: AppColors.warning,
                                                fontSize: 10)),
                                    ],
                                  ),
                                  trailing: Checkbox(
                                    value: _selected.contains(file.id),
                                    onChanged: (_) => _toggle(file),
                                    activeColor: AppColors.orange,
                                  ),
                                  onTap: () => _toggle(file),
                                  onLongPress: () {
                                    showDialog(
                                      context: context,
                                      builder: (_) => _buildPreviewDialog(file),
                                    );
                                  },
                                );
                              },
                            ),
                    ),
                  ],
                ),
      bottomNavigationBar: _selected.isEmpty
          ? null
          : SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  border: Border(top: BorderSide(color: AppColors.border)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${_selected.length} selecionado(s)',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            _formatBytes(_selectedBytes),
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(_selected.clear),
                      child: const Text('Limpar'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: _confirmTrash,
                      icon: const Icon(Icons.visibility_outlined),
                      label: const Text('Rever seleção'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.error_outline, size: 64, color: AppColors.error),
          const SizedBox(height: 16),
          Text('Erro: $_error', style: const TextStyle(color: AppColors.error)),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _loadLargeFiles,
            icon: const Icon(Icons.refresh),
            label: const Text('Tentar novamente'),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewDialog(IndexedFile file) {
    return AlertDialog(
      title: Text(file.displayName ?? 'sem nome'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Tamanho: ${_formatBytes(file.sizeBytes ?? 0)}',
              style: const TextStyle(color: AppColors.textSecondary)),
          Text('MIME: ${file.mime ?? 'desconhecido'}',
              style: const TextStyle(color: AppColors.textSecondary)),
          Text('Modificado: ${_formatDate(file.modifiedAt)}',
              style: const TextStyle(color: AppColors.textSecondary)),
          Text('Fonte: ${file.sourceKind ?? 'desconhecido'}',
              style: const TextStyle(color: AppColors.textSecondary)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fechar'),
        ),
      ],
    );
  }
}
