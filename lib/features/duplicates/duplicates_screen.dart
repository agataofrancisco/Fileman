import 'package:flutter/material.dart';
import 'dart:async';
import 'package:livre/features/duplicates/duplicate_detector_service.dart';
import 'package:livre/features/scanner/storage_service.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/duplicate_group.dart';
import 'package:livre/widgets/media_thumbnail.dart';

/// Ecrã de duplicados — grupos visuais de ficheiros idênticos.
///
/// Permite selecionar cópias para eliminar, mantendo pelo menos um exemplar.
/// Não inclui itens em outras operações sem validação.
class DuplicatesScreen extends StatefulWidget {
  const DuplicatesScreen({super.key});

  @override
  State<DuplicatesScreen> createState() => _DuplicatesScreenState();
}

class _DuplicatesScreenState extends State<DuplicatesScreen> {
  final DuplicateDetectorService _detector = DuplicateDetectorService(
    StorageInventoryRepositoryImpl.shared,
  );

  bool _loading = true;
  bool _detecting = false;
  DuplicateDetectionResult? _result;
  String? _error;
  final Set<String> _selectedForDeletion = {}; // IDs selecionados para eliminar
  final Map<String, IndexedFile> _fileCache = {};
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
        setState(_selectedForDeletion.clear);
        _redetect();
      }
    });
    _loadDuplicates();
  }

  @override
  void dispose() {
    _trashSub?.cancel();
    super.dispose();
  }

  Future<void> _loadDuplicates() async {
    setState(() => _loading = true);
    try {
      final result = await _detector.detectExactDuplicates();
      // Carregar detalhes dos ficheiros de cada grupo
      for (final group in result.exactGroups) {
        final files = await _detector.getFilesForGroup(group);
        for (final f in files) {
          _fileCache[f.id] = f;
        }
      }
      setState(() {
        _result = result;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _redetect() async {
    setState(() => _detecting = true);
    try {
      final result = await _detector.detectExactDuplicates();
      _fileCache.clear();
      for (final group in result.exactGroups) {
        final files = await _detector.getFilesForGroup(group);
        for (final f in files) {
          _fileCache[f.id] = f;
        }
      }
      setState(() {
        _result = result;
        _selectedForDeletion.clear();
        _detecting = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _detecting = false;
      });
    }
  }

  void _toggleFile(String fileId) {
    setState(() {
      if (_selectedForDeletion.contains(fileId)) {
        _selectedForDeletion.remove(fileId);
      } else {
        _selectedForDeletion.add(fileId);
      }
    });
  }

  void _toggleAllInGroup(DuplicateGroup group, IndexedFile keepFile, bool select) {
    final targets = group.fileIds.where((id) => id != keepFile.id);
    setState(() {
      if (select) {
        _selectedForDeletion.addAll(targets);
      } else {
        _selectedForDeletion.removeAll(targets);
      }
    });
  }

  /// Verifica se todos os ficheiros do grupo estão selecionados (exceto o que será mantido).
  bool _areAllGroupFilesSelected(DuplicateGroup group, IndexedFile keepFile) {
    return group.fileIds.where((id) => id != keepFile.id).every(
      (id) => _selectedForDeletion.contains(id),
    );
  }

  int get _selectedCount => _selectedForDeletion.length;
  int get _selectedBytes {
    int total = 0;
    for (final id in _selectedForDeletion) {
      final f = _fileCache[id];
      if (f != null) total += (f.sizeBytes ?? 0);
    }
    return total;
  }

  /// Verifica se a seleção deixa pelo menos um exemplar por grupo.
  bool _isSelectionValid(List<DuplicateGroup> groups) {
    for (final group in groups) {
      final remaining =
          group.fileIds.where((id) => !_selectedForDeletion.contains(id));
      if (remaining.isEmpty) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Duplicados'),
        backgroundColor: const Color(0xFF0B0F19),
        actions: [
          if (_detecting)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _redetect,
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _buildError()
              : _buildBody(),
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
            onPressed: _loadDuplicates,
            icon: const Icon(Icons.refresh),
            label: const Text('Tentar novamente'),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    final groups = _result?.exactGroups ?? [];
    final totalSavings = _result?.potentialSavingsBytes ?? 0;

    if (groups.isEmpty) {
      return _buildEmpty();
    }

    return Column(
      children: [
        // Resumo
        Card(
          color: const Color(0xFF151B2A),
          margin: const EdgeInsets.all(16),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Grupos de duplicados exatos',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    Text('${groups.length} grupos',
                        style: const TextStyle(color: Color(0xFF8B5CF6), fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Espaço potencialmente poupável: ${_formatBytes(totalSavings)}',
                  style: const TextStyle(color: Color(0xFF94A3B8)),
                ),
                const SizedBox(height: 8),
                const Text(
                  'São mantidos os ficheiros com maior resolução/data mais recente. '
                  'Selecionar cópias para eliminar. Pelo menos um exemplar por grupo será preservado.',
                  style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
                ),
              ],
            ),
          ),
        ),

        // Seleção em lote
        if (_selectedCount > 0)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text('$_selectedCount ficheiros selecionados',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 12),
                TextButton(
                  onPressed: () => setState(() => _selectedForDeletion.clear()),
                  child: const Text('Limpar seleção'),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  onPressed: _isSelectionValid(groups) ? _confirmDeletion : null,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Eliminar selecionados'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEF4444),
                  ),
                ),
              ],
            ),
          ),

        // Lista de grupos
        Expanded(
          child: ListView.builder(
            itemCount: groups.length,
            itemBuilder: (context, index) {
              final group = groups[index];
              return _buildGroupCard(group);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.copy, size: 64, color: Color(0xFF64748B)),
          const SizedBox(height: 16),
          const Text('Nenhum duplicado exato encontrado',
              style: TextStyle(color: Color(0xFF94A3B8))),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _redetect,
            icon: const Icon(Icons.refresh),
            label: const Text('Executar detecção novamente'),
          ),
        ],
      ),
    );
  }

  Widget _buildGroupCard(DuplicateGroup group) {
    final files = group.fileIds
        .map((id) => _fileCache[id])
        .where((f) => f != null)
        .cast<IndexedFile>()
        .toList();
    if (files.isEmpty) return const SizedBox.shrink();

    final keepFile = _detector.suggestKeep(files);

    return Card(
      color: const Color(0xFF151B2A),
      margin: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Cabeçalho do grupo
          ListTile(
            leading: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: const Color(0xFF1E293B),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.copy, color: Color(0xFFA855F7)),
            ),
            title: Text('Grupo de ${files.length} cópias',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(
              'Tamanho: ${_formatBytes(files.first.sizeBytes ?? 0)} cada • '
              'Poupança: ${_formatBytes(group.candidateSavingsBytes)}',
              style: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
            ),
            trailing: Checkbox(
              value: _areAllGroupFilesSelected(group, keepFile),
              onChanged: (v) => _toggleAllInGroup(group, keepFile, v ?? false),
              activeColor: const Color(0xFF8B5CF6),
            ),
          ),

          // Ficheiros do grupo
          ...files.map((f) {
            final isKeep = f.id == keepFile.id;
            final isSelected = _selectedForDeletion.contains(f.id);
            return _buildFileRow(f, isKeep: isKeep, isSelected: isSelected, group: group);
          }),
        ],
      ),
    );
  }

  Widget _buildFileRow(IndexedFile file, {required bool isKeep, required bool isSelected, required DuplicateGroup group}) {
    return ListTile(
      leading: Stack(
        children: [
          MediaThumbnail(
            uri: file.contentUri,
            size: 40,
            fallbackIcon: Icons.insert_drive_file,
            fallbackColor: Colors.grey,
            borderRadius: 6,
          ),
          if (isKeep)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0xFF22C55E),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text('MANTER', style: TextStyle(fontSize: 8, color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ),
        ],
      ),
      title: Text(file.displayName ?? 'sem nome',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_formatBytes(file.sizeBytes ?? 0)} • ${file.sourceKind ?? 'desconhecido'}',
            style: const TextStyle(color: Color(0xFF64748B), fontSize: 11),
          ),
          if (file.protected)
            const Text('Protegido', style: TextStyle(color: Color(0xFFF59E0B), fontSize: 10)),
        ],
      ),
      trailing: isKeep
          ? const Icon(Icons.check_circle, color: Color(0xFF22C55E))
          : Checkbox(
              value: isSelected,
              onChanged: file.protected
                  ? null
                  : (v) => _toggleFile(file.id),
              activeColor: const Color(0xFF8B5CF6),
            ),
      onTap: file.protected ? null : () => _toggleFile(file.id),
    );
  }

  Future<void> _confirmDeletion() async {
    final valid = _isSelectionValid(_result!.exactGroups);
    if (!valid) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF151B2A),
        title: const Text('Confirmar eliminação',
            style: TextStyle(color: Colors.white)),
        content: Text(
          'Vai pedir ao sistema para mover $_selectedCount ficheiro(s) '
          '(${_formatBytes(_selectedBytes)}) para o lixo. '
          'Pode restaurar no sistema. Pelo menos um exemplar por grupo será mantido.',
          style: const TextStyle(color: Color(0xFF94A3B8)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar', style: TextStyle(color: Color(0xFF8B5CF6))),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Mover para o lixo'),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFEF4444)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final uris = _selectedForDeletion
          .map((id) => _fileCache[id]?.contentUri)
          .whereType<String>()
          .toList();
      if (uris.isEmpty) return;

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
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}
