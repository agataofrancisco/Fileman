import 'dart:async';
import 'package:flutter/material.dart';
import 'package:livre/features/scanner/storage_service.dart';
import 'package:livre/features/cleanup/cleanup_report_store.dart';
import 'package:livre/features/whatsapp/whatsapp_media_service.dart';
import 'package:livre/widgets/media_thumbnail.dart';

/// Ecrã do gestor de média do WhatsApp.
///
/// - Lista pastas reais por tamanho (maior primeiro) e permite entrar nelas.
/// - Filtra por tipo, tamanho mínimo e data.
/// - Multi-seleção com revisão obrigatória antes de pedir ao sistema.
/// - Nunca elimina sem confirmação do utilizador e do sistema.
class WhatsappScreen extends StatefulWidget {
  const WhatsappScreen({super.key});

  @override
  State<WhatsappScreen> createState() => _WhatsappScreenState();
}

enum _SourceMode { mediaStore, saf }

class _WhatsappScreenState extends State<WhatsappScreen> {
  static const String _whatsappMediaInitialUri =
      'content://com.android.externalstorage.documents/document/'
      'primary%3AAndroid%2Fmedia%2Fcom.whatsapp%2FWhatsApp%2FMedia';

  final WhatsappMediaService _service = WhatsappMediaService();

  _SourceMode _mode = _SourceMode.mediaStore;
  String? _safTreeUri;

  WhatsappMediaSnapshot? _snapshot;
  bool _loading = true;
  String _loadingMessage = 'A ler a média do WhatsApp...';
  String? _error;

  bool? _permissionGranted;
  bool _permissionLimited = false;
  bool _requestingPermission = false;
  bool _trashInFlight = false;

  WhatsappMediaFilter _filter = WhatsappMediaFilter.all;
  int _minSizeMB = 0;
  int _dateFilterDays = 0;
  WhatsappSort _sort = WhatsappSort.sizeDesc;

  String _currentPath = '';
  final Map<String, WhatsappMediaItem> _selected = {};
  int _loadGeneration = 0;

  StreamSubscription<Map<String, dynamic>>? _trashSub;
  StreamSubscription<Map<String, dynamic>>? _safTreeSub;

  @override
  void initState() {
    super.initState();
    _trashSub = StorageService.trashResults.listen(_onTrashResult);
    _safTreeSub = StorageService.safTreeSelections.listen(_onSafTreeSelected);
    _initialLoad();
  }

  @override
  void dispose() {
    _trashSub?.cancel();
    _safTreeSub?.cancel();
    super.dispose();
  }

  Future<void> _initialLoad() async {
    final permissions = await StorageService.checkMediaPermissions();
    final granted = permissions['granted'] == true;
    final limited = permissions['limited'] == true;
    if (!mounted) return;
    setState(() {
      _permissionGranted = granted || limited;
      _permissionLimited = limited;
    });
    if (granted || limited) {
      await _reload();
    } else {
      setState(() => _loading = false);
    }
  }

