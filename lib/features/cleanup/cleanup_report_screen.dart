import 'dart:async';
import 'package:flutter/material.dart';

import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/features/cleanup/cleanup_report_store.dart';

/// Relatório de operações de limpeza da sessão atual.
///
/// Mostra o histórico de operações (ficheiros grandes, duplicados, WhatsApp,
/// limpeza de cache da Espaceiro) registadas durante esta sessão.
///
/// Honestidade de dados:
/// - Só esta sessão: ao reiniciar a app, o histórico é perdido (sem persistência ainda).
/// - `selectedBytes` são os bytes selecionados pelo utilizador, não bytes
///   efetivamente libertados (o MediaStore não devolve essa informação).
class CleanupReportScreen extends StatefulWidget {
  const CleanupReportScreen({super.key});

  @override
  State<CleanupReportScreen> createState() => _CleanupReportScreenState();
}

class _CleanupReportScreenState extends State<CleanupReportScreen> {
  final CleanupReportStore _store = CleanupReportStore.shared;
  final List<CleanupOperation> _history = [];
  StreamSubscription<List<CleanupOperation>>? _sub;

  @override
  void initState() {
    super.initState();
    _history.addAll(_store.history);
    _sub = _store.historyStream.listen((items) {
      if (!mounted) return;
      setState(() {
        _history.clear();
        _history.addAll(items);
      });
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  int get _totalOperations => _history.length;
  int get _totalItems => _history.fold(0, (sum, op) => sum + op.itemCount);
  int get _totalSelectedBytes =>
      _history.fold(0, (sum, op) => sum + op.selectedBytes);
  int get _successCount => _history.where((op) => op.success).length;
  int get _failureCount => _history.where((op) => !op.success).length;

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year} '
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}:${date.second.toString().padLeft(2, '0')}';
  }

  String _categoryLabel(String category) {
    switch (category) {
      case 'large_files':
        return 'Ficheiros grandes';
      case 'duplicates':
        return 'Duplicados';
      case 'whatsapp':
        return 'WhatsApp';
      case 'own-cache':
        return 'Cache da Espaceiro';
      case 'review':
        return 'Revisão';
      case 'mixed':
        return 'Revisão (misto)';
      default:
        return category;
    }
  }

  String _methodLabel(String method) {
    switch (method) {
      case 'trash':
        return 'Lixo (MediaStore)';
      case 'delete':
        return 'Eliminação permanente';
      case 'clearCache':
        return 'Limpeza de cache';
      default:
        return method;
    }
  }

  Color _successColor(bool success) =>
      success ? AppColors.success : AppColors.error;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Relatório de limpeza'),
        actions: [
          if (_history.isNotEmpty)
            IconButton(
              tooltip: 'Limpar histórico',
              onPressed: () => setState(() => _store.clearHistory()),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: _history.isEmpty ? _buildEmpty() : _buildList(),
    );
  }

  Widget _buildEmpty() {
    return const Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.article_outlined, size: 56, color: AppColors.textMuted),
          SizedBox(height: 14),
          Text(
            'Sem operações nesta sessão',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          SizedBox(height: 6),
          Text(
            'As operações de limpeza (lixo, eliminação permanente, cache da '
            'Espaceiro) aparecem aqui após serem executadas.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildList() {
    return Column(
      children: [
        _buildSummaryCard(),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: _history.length,
            itemBuilder: (context, index) {
              final op = _history[index];
              return _buildOperationCard(op);
            },
          ),
        ),
        _buildFooterNote(),
      ],
    );
  }

  Widget _buildSummaryCard() {
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Resumo da sessão',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _buildSummaryItem('Operações', '$_totalOperations', Icons.history),
              const SizedBox(width: 12),
              _buildSummaryItem('Itens', '$_totalItems', Icons.insert_drive_file),
              const SizedBox(width: 12),
              _buildSummaryItem('Selecionados', _formatBytes(_totalSelectedBytes), Icons.storage),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _buildSummaryItem('Com sucesso', '$_successCount', Icons.check_circle, AppColors.success),
              const SizedBox(width: 12),
              _buildSummaryItem('Falhas/cancelados', '$_failureCount', Icons.error_outline, AppColors.error),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryItem(String label, String value, IconData icon, [Color? color]) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: color ?? AppColors.orange),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
              color: color ?? AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOperationCard(CleanupOperation op) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            _categoryLabel(op.category),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: _successColor(op.success).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              op.success ? 'Concluído' : 'Falhou / cancelado',
                              style: TextStyle(
                                color: _successColor(op.success),
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_methodLabel(op.method)} • ${op.source}',
                        style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
                      ),
                      Text(
                        _formatDate(op.timestamp),
                        style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${op.itemCount} item(s)',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      _formatBytes(op.selectedBytes),
                      style: const TextStyle(color: AppColors.textSecondary, fontSize: 11),
                    ),
                  ],
                ),
              ],
            ),
            if (op.results.isNotEmpty) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 24,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: op.results.length.clamp(0, 6),
                  itemBuilder: (context, i) {
                    final r = op.results[i];
                    return Container(
                      margin: const EdgeInsets.only(right: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            r.success ? Icons.check : Icons.close,
                            size: 10,
                            color: _successColor(r.success),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            r.uri.split('/').last,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 9,
                            ),
                          ),
                          if (r.errorCode != null) ...[
                            const SizedBox(width: 4),
                            Text(
                              '(${r.errorCode})',
                              style: const TextStyle(
                                color: Color(0xFFF59E0B),
                                fontSize: 8,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFooterNote() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      color: AppColors.surface,
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Notas',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          ),
          SizedBox(height: 6),
          Text(
            '• Este histórico é apenas da sessão atual. Ao reiniciar a app, '
            'é perdido (a Espaceiro ainda não guarda persistência).',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 11, height: 1.4),
          ),
          Text(
            '• "Selecionados" são os bytes que o utilizador escolheu, não os '
            'bytes efetivamente libertados pelo sistema.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 11, height: 1.4),
          ),
          Text(
            '• A Espaceiro não elimina ficheiros pessoais sem confirmação do '
            'utilizador e do sistema.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 11, height: 1.4),
          ),
        ],
      ),
    );
  }
}
