import 'package:flutter/material.dart';
import 'dart:async';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/features/scanner/storage_service.dart';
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
  StreamSubscription<Map<String, dynamic>>? _trashSub;

  @override
  void initState() {
    super.initState();
    _trashSub = StorageService.trashResults.listen((event) {
      if (!mounted) return;
      final success = event['success'] == true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            success
                ? 'Pedido concluído. A lista será atualizada.'
                : 'Operação cancelada. Nada foi eliminado.',
          ),
          backgroundColor:
              success ? const Color(0xFF22C55E) : const Color(0xFFF59E0B),
        ),
      );
      if (success) {
        setState(_selected.clear);
        _loadLargeFiles();
      }
    });
    _loadLargeFiles();
  }

  @override
  void dispose() {
    _trashSub?.cancel();
    super.dispose();
  }

  Future<void> _loadLargeFiles() async {
    setState(() => _loading = true);
    try {
      final minSizeBytes = _minSizeMB * 1024 * 1024;
      final files = await repository.queryFiles(
        minSize: minSizeBytes,
        limit: 200,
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
    final uris = _files
        .where((file) => _selected.contains(file.id))
        .map((file) => file.contentUri)
        .where((uri) => uri.isNotEmpty)
        .toList();
    if (uris.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF151B2A),
        title: const Text('Mover para o lixo',
            style: TextStyle(color: Colors.white)),
        content: Text(
          'Vai pedir ao sistema para mover ${_selected.length} ficheiro(s) '
          '(${_formatBytes(_selectedBytes)}) para o lixo. '
          'Nada é eliminado sem a confirmação do sistema.',
          style: const TextStyle(color: Color(0xFF94A3B8)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Continuar'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      final result = await StorageService.trashUris(uris);
      final launched = result['launched'] == true;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            launched
                ? 'Confirme no diálogo do sistema. Nada é eliminado sem a sua confirmação.'
                : 'O sistema não abriu o diálogo de lixo (requer Android 11+).',
          ),
          backgroundColor:
              launched ? const Color(0xFF8B5CF6) : const Color(0xFFF59E0B),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Falha ao pedir eliminação: $e'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    }
  }

  String _formatDate(DateTime? date) {
    if (date == null) return 'data desconhecida';
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ficheiros grandes'),
        backgroundColor: const Color(0xFF0B0F19),
      ),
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
                          const Text('Mínimo: ', style: TextStyle(color: Color(0xFF94A3B8))),
                          Text('$_minSizeMB MB',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, color: Color(0xFF8B5CF6))),
                          const Spacer(),
                          Text('${_files.length} ficheiros encontrados',
                              style: const TextStyle(color: Color(0xFF64748B), fontSize: 12)),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _files.isEmpty
                          ? const Center(
                              child: Text('Nenhum ficheiro grande encontrado',
                                  style: TextStyle(color: Color(0xFF94A3B8))),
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
                                    fallbackColor: Colors.grey,
                                  ),
                                  title: Text(file.displayName ?? 'sem nome',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                  subtitle: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${_formatBytes(file.sizeBytes ?? 0)} • ${file.sourceKind ?? 'desconhecido'}',
                                        style: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
                                      ),
                                      Text(_formatDate(file.modifiedAt),
                                          style: const TextStyle(color: Color(0xFF64748B), fontSize: 11)),
                                      if (file.protected)
                                        const Text('Protegido',
                                            style: TextStyle(color: Color(0xFFF59E0B), fontSize: 10)),
                                    ],
                                  ),
                                  trailing: Checkbox(
                                    value: _selected.contains(file.id),
                                    onChanged: (_) => _toggle(file),
                                    activeColor: const Color(0xFF8B5CF6),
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
                  color: Color(0xFF151B2A),
                  border: Border(top: BorderSide(color: Color(0xFF1E293B))),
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
                              color: Color(0xFF94A3B8),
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
                    ElevatedButton.icon(
                      onPressed: _confirmTrash,
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Mover para lixo'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFEF4444),
                      ),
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
          const Icon(Icons.error_outline, size: 64, color: Color(0xFFEF4444)),
          const SizedBox(height: 16),
          Text('Erro: $_error', style: const TextStyle(color: Color(0xFFEF4444))),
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
      backgroundColor: const Color(0xFF151B2A),
      title: Text(file.displayName ?? 'sem nome', style: const TextStyle(color: Colors.white)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Tamanho: ${_formatBytes(file.sizeBytes ?? 0)}',
              style: const TextStyle(color: Color(0xFF94A3B8))),
          Text('MIME: ${file.mime ?? 'desconhecido'}',
              style: const TextStyle(color: Color(0xFF94A3B8))),
          Text('Modificado: ${_formatDate(file.modifiedAt)}',
              style: const TextStyle(color: Color(0xFF94A3B8))),
          Text('Fonte: ${file.sourceKind ?? 'desconhecido'}',
              style: const TextStyle(color: Color(0xFF94A3B8))),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fechar', style: TextStyle(color: Color(0xFF8B5CF6))),
        ),
      ],
    );
  }
}