  Future<void> _reload() async {
    if (!mounted) return;
    final generation = ++_loadGeneration;
    setState(() {
      _loading = true;
      _error = null;
      _loadingMessage = 'A ler a média do WhatsApp...';
      _selected.clear();
    });

    try {
      final after = _dateFilterDays > 0
          ? DateTime.now().subtract(Duration(days: _dateFilterDays))
          : null;

      WhatsappMediaSnapshot snapshot;
      if (_mode == _SourceMode.saf && _safTreeUri != null) {
        snapshot = await _service.loadFromSaf(
          treeUri: _safTreeUri!,
          filter: _filter,
          minSizeBytes: _minSizeMB * 1024 * 1024,
          modifiedAfter: after,
          sort: _sort,
          onProgress: (listed) {
            if (!mounted) return;
            setState(() {
              _loadingMessage = 'A listar pasta escolhida... $listed ficheiro(s)';
            });
          },
        );
      } else {
        snapshot = await _service.loadFromMediaStore(
          filter: _filter,
          minSizeBytes: _minSizeMB * 1024 * 1024,
          modifiedAfter: after,
          sort: _sort,
        );
      }

      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _snapshot = snapshot;
        _loading = false;
        if (_currentPath.isNotEmpty &&
            snapshot.findFolder(_currentPath) == null) {
          _currentPath = '';
        }
      });
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _requestPermissions() async {
    setState(() => _requestingPermission = true);
    try {
      final result = await StorageService.requestMediaPermissionsAndWait();
      final state = result['state'];
      final granted = (state is Map && state['granted'] == true) ||
          result['granted'] == true;
      final limited = (state is Map && state['limited'] == true) ||
          result['limited'] == true;
      if (!mounted) return;
      setState(() {
        _permissionGranted = granted || limited;
        _permissionLimited = limited;
      });
      if (granted || limited) {
        await _reload();
      } else {
        _showSnack(
          'Permissão não concedida. Pode usar o seletor de pasta (SAF).',
          const Color(0xFFF59E0B),
        );
      }
    } catch (e) {
      if (!mounted) return;
      _showSnack('Falha ao pedir permissão: $e', const Color(0xFFEF4444));
    } finally {
      if (mounted) setState(() => _requestingPermission = false);
    }
  }

  Future<void> _openSafPicker() async {
    try {
      await StorageService.safOpenTreePicker(
        initialUri: _whatsappMediaInitialUri,
      );
    } catch (e) {
      if (!mounted) return;
      _showSnack('Falha ao abrir o seletor: $e', const Color(0xFFEF4444));
    }
  }

  void _onSafTreeSelected(Map<String, dynamic> event) {
    final uri = event['treeUri'] as String?;
    if (uri == null || uri.isEmpty) return;
    setState(() {
      _safTreeUri = uri;
      _mode = _SourceMode.saf;
      _currentPath = '';
    });
    _reload();
  }

  void _onTrashResult(Map<String, dynamic> event) {
    if (!mounted) return;
    final success = event['success'] == true;
    final count = (event['count'] as num?)?.toInt() ?? 0;
    final selectedBytes = _selectedBytes;
    final items = _selected.values.toList();
    final rawResults = (event['results'] as List?) ?? [];
    final results = rawResults
        .map((e) => CleanupItemResult.fromMap(e as Map<String, dynamic>))
        .toList();
    setState(() => _trashInFlight = false);
    _showSnack(
      success
          ? 'Pedido concluído para $count item(ns). A lista foi atualizada.'
          : 'Operação cancelada. Nada foi eliminado.',
      success ? const Color(0xFF22C55E) : const Color(0xFFF59E0B),
    );
    if (success) {
      setState(() => _selected.clear());
      _reload();
    }
    // Registar operação no histórico (sessão apenas).
    CleanupReportStore.shared.recordOperation(
      category: 'whatsapp',
      source: 'WhatsApp',
      method: 'trash',
      itemCount: items.length,
      selectedBytes: selectedBytes,
      success: success,
      results: results,
    );
  }

