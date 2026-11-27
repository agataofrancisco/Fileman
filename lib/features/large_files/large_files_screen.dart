import 'package:flutter/material.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';

/// Ecrã de ficheiros grandes — lista ordenada por tamanho.
class LargeFilesScreen extends StatefulWidget {
  const LargeFilesScreen({super.key});

  @override
  State<LargeFilesScreen> createState() => _LargeFilesScreenState();
}

class _LargeFilesScreenState extends State<LargeFilesScreen> {
  final StorageInventoryRepositoryImpl repository = StorageInventoryRepositoryImpl();

  List<IndexedFile> _files = [];
  bool _loading = true;
  String? _error;
  int _minSizeMB = 50; // filtro padrão: ficheiros > 50 MB

  @override
  void initState() {
    super.initState();
    _loadLargeFiles();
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
                          Text('${_minSizeMB} MB',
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
                                  leading: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.network(
                                      file.contentUri,
                                      width: 48,
                                      height: 48,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => Icon(Icons.insert_drive_file, size: 24, color: Colors.grey),
                                    ),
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
                                    value: false,
                                    onChanged: (_) {},
                                    activeColor: const Color(0xFF8B5CF6),
                                  ),
                                  onTap: () {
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
