import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:livre/features/scanner/scanner_service.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';

/// Ecrã de análise com progresso real por fase.
/// Permite pausar, cancelar e preservar resultados parciais.
class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key});

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  final ScannerService _scanner = ScannerService(
    StorageInventoryRepositoryImpl.shared,
  );

  StreamSubscription<ScannerPhaseResult>? _phaseSub;
  StreamSubscription<ScannerStatus>? _statusSub;

  Map<String, dynamic>? _lastPhase;
  ScannerStatus _status = ScannerStatus.idle;

  @override
  void initState() {
    super.initState();
    _statusSub = _scanner.statusStream.listen((s) => setState(() => _status = s));
    _phaseSub = _scanner.phaseStream.listen((p) => setState(() => _lastPhase = _toMap(p)));
  }

  Map<String, dynamic> _toMap(ScannerPhaseResult p) => {
        'phase': p.phase,
        'itemsSeen': p.itemsSeen,
        'itemsIndexed': p.itemsIndexed,
        'completed': p.completed,
      };

  String _phaseLabel() {
    final phase = _lastPhase?['phase'] as String?;
    if (phase == null) return _getStatusText();
    if (phase == 'descoberta') return 'A descobrir fontes';
    if (phase.startsWith('metadados_')) return 'A ler metadados';
    if (phase.startsWith('indexado_')) return 'A indexar ficheiros';
    if (phase.startsWith('sem_pasta_')) return 'Pasta não selecionada';
    if (phase == 'concluido') return 'Concluído';
    if (phase == 'cancelado') return 'Cancelado';
    return phase;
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
    setState(() => _lastPhase = null);
  }

  @override
  void dispose() {
    _phaseSub?.cancel();
    _statusSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Análise de armazenamento'),
        backgroundColor: const Color(0xFF0B0F19),
        actions: [
          IconButton(
            tooltip: 'Dashboard',
            icon: const Icon(Icons.dashboard_outlined),
            onPressed: () => context.go('/dashboard'),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'A analisar ficheiros...',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Color(0xFF8B5CF6),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Progresso real por fase. Sem fingir precisão global.',
              style: TextStyle(color: Color(0xFF94A3B8)),
            ),
            const SizedBox(height: 24),

            // Status atual
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              color: const Color(0xFF151B2A),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Fase:', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                      Expanded(
                        child: Text(
                          _phaseLabel(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Itens vistos:', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                      Text('${_lastPhase?['itemsSeen'] ?? 0}',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Itens indexados:', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                      Text('${_lastPhase?['itemsIndexed'] ?? 0}',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Barra de progresso (apenas quando há dados)
            if (_lastPhase != null && _lastPhase!['itemsSeen'] > 0)
              Column(
                children: [
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: _lastPhase!['itemsSeen'] > 0
                        ? ((_lastPhase!['itemsIndexed'] as int) /
                            (_lastPhase!['itemsSeen'] as int)).clamp(0.0, 1.0)
                        : null,
                  ),
                  const SizedBox(height: 8),
                ],
              ),

            // Ações
            const SizedBox(height: 20),
            Row(
              children: [
                if (_status == ScannerStatus.idle)
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _startScan,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Iniciar análise'),
                    ),
                  )
                else ...[
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _togglePauseResume,
                      icon: Icon(_status == ScannerStatus.scanning
                          ? Icons.pause
                          : Icons.play_arrow),
                      label: Text(_status == ScannerStatus.scanning ? 'Pausar' : 'Retomar'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _cancel,
                      icon: const Icon(Icons.cancel),
                      label: const Text('Cancelar'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.amber,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            if (_status == ScannerStatus.cancelled || _status == ScannerStatus.completed)
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _restart,
                  icon: const Icon(Icons.refresh),
                  label: Text(_status == ScannerStatus.cancelled
                      ? 'Reiniciar análise'
                      : 'Nova análise'),
                ),
              ),
            if (_status == ScannerStatus.cancelled || _status == ScannerStatus.completed) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => context.go('/dashboard'),
                  icon: const Icon(Icons.dashboard_outlined),
                  label: const Text('Ver resultados no dashboard'),
                ),
              ),
            ],
            const SizedBox(height: 24),

            // Resultados parciais
            if (_status == ScannerStatus.completed || _status == ScannerStatus.cancelled)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Resultados parciais preservados:',
                    style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF8B5CF6)),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    color: const Color(0xFF151B2A),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Total visto: ${_lastPhase?['itemsSeen'] ?? 0}',
                            style: const TextStyle(fontSize: 14),
                          ),
                          Text(
                            'Total indexado: ${_lastPhase?['itemsIndexed'] ?? 0}',
                            style: const TextStyle(fontSize: 14),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Pode continuar para Resultados sem esperar a indexação completa.',
                            style: TextStyle(
                              color: Color(0xFF94A3B8),
                              fontSize: 12,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  String _getStatusText() {
    switch (_status) {
      case ScannerStatus.idle:
        return 'Aguardando início';
      case ScannerStatus.scanning:
        return 'A analisar';
      case ScannerStatus.paused:
        return 'Pausado';
      case ScannerStatus.completed:
        return 'Concluído';
      case ScannerStatus.cancelled:
        return 'Cancelado';
      case ScannerStatus.error:
        return 'Erro';
    }
  }
}
