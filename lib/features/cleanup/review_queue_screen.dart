import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:livre/features/cleanup/cleanup_report_store.dart';
import 'package:livre/features/scanner/storage_service.dart';

/// Fila de revisão da limpeza.
///
/// Mostra todos os itens selecionados nos ecrãs de seleção (ficheiros grandes,
/// duplicados, etc.) para que o utilizador reveja antes de pedir ao sistema que
/// os mova para o lixo. Uma única confirmação do sistema cobre toda a fila.
///
/// Honestidade de dados:
/// - Só itens com URI do MediaStore são enviados para o lixo neste ecrã.
/// - O MediaStore não devolve bytes libertados; mostramos "selecionados", não "libertados".
/// - A fila é só nesta sessão (perdida ao reiniciar).
class ReviewQueueScreen extends StatefulWidget {
  const ReviewQueueScreen({super.key});

  @override
  State<ReviewQueueScreen> createState() => _ReviewQueueScreenState();
}

class _ReviewQueueScreenState extends State<ReviewQueueScreen> {
  final CleanupReportStore _store = CleanupReportStore.shared;
  final List<PendingCleanupItem> _pending = [];
  bool _trashing = false;
  String? _trashError;
  StreamSubscription<Map<String, dynamic>>? _trashSub;
  StreamSubscription<List<PendingCleanupItem>>? _pendingSub;

  @override
  void initState() {
    super.initState();
    _pending.addAll(_store.pending);
    _pendingSub = _store.pendingStream.listen((items) {
      if (!mounted) return;
      setState(() {
        _pending.clear();
        _pending.addAll(items);
      });
    });
  }

  @override
  void dispose() {
    _pendingSub?.cancel();
    _trashSub?.cancel();
    super.dispose();
  }

  void _toggleItem(PendingCleanupItem item) {
    setState(() {
      if (_store.isPending(item.id)) {
        _store.removePending(item.id);
      } else {
        _store.addPending(item);
      }
    });
  }

  int get _selectedBytes =>
      _pending.fold(0, (sum, item) => sum + (item.sizeBytes ?? 0));

  bool get _allHaveUri => _pending.every((item) => item.contentUri.isNotEmpty);