  void _showSnack(String message, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  // ---------- Seleção ----------

  void _toggle(WhatsappMediaItem item) {
    setState(() {
      if (_selected.containsKey(item.uri)) {
        _selected.remove(item.uri);
      } else {
        _selected[item.uri] = item;
      }
    });
  }

  void _selectFolder(WhatsappFolder folder) {
    final files = folder.allFiles;
    setState(() {
      for (final file in files) {
        _selected[file.uri] = file;
      }
    });
    _showSnack(
      '${files.length} ficheiro(s) selecionados em "${folder.name}". '
      'Reveja antes de continuar.',
      const Color(0xFF8B5CF6),
    );
  }

  void _clearSelection() => setState(_selected.clear);

  int get _selectedBytes =>
      _selected.values.fold<int>(0, (sum, file) => sum + file.sizeBytes);

  // ---------- Ações de limpeza ----------

  Future<void> _openReview() async {
    if (_selected.isEmpty) return;
    final items = _selected.values.toList()
      ..sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F1524),
      builder: (sheetContext) {
        return SizedBox(
          height: MediaQuery.of(sheetContext).size.height * 0.88,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Row(
                  children: [
                    const Icon(Icons.fact_check_outlined,
                        color: Color(0xFF8B5CF6)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Revisão — ${items.length} item(ns)',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(sheetContext).pop(),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Card(
                  color: const Color(0xFF2A1F12),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.warning_amber_rounded,
                            color: Color(0xFFF59E0B)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _mode == _SourceMode.saf
                                ? 'A eliminação via SAF é permanente. '
                                    'Confirme apenas o que quer remover.'
                                : 'Mover para o lixo pode fazer com que fotos, '
                                    'vídeos ou áudios deixem de aparecer nas '
                                    'conversas do WhatsApp. A LIVRE não elimina '
                                    'nada sem a confirmação do sistema.',
                            style: const TextStyle(
                              color: Color(0xFFFCD34D),
                              fontSize: 12,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return ListTile(
                      leading: MediaThumbnail(
                        uri: item.uri,
                        size: 40,
                        fallbackIcon: _iconFor(item),
                        fallbackColor: _colorFor(item),
                      ),
                      title: Text(
                        item.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                      subtitle: Text(
                        '${_formatBytes(item.sizeBytes)} • '
                        '${item.folderPath ?? item.relativePath ?? 'WhatsApp'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 11,
                        ),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.remove_circle_outline,
                            color: Color(0xFFEF4444)),
                        onPressed: () {
                          setState(() => _selected.remove(item.uri));
                          Navigator.of(sheetContext).pop();
                          _openReview();
                        },
                      ),
                    );
                  },
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${items.length} item(ns) • '
                          '${_formatBytes(_selectedBytes)}',
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 12,
                          ),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: const Text('Cancelar'),
                      ),
                      const SizedBox(width: 12),
                      ElevatedButton.icon(
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          _requestCleanup();
                        },
                        icon: Icon(
                          _mode == _SourceMode.saf
                              ? Icons.delete_forever
                              : Icons.delete_outline,
                        ),
                        label: Text(
                          _mode == _SourceMode.saf
                              ? 'Eliminar (SAF)'
                              : 'Mover para o lixo',
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFEF4444),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _requestCleanup() async {
    if (_selected.isEmpty || _trashInFlight) return;
    if (_mode == _SourceMode.saf) {
      await _requestSafDelete();
      return;
    }

    setState(() => _trashInFlight = true);
    try {
      final result = await StorageService.trashUris(_selected.keys.toList());
      final launched = result['launched'] == true;
      if (!launched) {
        setState(() => _trashInFlight = false);
        _showSnack(
          'O sistema não abriu o diálogo de lixo. '
          'Android 11+ é necessário para esta operação.',
          const Color(0xFFF59E0B),
        );
        return;
      }
      _showSnack(
        'Confirme no diálogo do sistema. Nada é eliminado sem a sua confirmação.',
        const Color(0xFF8B5CF6),
      );
    } catch (e) {
      setState(() => _trashInFlight = false);
      _showSnack('Falha ao pedir eliminação: $e', const Color(0xFFEF4444));
    }
  }

  Future<void> _requestSafDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        var understood = false;
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF151B2A),
              title: const Text(
                'Eliminação permanente (SAF)',
                style: TextStyle(color: Colors.white),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Vai eliminar ${_selected.length} ficheiro(s) '
                    '(${_formatBytes(_selectedBytes)}). '
                    'O SAF não tem lixo: esta ação é permanente.',
                    style: const TextStyle(color: Color(0xFF94A3B8)),
                  ),
                  const SizedBox(height: 12),
                  CheckboxListTile(
                    value: understood,
                    onChanged: (value) =>
                        setDialogState(() => understood = value ?? false),
                    contentPadding: EdgeInsets.zero,
                    activeColor: const Color(0xFFEF4444),
                    title: const Text(
                      'Compreendo que esta eliminação é permanente.',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('Cancelar'),
                ),
                ElevatedButton.icon(
                  onPressed: understood
                      ? () => Navigator.of(dialogContext).pop(true)
                      : null,
                  icon: const Icon(Icons.delete_forever),
                  label: const Text('Eliminar'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEF4444),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() => _trashInFlight = true);
    _showSnack(
      'A eliminar ${_selected.length} ficheiro(s) via SAF...',
      const Color(0xFF8B5CF6),
    );
    var deleted = 0;
    var failed = 0;
    final items = _selected.values.toList();

    for (final item in items) {
      try {
        final supports = await StorageService.safSupportsDelete(
          documentUri: item.uri,
          treeUri: _safTreeUri,
        );
        if (!supports) {
          failed++;
          continue;
        }
        final ok = await StorageService.safDeleteDocument(item.uri);
        if (ok) {
          deleted++;
        } else {
          failed++;
        }
      } catch (_) {
        failed++;
      }
    }

    if (!mounted) return;
    final safSelectedBytes = _selectedBytes;
    final safItemCount = items.length;
    final safSuccess = failed == 0;
    setState(() {
      _trashInFlight = false;
      _selected.clear();
    });
    _showSnack(
      '$deleted eliminado(s), $failed falha(s).',
      failed > 0 ? const Color(0xFFF59E0B) : const Color(0xFF22C55E),
    );
    // Registar operação no histórico (sessão apenas).
    CleanupReportStore.shared.recordOperation(
      category: 'whatsapp',
      source: 'WhatsApp',
      method: 'delete',
      itemCount: safItemCount,
      selectedBytes: safSelectedBytes,
      success: safSuccess,
      results: const [],
    );
    await _reload();
  }

  // ---------- Construção da UI ----------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Média do WhatsApp'),
        backgroundColor: const Color(0xFF0B0F19),
        actions: [
          IconButton(
            tooltip: 'Atualizar',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _reload,
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            onSelected: (value) {
              if (value == 'saf') {
                _openSafPicker();
              } else if (value == 'mediastore') {
                setState(() {
                  _mode = _SourceMode.mediaStore;
                  _safTreeUri = null;
                  _currentPath = '';
                });
                _reload();
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'saf',
                child: Text('Escolher pasta manualmente (SAF)'),
              ),
              PopupMenuItem(
                value: 'mediastore',
                child: Text('Voltar ao MediaStore'),
              ),
            ],
          ),
        ],
      ),
      body: _buildBody(),
      bottomNavigationBar: _buildSelectionBar(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              _loadingMessage,
              style: const TextStyle(color: Color(0xFF94A3B8)),
            ),
          ],
        ),
      );
    }
    if (_error != null) {
      return _buildError();
    }

    final snapshot = _snapshot;
    if (_permissionGranted != true && _mode == _SourceMode.mediaStore) {
      return _buildPermissionRequired();
    }
    if (snapshot == null || snapshot.isEmpty) {
      return _buildEmpty(snapshot);
    }

    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _buildHeader(snapshot),
          _buildFilters(),
          _buildBreadcrumb(),
          ..._buildCurrentContent(snapshot),
        ],
      ),
    );
  }

  Widget _buildPermissionRequired() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 24),
        const Icon(Icons.lock_outline, size: 64, color: Color(0xFFF59E0B)),
        const SizedBox(height: 16),
        const Text(
          'Permissão de média necessária',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        const Text(
          'Para listar fotos, vídeos e áudios do WhatsApp, a LIVRE precisa da '
          'permissão de média do Android. A LIVRE não acede a conversas nem a '
          'dados privados de outras aplicações.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFF94A3B8), height: 1.5),
        ),
        const SizedBox(height: 24),
        ElevatedButton.icon(
          onPressed: _requestingPermission ? null : _requestPermissions,
          icon: const Icon(Icons.lock_open),
          label: Text(
            _requestingPermission ? 'A solicitar...' : 'Conceder permissão',
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _openSafPicker,
          icon: const Icon(Icons.folder_open),
          label: const Text('Escolher pasta manualmente (SAF)'),
        ),
        const SizedBox(height: 12),
        const Text(
          'No seletor, escolha: Android/media/com.whatsapp/WhatsApp/Media',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFF64748B), fontSize: 11),
        ),
      ],
    );
  }

  Widget _buildEmpty(WhatsappMediaSnapshot? snapshot) {
    final hasFilters = _filter != WhatsappMediaFilter.all ||
        _minSizeMB > 0 ||
        _dateFilterDays > 0;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 24),
        const Icon(Icons.chat_bubble_outline,
            size: 64, color: Color(0xFF64748B)),
        const SizedBox(height: 16),
        const Text(
          'Nenhuma média do WhatsApp encontrada',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Text(
          snapshot?.notes.join('\n\n') ??
              'O Android pode não ter indexado a pasta do WhatsApp, ou a '
                  'permissão de média não está concedida.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF94A3B8), height: 1.5),
        ),
        const SizedBox(height: 24),
        if (hasFilters) ...[
          ElevatedButton.icon(
            onPressed: _clearFilters,
            icon: const Icon(Icons.filter_alt_off),
            label: const Text('Limpar filtros'),
          ),
          const SizedBox(height: 12),
        ],
        ElevatedButton.icon(
          onPressed: _requestPermissions,
          icon: const Icon(Icons.lock_open),
          label: const Text('Verificar permissões'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _openSafPicker,
          icon: const Icon(Icons.folder_open),
          label: const Text('Escolher pasta manualmente (SAF)'),
        ),
        const SizedBox(height: 12),
        TextButton.icon(
          onPressed: _reload,
          icon: const Icon(Icons.refresh),
          label: const Text('Tentar novamente'),
        ),
      ],
    );
  }

  void _clearFilters() {
    setState(() {
      _filter = WhatsappMediaFilter.all;
      _minSizeMB = 0;
      _dateFilterDays = 0;
    });
    _reload();
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 64, color: Color(0xFFEF4444)),
            const SizedBox(height: 16),
            Text(
              'Erro ao ler a média: $_error',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFFEF4444)),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
              label: const Text('Tentar novamente'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(WhatsappMediaSnapshot snapshot) {
    return Card(
      color: const Color(0xFF151B2A),
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E293B),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.chat, color: Color(0xFF25D366)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Média acessível do WhatsApp',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${snapshot.totalItems} ficheiro(s) • '
                        '${_formatBytes(snapshot.totalBytes)}',
                        style: const TextStyle(
                          color: Color(0xFF8B5CF6),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _modeChip(
                  label: snapshot.fromSaf ? 'SAF' : 'MediaStore',
                  icon: snapshot.fromSaf ? Icons.folder_open : Icons.storage,
                ),
                const SizedBox(width: 8),
                if (snapshot.truncated)
                  _modeChip(
                    label: 'Listagem limitada',
                    icon: Icons.warning_amber_rounded,
                    color: const Color(0xFFF59E0B),
                  ),
                const Spacer(),
                if (snapshot.fromSaf)
                  TextButton(
                    onPressed: _openSafPicker,
                    child: const Text('Mudar pasta'),
                  )
                else
                  TextButton(
                    onPressed: _openSafPicker,
                    child: const Text('Usar SAF'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (_permissionLimited) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF2A1F12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.visibility_outlined,
                        size: 16, color: Color(0xFFF59E0B)),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Acesso parcial: a LIVRE só vê os itens que autorizou '
                        'no sistema. Pode ampliar o acesso nas definições.',
                        style: TextStyle(
                          color: Color(0xFFFCD34D),
                          fontSize: 11,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
            ...snapshot.notes.map(
              (note) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Icon(Icons.info_outline,
                          size: 14, color: Color(0xFF64748B)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        note,
                        style: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 11,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _modeChip({
    required String label,
    required IconData icon,
    Color color = const Color(0xFF8B5CF6),
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(color: color, fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _buildFilters() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Filtros',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: WhatsappMediaFilter.values.map((filter) {
              return ChoiceChip(
                label: Text(filter.label),
                selected: _filter == filter,
                onSelected: (_) {
                  setState(() => _filter = filter);
                  _reload();
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Tamanho:',
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
              ),
              ...[0, 5, 20, 50].map((mb) {
                return ChoiceChip(
                  label: Text(mb == 0 ? 'Todos' : '≥ $mb MB'),
                  selected: _minSizeMB == mb,
                  onSelected: (_) {
                    setState(() => _minSizeMB = mb);
                    _reload();
                  },
                );
              }),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Data:',
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
              ),
              ...[
                (0, 'Sempre'),
                (30, '30 dias'),
                (90, '90 dias'),
                (365, '1 ano'),
              ].map((entry) {
                return ChoiceChip(
                  label: Text(entry.$2),
                  selected: _dateFilterDays == entry.$1,
                  onSelected: (_) {
                    setState(() => _dateFilterDays = entry.$1);
                    _reload();
                  },
                );
              }),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Text(
                'Ordenar:',
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
              ),
              const SizedBox(width: 12),
              DropdownButton<WhatsappSort>(
                value: _sort,
                underline: const SizedBox.shrink(),
                items: const [
                  DropdownMenuItem(
                    value: WhatsappSort.sizeDesc,
                    child: Text('Maior primeiro'),
                  ),
                  DropdownMenuItem(
                    value: WhatsappSort.dateDesc,
                    child: Text('Mais recente'),
                  ),
                  DropdownMenuItem(
                    value: WhatsappSort.nameAsc,
                    child: Text('Nome (A-Z)'),
                  ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => _sort = value);
                  _reload();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBreadcrumb() {
    final segments = _currentPath.isEmpty ? <String>[] : _currentPath.split('/');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            TextButton.icon(
              onPressed: _currentPath.isEmpty ? null : _goUp,
              icon: const Icon(Icons.arrow_back, size: 16),
              label: const Text('Início'),
            ),
            for (final segment in segments) ...[
              const Text('/', style: TextStyle(color: Color(0xFF64748B))),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  segment,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _goUp() {
    setState(() {
      if (_currentPath.contains('/')) {
        _currentPath =
            _currentPath.substring(0, _currentPath.lastIndexOf('/'));
      } else {
        _currentPath = '';
      }
    });
  }

  List<Widget> _buildCurrentContent(WhatsappMediaSnapshot snapshot) {
    final current =
        _currentPath.isEmpty ? null : snapshot.findFolder(_currentPath);
    final folders = current == null ? snapshot.folders : current.children;
    final files = current == null ? <WhatsappMediaItem>[] : current.files;

    if (folders.isEmpty && files.isEmpty) {
      return [
        const Padding(
          padding: EdgeInsets.all(24),
          child: Center(
            child: Text(
              'Esta pasta não tem ficheiros com os filtros atuais.',
              style: TextStyle(color: Color(0xFF94A3B8)),
            ),
          ),
        ),
      ];
    }

    return [
      if (folders.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              const Text(
                'Pastas (maior primeiro)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              const Spacer(),
              Text(
                '${folders.length}',
                style: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
              ),
            ],
          ),
        ),
        ...folders.map((folder) => _buildFolderCard(folder, snapshot)),
      ],
      if (files.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              const Text(
                'Ficheiros',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              const Spacer(),
              Text(
                '${files.length}',
                style: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
              ),
            ],
          ),
        ),
        ...files.map((file) => _buildFileTile(file)),
      ],
    ];
  }

  Widget _buildFolderCard(
    WhatsappFolder folder,
    WhatsappMediaSnapshot snapshot,
  ) {
    final percent = snapshot.totalBytes > 0
        ? folder.totalBytes / snapshot.totalBytes
        : 0.0;
    return Card(
      color: const Color(0xFF151B2A),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _currentPath = folder.path),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  _folderIcon(folder.name),
                  color: const Color(0xFF8B5CF6),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      folder.name,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${folder.fileCount} ficheiro(s) • '
                      '${_formatBytes(folder.totalBytes)}',
                      style: const TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: percent.clamp(0.0, 1.0),
                        minHeight: 4,
                        backgroundColor: const Color(0xFF1E293B),
                        valueColor: const AlwaysStoppedAnimation(
                          Color(0xFF8B5CF6),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                children: [
                  Text(
                    '${(percent * 100).toStringAsFixed(0)}%',
                    style: const TextStyle(
                      color: Color(0xFF94A3B8),
                      fontSize: 11,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Selecionar pasta',
                    icon: const Icon(Icons.checklist, size: 20),
                    onPressed: () => _selectFolder(folder),
                  ),
                ],
              ),
              const Icon(Icons.chevron_right, color: Color(0xFF64748B)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFileTile(WhatsappMediaItem item) {
    final selected = _selected.containsKey(item.uri);
    return ListTile(
      onTap: () => _toggle(item),
      leading: Stack(
        children: [
          MediaThumbnail(
            uri: item.uri,
            size: 48,
            fallbackIcon: _iconFor(item),
            fallbackColor: _colorFor(item),
          ),
          if (selected)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: const BoxDecoration(
                  color: Color(0xFF8B5CF6),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check, size: 12, color: Colors.white),
              ),
            ),
        ],
      ),
      title: Text(
        item.displayName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
      ),
      subtitle: Text(
        '${_formatBytes(item.sizeBytes)}'
        '${item.sizeKnown ? '' : ' (tamanho desconhecido)'} • '
        '${_formatDate(item.modifiedAt)}',
        style: const TextStyle(color: Color(0xFF64748B), fontSize: 11),
      ),
      trailing: Checkbox(
        value: selected,
        onChanged: (_) => _toggle(item),
        activeColor: const Color(0xFF8B5CF6),
      ),
    );
  }

  Widget? _buildSelectionBar() {
    if (_selected.isEmpty) return null;
    return SafeArea(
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
              onPressed: _clearSelection,
              child: const Text('Limpar'),
            ),
            const SizedBox(width: 8),
            ElevatedButton.icon(
              onPressed: _trashInFlight ? null : _openReview,
              icon: const Icon(Icons.fact_check_outlined),
              label: const Text('Rever e limpar'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _folderIcon(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('image') || lower.contains('photo')) return Icons.image;
    if (lower.contains('video')) return Icons.videocam;
    if (lower.contains('audio') || lower.contains('voice')) {
      return Icons.audiotrack;
    }
    if (lower.contains('document')) return Icons.description;
    return Icons.folder;
  }

  IconData _iconFor(WhatsappMediaItem item) {
    if (item.isImage) return Icons.image;
    if (item.isVideo) return Icons.videocam;
    if (item.isAudio) return Icons.audiotrack;
    return Icons.description;
  }

  Color _colorFor(WhatsappMediaItem item) {
    if (item.isImage) return const Color(0xFF8B5CF6);
    if (item.isVideo) return const Color(0xFF22C55E);
    if (item.isAudio) return const Color(0xFF3B82F6);
    return const Color(0xFFF59E0B);
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String _formatDate(DateTime? date) {
    if (date == null) return 'data desconhecida';
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
  }
}
