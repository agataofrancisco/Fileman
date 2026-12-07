import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:livre/features/dashboard/dashboard_service.dart';
import 'package:livre/features/scanner/storage_service.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/storage_usage.dart'
    show FileCategory, StorageUsage, VolumeSummary;

/// Ecrã do Dashboard — panorama fiel do armazenamento acessível.
///
/// Mostra volumes, uso por categoria, cobertura da análise e ações rápidas.
/// Não apresenta «espaço recuperável» como facto, apenas observado.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver {
  final DashboardService _dashboard = DashboardService(
    StorageInventoryRepositoryImpl.shared,
  );

  List<VolumeSummary> _volumes = [];
  List<StorageUsage> _usage = [];
  int _indexedCount = 0;
  bool _loading = true;
  bool _hasMediaAccess = true;
  bool _hasAllFilesAccess = false;
  bool _requestingAccess = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadData();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadData();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _loadData() async {
    try {
      final futures = await Future.wait([
        _dashboard.getVolumeSummaries(),
        _dashboard.getUsageByCategory(),
        _dashboard.getIndexedCount(),
        StorageService.getVolumes(),
        StorageService.checkMediaPermissions(),
        StorageService.isManageExternalStorageGranted(),
      ]);
      final rawVolumes = futures[3] as List<Map<String, dynamic>>;
      final permissionState = futures[4] as Map<String, dynamic>;
      final volumes = rawVolumes
          .map(
            (volume) => VolumeSummary(
              volumeId: volume['id'] as String? ?? 'primary',
              displayName: volume['displayName'] as String? ?? 'Armazenamento',
              totalBytes: (volume['totalBytes'] as num?)?.toInt() ?? 0,
              freeBytes: (volume['freeBytes'] as num?)?.toInt() ?? 0,
              usedBytes:
                  ((volume['totalBytes'] as num?)?.toInt() ?? 0) -
                  ((volume['freeBytes'] as num?)?.toInt() ?? 0),
              percentUsed: ((volume['totalBytes'] as num?)?.toInt() ?? 0) == 0
                  ? 0
                  : 1 -
                        (((volume['freeBytes'] as num?)?.toInt() ?? 0) /
                            ((volume['totalBytes'] as num?)?.toInt() ?? 1)),
            ),
          )
          .toList();
      setState(() {
        _volumes = volumes.isNotEmpty
            ? volumes
            : futures[0] as List<VolumeSummary>;
        _usage = futures[1] as List<StorageUsage>;
        _indexedCount = futures[2] as int;
        _hasAllFilesAccess = futures[5] as bool;
        _hasMediaAccess =
            permissionState['granted'] == true ||
            permissionState['limited'] == true ||
            _hasAllFilesAccess;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _requestMediaAccess() async {
    setState(() => _requestingAccess = true);
    try {
      await StorageService.requestMediaPermissionsAndWait();
      await _loadData();
    } finally {
      if (mounted) setState(() => _requestingAccess = false);
    }
  }

  Future<void> _requestAllFilesAccess() async {
    await StorageService.openAllFilesAccessSettings();
  }

  int get _totalBytes => _usage.fold<int>(0, (sum, u) => sum + u.totalBytes);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Espaceiro'),
        backgroundColor: const Color(0xFF0B0F19),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _loadData),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _buildError()
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!_hasMediaAccess || !_hasAllFilesAccess)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              !_hasMediaAccess
                                  ? 'Ativa o acesso para analisar os teus ficheiros.'
                                  : 'A leitura atual só vê média indexada pelo Android.',
                            ),
                            const SizedBox(height: 10),
                            if (!_hasMediaAccess)
                              FilledButton(
                                onPressed: _requestingAccess
                                    ? null
                                    : _requestMediaAccess,
                                child: Text(
                                  _requestingAccess
                                      ? 'A solicitar…'
                                      : 'Permitir acesso',
                                ),
                              )
                            else if (!_hasAllFilesAccess)
                              OutlinedButton(
                                onPressed: _requestAllFilesAccess,
                                child: const Text('Ativar análise completa'),
                              ),
                          ],
                        ),
                      ),
                    ),

                  // Volumes
                  if (_volumes.isNotEmpty) ...[
                    _buildVolumesSection(),
                    const SizedBox(height: 20),
                  ],

                  _buildQuickActions(),
                  const SizedBox(height: 20),

                  if (_indexedCount == 0) ...[
                    _buildEmptyAnalysisCard(),
                    const SizedBox(height: 20),
                  ],

                  // Resumo
                  _buildSummaryCard(),
                  const SizedBox(height: 20),

                  // Uso por categoria
                  _buildUsageSection(),
                  const SizedBox(height: 20),
                ],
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
          Text(
            'Erro ao carregar dashboard: $_error',
            style: const TextStyle(color: Color(0xFFEF4444)),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _loadData,
            icon: const Icon(Icons.refresh),
            label: const Text('Tentar novamente'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyAnalysisCard() {
    return Card(
      color: const Color(0xFF1E1B2E),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.play_circle_outline, color: Color(0xFF8B5CF6)),
                SizedBox(width: 10),
                Text(
                  'Ainda não há análise',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Execute a análise para ver os ficheiros a que a Espaceiro tem acesso. '
              'Os resultados são parciais e refletem apenas as permissões concedidas.',
              style: TextStyle(
                color: Color(0xFF94A3B8),
                fontSize: 12,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => context.push('/scan'),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Analisar agora'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVolumesSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Volumes de armazenamento',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 8),
        ..._volumes.map((v) => _buildVolumeCard(v)),
      ],
    );
  }

  Widget _buildVolumeCard(VolumeSummary v) {
    final used = v.usedBytes;
    final total = v.totalBytes;
    final pct = total > 0 ? used / total : 0.0;
    return Card(
      color: const Color(0xFF151B2A),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    v.displayName,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Text(
                  '${(pct * 100).toStringAsFixed(0)}% usado',
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: pct.clamp(0.0, 1.0),
                backgroundColor: const Color(0xFF1E293B),
                valueColor: AlwaysStoppedAnimation(
                  pct > 0.9 ? const Color(0xFFEF4444) : const Color(0xFF8B5CF6),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _formatBytes(v.freeBytes),
                  style: const TextStyle(
                    color: Color(0xFF22C55E),
                    fontSize: 12,
                  ),
                ),
                Text(
                  _formatBytes(v.totalBytes),
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCard() {
    return Card(
      color: const Color(0xFF151B2A),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Resumo da análise',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _buildSummaryItem(
                  'Ficheiros indexados',
                  '$_indexedCount',
                  Icons.insert_drive_file,
                ),
                _buildSummaryItem(
                  'Total de bytes',
                  _formatBytes(_totalBytes),
                  Icons.storage,
                ),
                _buildSummaryItem(
                  'Categorias',
                  '${_usage.where((u) => u.fileCount > 0).length}',
                  Icons.category,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryItem(String label, String value, IconData icon) {
    return Expanded(
      child: Column(
        children: [
          Icon(icon, color: const Color(0xFF8B5CF6), size: 24),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _buildUsageSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Uso por categoria',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 12),
        ..._usage
            .where((u) => u.fileCount > 0)
            .map((u) => _buildCategoryRow(u)),
      ],
    );
  }

  Widget _buildCategoryRow(StorageUsage u) {
    final cat = FileCategory.values.firstWhere(
      (c) => c.name == u.category,
      orElse: () => FileCategory.other,
    );
    return ListTile(
      leading: Icon(cat.icon, color: cat.color, size: 24),
      title: Text(u.label, style: const TextStyle(fontWeight: FontWeight.bold)),
      subtitle: Text(
        '${u.fileCount} ficheiros • ${_formatBytes(u.totalBytes)}',
        style: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
      ),
      trailing: Text(
        '${(u.percentOfTotal * 100).toStringAsFixed(1)}%',
        style: const TextStyle(
          fontWeight: FontWeight.bold,
          color: Color(0xFF8B5CF6),
        ),
      ),
      onTap: () {
        context.push('/results/${u.category}');
      },
    );
  }

  Widget _buildQuickActions() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Ações rápidas',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 2,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            _buildActionCard('Analisar agora', Icons.play_arrow, () {
              context.push('/scan');
            }),
            _buildActionCard('WhatsApp', Icons.chat, () {
              context.push('/whatsapp');
            }),
            _buildActionCard('Duplicados', Icons.copy, () {
              context.push('/duplicates');
            }),
            _buildActionCard('Ficheiros grandes', Icons.compare_arrows, () {
              context.push('/large-files');
            }),
            _buildActionCard('Aplicações e cache', Icons.apps, () {
              context.push('/apps');
            }),
            _buildActionCard('Classificação', Icons.smart_toy, () {
              context.push('/classification');
            }),
          ],
        ),
      ],
    );
  }

  Widget _buildActionCard(String label, IconData icon, VoidCallback onTap) {
    return Card(
      color: const Color(0xFF151B2A),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: const Color(0xFF8B5CF6), size: 32),
              const SizedBox(height: 12),
              Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024)
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}