  Future<void> _confirmTrash() async {
    if (_pending.isEmpty || _trashing) return;

    final uris = _pending
        .where((item) => item.contentUri.isNotEmpty)
        .map((item) => item.contentUri)
        .toList();
    if (uris.isEmpty) {
      setState(() => _trashError = 'Nenhum URI válido para enviar ao lixo.');
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF151B2A),
        title: Text(
          uris.every((uri) => uri.startsWith('file:'))
              ? 'Eliminar ficheiros selecionados?'
              : 'Mover fila para o lixo?',
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          uris.every((uri) => uri.startsWith('file:'))
              ? 'Vão ser eliminados permanentemente ${_pending.length} ficheiro(s) '
                    '(${_formatBytes(_selectedBytes)}). Esta ação não pode ser desfeita.'
              : 'Vai pedir ao sistema para mover ${_pending.length} item(s) '
                    '(${_formatBytes(_selectedBytes)}) para o lixo. '
                    'Nada é eliminado sem a confirmação do sistema.',
          style: const TextStyle(color: Color(0xFF94A3B8), height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => context.pop(false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton.icon(
            onPressed: () => context.pop(true),
            icon: const Icon(Icons.delete_outline),
            label: Text(
              uris.every((uri) => uri.startsWith('file:'))
                  ? 'Eliminar permanentemente'
                  : 'Mover para o lixo',
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _trashing = true;
      _trashError = null;
    });

    try {
      if (uris.every((uri) => uri.startsWith('file:'))) {
        final rawResults = await StorageService.deleteSharedFiles(uris);
        final results = rawResults
            .map((item) => CleanupItemResult.fromMap(item))
            .toList();
        _recordAndFinish(
          success: results.isNotEmpty && results.every((item) => item.success),
          results: results,
          method: 'delete',
        );
        return;
      }
      final result = await StorageService.trashUris(uris);
      final launched = result['launched'] == true;
      if (!mounted) return;

      if (!launched) {
        _recordAndFinish(
          success: false,
          results: _pending
              .map(
                (item) => CleanupItemResult(
                  uri: item.contentUri,
                  success: false,
                  errorCode: 'DIALOG_NOT_LAUNCHED',
                  errorMessage: 'O sistema não abriu o diálogo de lixo.',
                ),
              )
              .toList(),
        );
        return;
      }

      // Aguarda o resultado final do diálogo do sistema (um evento só).
      _trashSub = StorageService.trashResults.listen((event) {
        _trashSub?.cancel();
        _trashSub = null;
        if (!mounted) return;

        final success = event['success'] == true;
        final rawResults = (event['results'] as List?) ?? [];
        final results = rawResults
            .map((e) => CleanupItemResult.fromMap(e as Map<String, dynamic>))
            .toList();

        setState(() => _trashing = false);
        _recordAndFinish(success: success, results: results);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _trashing = false);
      _recordAndFinish(
        success: false,
        results: _pending
            .map(
              (item) => CleanupItemResult(
                uri: item.contentUri,
                success: false,
                errorCode: 'EXCEPTION',
                errorMessage: e.toString(),
              ),
            )
            .toList(),
      );
    }
  }

  void _recordAndFinish({
    required bool success,
    required List<CleanupItemResult> results,
    String method = 'trash',
  }) {
    if (!mounted) return;
    final selectedBytes = _selectedBytes;
    final category = _pending.isNotEmpty ? _pending.first.category : 'review';
    final source = _pending.isNotEmpty
        ? _pending.first.source
        : 'Fila de revisão';

    _store.recordOperation(
      category: category,
      source: source,
      method: method,
      itemCount: _pending.length,
      selectedBytes: selectedBytes,
      success: success,
      results: results,
    );

    _store.clearPending();
    setState(() => _trashing = false);

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          success ? 'Operação concluída. Consulte o relatório.' : 'Operação concluída com falhas ou cancelada. Consulte o relatório.',
        ),
        backgroundColor: success
            ? const Color(0xFF22C55E)
            : const Color(0xFFF59E0B),
      ),
    );

    context.push('/cleanup-report');
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024)
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Fila de revisão'),
        backgroundColor: const Color(0xFF0B0F19),
        actions: [
          IconButton(
            tooltip: 'Limpar fila',
            onPressed: _pending.isEmpty || _trashing
                ? null
                : () {
                    setState(() => _store.clearPending());
                  },
            icon: const Icon(Icons.clear_all),
          ),
        ],
      ),
      body: _pending.isEmpty
          ? _buildEmpty()
          : Column(
              children: [
                _buildHeader(),
                Expanded(
                  child: ListView.builder(
                    itemCount: _pending.length,
                    itemBuilder: (context, index) {
                      final item = _pending[index];
                      return _buildItemTile(item);
                    },
                  ),
                ),
                _buildFooter(),
              ],
            ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.queue, size: 56, color: Color(0xFF64748B)),
          const SizedBox(height: 14),
          const Text(
            'Fila de revisão vazia',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 6),
          const Text(
            'Selecione ficheiros nos ecrãs de ficheiros grandes ou duplicados '
            'para revisá-los aqui antes de enviar para o lixo.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.all(16),
      color: const Color(0xFF151B2A),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF2A1F3D),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.receipt_long,
                  color: Color(0xFFA78BFA),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              const Text(
                'Itens para revisão',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${_pending.length} item(s) • ${_formatBytes(_selectedBytes)} selecionados',
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF1A1110),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFF3E2723)),
            ),
            child: const Text(
              'A Espaceiro pede ao sistema para mover estes itens para o lixo. '
              'Nada é eliminado sem a sua confirmação. A fila é apenas nesta '
              'sessão: ao reiniciar a app, fica vazia.',
              style: TextStyle(
                color: Color(0xFF94A3B8),
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildItemTile(PendingCleanupItem item) {
    final isPending = _store.isPending(item.id);
    return CheckboxListTile(
      title: Text(
        item.displayName,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${item.source} • ${item.category}',
            style: const TextStyle(color: Color(0xFF64748B), fontSize: 11),
          ),
          if (item.sizeBytes != null && item.sizeBytes! > 0)
            Text(
              _formatBytes(item.sizeBytes!),
              style: const TextStyle(color: Color(0xFF64748B), fontSize: 11),
            ),
        ],
      ),
      secondary: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: const Color(0xFF2A1F3D),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Icon(
          Icons.insert_drive_file,
          size: 18,
          color: Color(0xFF94A3B8),
        ),
      ),
      value: isPending,
      activeColor: const Color(0xFF8B5CF6),
      onChanged: _trashing ? null : (_) => _toggleItem(item),
      controlAffinity: ListTileControlAffinity.leading,
    );
  }

  Widget _buildFooter() {
    final canTrash = _pending.isNotEmpty && _allHaveUri && !_trashing;

    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: const BoxDecoration(
          color: Color(0xFF151B2A),
          border: Border(top: BorderSide(color: Color(0xFF1E293B))),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_trashError != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF1A1110),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFF3E2723)),
                ),
                child: Text(
                  _trashError!,
                  style: const TextStyle(
                    color: Color(0xFFF59E0B),
                    fontSize: 11,
                  ),
                ),
              ),
            ],
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${_pending.length} selecionado(s)',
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
                const SizedBox(width: 8),
                if (_trashing)
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  ElevatedButton.icon(
                    onPressed: canTrash ? _confirmTrash : null,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Mover para o lixo'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFEF4444),
                      disabledBackgroundColor: const Color(0xFF1E293B),
                    ),
                  ),
              ],
            ),
            if (!_allHaveUri && _pending.isNotEmpty)
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Itens sem URI não podem ser enviados ao lixo pela Espaceiro.',
                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 10),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
