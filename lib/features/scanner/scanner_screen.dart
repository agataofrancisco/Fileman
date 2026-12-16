import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/features/scanner/scanner_service.dart';

/// Ecrã de análise com progresso real por fase.
///
/// A análise escreve numa área de preparação. Cancelar ou falhar conserva a
/// última versão publicada; só uma análise concluída substitui o inventário.
class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key});

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  final ScannerService _scanner = ScannerService.shared;
  final StorageInventoryRepositoryImpl _repository =
      StorageInventoryRepositoryImpl.shared;

  StreamSubscription<ScannerPhaseResult>? _phaseSub;
  StreamSubscription<ScannerStatus>? _statusSub;

  ScannerPhaseResult? _lastPhase;
  ScannerStatus _status = ScannerStatus.idle;

  @override
  void initState() {
    super.initState();
    _status = _scanner.status;
    _statusSub = _scanner.statusStream.listen((status) {
      if (mounted) setState(() => _status = status);
    });
    _phaseSub = _scanner.phaseStream.listen((phase) {
      if (mounted) setState(() => _lastPhase = phase);
    });
  }

  @override
  void dispose() {
    _phaseSub?.cancel();
    _statusSub?.cancel();
    super.dispose();
  }

  bool get _running =>
      _status == ScannerStatus.scanning || _status == ScannerStatus.paused;

  String _phaseLabel() {
    final phase = _lastPhase?.phase;
    if (phase == null) return _statusLabel();
    if (phase == 'descoberta') return 'A descobrir fontes';
    if (phase.startsWith('metadados_')) return 'A ler metadados';
    if (phase.startsWith('indexado_')) return 'A indexar ficheiros';
    if (phase.startsWith('sem_pasta_')) return 'Pasta não selecionada';
    if (phase == 'concluido') return 'Concluído';
    if (phase == 'cancelado') return 'Cancelado';
    return phase;
  }

  String _statusLabel() {
    switch (_status) {
      case ScannerStatus.idle:
        return 'Pronto para analisar';
      case ScannerStatus.scanning:
        return 'A analisar';
      case ScannerStatus.paused:
        return 'Em pausa';
      case ScannerStatus.completed:
        return 'Concluído';
      case ScannerStatus.cancelled:
        return 'Cancelado';
      case ScannerStatus.error:
        return 'Interrompido';
    }
  }

  Future<void> _startScan() async {
    await _scanner.scan();
  }

  Future<void> _togglePauseResume() async {
    if (_status == ScannerStatus.scanning) {
      await _scanner.pause();
    } else if (_status == ScannerStatus.paused) {
      await _scanner.resume();
    }
  }

  Future<void> _cancel() async {
    await _scanner.cancel(reason: 'cancelado pelo utilizador');
  }

  Future<void> _restart() async {
    await _scanner.restart();
    await _startScan();
  }

  @override
  Widget build(BuildContext context) {
    final seen = _lastPhase?.itemsSeen ?? _scanner.seenCount;
    final indexed = _lastPhase?.itemsIndexed ?? _scanner.indexedCount;
    return Scaffold(
      appBar: AppBar(title: const Text('Análise de armazenamento')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          Text('A analisar ficheiros', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 6),
          Text(
            'Progresso real por fase, sem fingir precisão global. Podes continuar a navegar durante a análise.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 20),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildRow('Estado', _phaseLabel()),
                const SizedBox(height: 10),
                _buildRow('Itens vistos', '$seen'),
                const SizedBox(height: 10),
                _buildRow('Itens indexados', '$indexed'),
              ],
            ),
          ),
          if (seen > 0) ...[
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                minHeight: 6,
                value: indexed / seen,
                backgroundColor: AppColors.surfaceMuted,
              ),
            ),
          ],
          const SizedBox(height: 24),
          Row(
            children: [
              if (_status == ScannerStatus.idle)
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _startScan,
                    icon: const Icon(Icons.play_arrow, size: 20),
                    label: const Text('Iniciar análise'),
                  ),
                )
              else if (_running) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _togglePauseResume,
                    icon: Icon(
                      _status == ScannerStatus.scanning
                          ? Icons.pause
                          : Icons.play_arrow,
                      size: 20,
                    ),
                    label: Text(
                      _status == ScannerStatus.scanning ? 'Pausar' : 'Retomar',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _cancel,
                    icon: const Icon(Icons.close, size: 20),
                    label: const Text('Cancelar'),
                  ),
                ),
              ] else
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _restart,
                    icon: const Icon(Icons.refresh, size: 20),
                    label: const Text('Analisar de novo'),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => context.go('/'),
              icon: const Icon(Icons.home_outlined, size: 20),
              label: const Text('Voltar ao Início'),
            ),
          ),
          const SizedBox(height: 24),
          if (_status == ScannerStatus.completed)
            _buildOutcome(
              title: 'Nova análise publicada',
              body:
                  'O inventário guardado foi atualizado com $indexed itens. Abre a biblioteca para explorar.',
              tone: AppColors.success,
            ),
          if (_status == ScannerStatus.cancelled)
            _buildOutcome(
              title: 'Análise cancelada',
              body:
                  'A última análise concluída continua disponível. Nada foi substituído.',
              tone: AppColors.orange,
            ),
          if (_status == ScannerStatus.error)
            _buildOutcome(
              title: 'Análise interrompida',
              body: _scanner.cancellationReason ??
                  'Não foi possível concluir a leitura. A análise anterior foi conservada.',
              tone: AppColors.error,
            ),
          if (!_repository.hasPublishedSnapshot && !_running) ...[
            const SizedBox(height: 12),
            Text(
              'Ainda não existe uma análise concluída guardada.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRow(String label, String value) {
    return Row(
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        Text(
          value,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  Widget _buildOutcome({
    required String title,
    required String body,
    required Color tone,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, color: tone, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(body, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
