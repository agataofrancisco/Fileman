import 'package:flutter/material.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/storage_usage.dart';

/// Ecrã do Explorer — lista de ficheiros por categoria com filtros.
///
/// Mostra ficheiros indexados com miniaturas (via URI), tamanho, data e fonte.
/// Cada ficheiro pode ser selecionado para revisão/eliminação.
class ExplorerScreen extends StatefulWidget {
  final String category;

  const ExplorerScreen({super.key, required this.category});

  @override
  State<ExplorerScreen> createState() => _ExplorerScreenState();
}

class _ExplorerScreenState extends State<ExplorerScreen> {
  final StorageInventoryRepositoryImpl repository =
      StorageInventoryRepositoryImpl();

  List<IndexedFile> _files = [];
  bool _loading = true;
  String? _error;
  int _limit = 100;
  int _offset = 0;
  bool _hasMore = true;

  @override
  void initState() {
    super.initState();
    _loadFiles();
  }

  Future<void> _loadFiles({bool refresh = false}) async {
    if (refresh) {
      _offset = 0;
      _hasMore = true;
      _files = [];
    }
    try {
      final files = await repository.queryFiles(
        limit: _limit,
        offset: _offset,
      );
      final cat = _parseCategory(widget.category);
      final filtered = files.where((f) => _categorizeFile(f) == cat).toList();
      setState(() {
        if (refresh) _files = filtered;
        _files.addAll(filtered);
        _offset += filtered.length;
        _hasMore = filtered.length == _limit;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  FileCategory _parseCategory(String name) {
    try {
      return FileCategory.values.firstWhere((c) => c.name == name);
    } catch (_) {
      return FileCategory.other;
    }
  }

  FileCategory _categorizeFile(IndexedFile file) {
    if (file.sourceKind == 'whatsapp_media') return FileCategory.whatsapp;
    switch (file.mediaKind) {
      case MediaKind.image: return FileCategory.images;
      case MediaKind.video: return FileCategory.videos;
      case MediaKind.audio: return FileCategory.audio;
      case MediaKind.document: return FileCategory.documents;
      default: return FileCategory.other;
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
    final cat = _parseCategory(widget.category);
    return Scaffold(
      appBar: AppBar(
        title: Text(cat.label),
        backgroundColor: const Color(0xFF0B0F19),
      ),
      body: _buildBody(cat),
    );
  }

  Widget _buildBody(FileCategory cat) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return _buildError();
    if (_files.isEmpty) return _buildEmpty(cat);

    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            itemCount: _files.length + (_hasMore ? 1 : 0),
            itemBuilder: (context, index) {
              if (index == _files.length) {
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: Center(
                    child: OutlinedButton(
                      onPressed: () => _loadFiles(),
                      child: const Text('Carregar mais'),
                    ),
                  ),
                );
              }
              final file = _files[index];
              return _buildFileTile(file);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildError() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.error_outline, size: 64, color: Color(0xFFEF4444)),
          const SizedBox(height: 16),
          Text('Erro: $_error',
              style: const TextStyle(color: Color(0xFFEF4444))),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: () => _loadFiles(refresh: true),
            icon: const Icon(Icons.refresh),
            label: const Text('Tentar novamente'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty(FileCategory cat) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.folder_open, size: 64, color: Color(0xFF64748B)),
          const SizedBox(height: 16),
          Text('Nenhum ${cat.label.toLowerCase()} encontrado',
              style: const TextStyle(color: Color(0xFF94A3B8))),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.arrow_back),
            label: const Text('Voltar ao dashboard'),
          ),
        ],
      ),
    );
  }

  Widget _buildFileTile(IndexedFile file) {
    final cat = _categorizeFile(file);
    return ListTile(
      leading: file.width != null && file.height != null && file.width! > 0
          ? ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(
                file.contentUri,
                width: 48,
                height: 48,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Icon(_getIcon(cat), color: _getColor(cat)),
              ),
            )
          : Icon(_getIcon(cat), color: _getColor(cat), size: 28),
      title: Text(file.displayName ?? 'sem nome',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${cat.label} • ${_formatBytes(file.sizeBytes ?? 0)}',
            style: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
          ),
          Text(
            '${_formatDate(file.modifiedAt)} • ${file.sourceKind ?? 'desconhecido'}',
            style: const TextStyle(color: Color(0xFF64748B), fontSize: 11),
          ),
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
  }

  IconData _getIcon(FileCategory cat) {
    switch (cat) {
      case FileCategory.images: return Icons.image;
      case FileCategory.videos: return Icons.videocam;
      case FileCategory.audio: return Icons.audiotrack;
      case FileCategory.documents: return Icons.description;
      case FileCategory.whatsapp: return Icons.chat;
      case FileCategory.duplicates: return Icons.copy;
      case FileCategory.largeFiles: return Icons.compare_arrows;
      case FileCategory.oldFiles: return Icons.access_time;
      case FileCategory.other: return Icons.folder;
    }
  }

  Color _getColor(FileCategory cat) {
    switch (cat) {
      case FileCategory.images: return const Color(0xFF8B5CF6);
      case FileCategory.videos: return const Color(0xFF22C55E);
      case FileCategory.audio: return const Color(0xFF3B82F6);
      case FileCategory.documents: return const Color(0xFFF59E0B);
      case FileCategory.whatsapp: return const Color(0xFF25D366);
      case FileCategory.duplicates: return const Color(0xFFA855F7);
      case FileCategory.largeFiles: return const Color(0xFFEF4444);
      case FileCategory.oldFiles: return const Color(0xFF6B7280);
      case FileCategory.other: return const Color(0xFF94A3B8);
    }
  }

  Widget _buildPreviewDialog(IndexedFile file) {
    return AlertDialog(
      backgroundColor: const Color(0xFF151B2A),
      title: Text(file.displayName ?? 'sem nome',
          style: const TextStyle(color: Colors.white)),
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
          if (file.protected)
            const Text('⚠️ Ficheiro protegido',
                style: TextStyle(color: Color(0xFFF59E0B))),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fechar',
              style: TextStyle(color: Color(0xFF8B5CF6))),
        ),
      ],
    );
  }
}
