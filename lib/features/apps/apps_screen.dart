import 'package:flutter/material.dart';

import 'package:livre/app/theme/app_theme.dart';

import 'app_storage_service.dart';

/// Ecrã de aplicações e cache.
///
/// Honestidade de dados:
/// - Só a cache da própria Espaceiro é medida e limpa diretamente.
/// - Para outras apps mostramos o tamanho do APK e atalhos para as definições
///   oficiais do Android. Dados/cache de terceiros exigiriam
///   `PACKAGE_USAGE_STATS`, permissão especial que não é solicitada.
class AppsScreen extends StatefulWidget {
  const AppsScreen({super.key});

  @override
  State<AppsScreen> createState() => _AppsScreenState();
}

class _AppsScreenState extends State<AppsScreen> with WidgetsBindingObserver {
  final AppStorageService _service = AppStorageService();
  final TextEditingController _searchController = TextEditingController();

  List<InstalledApp> _apps = [];
  OwnStorageInfo? _own;
  bool _chromeInstalled = false;
  bool _loading = true;
  bool _clearing = false;
  bool _includeSystem = false;
  bool _usageAccess = false;
  String? _error;
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Revalidar a métrica ao regressar das definições de utilização.
    if (state == AppLifecycleState.resumed) _load(showSpinner: false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({bool showSpinner = true}) async {
    if (showSpinner) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      // Iniciar os três pedidos em paralelo.
      final appsFuture =
          _service.listInstalledApps(includeSystem: _includeSystem);
      final ownFuture = _service.getOwnStorageInfo();
      final chromeFuture = _service.isChromeInstalled();
      final usageFuture = _service.hasUsageAccess();

      final apps = await appsFuture;
      final own = await ownFuture;
      final chrome = await chromeFuture;
      final usage = await usageFuture;

      if (!mounted) return;
      setState(() {
        _usageAccess = usage;
        _apps = _service.sortApps(apps, byCache: usage);
        _own = own;
        _chromeInstalled = chrome;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_apps.isEmpty) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      } else {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Falha ao atualizar: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  List<InstalledApp> get _filteredApps {
    final query = _query.trim().toLowerCase();
    final filtered = query.isEmpty
        ? [..._apps]
        : _apps
              .where(
                (app) =>
                    app.label.toLowerCase().contains(query) ||
                    app.packageName.toLowerCase().contains(query),
              )
              .toList();
    return _service.sortApps(filtered, byCache: _usageAccess);
  }

  Future<void> _confirmClearOwnCache() async {
    final own = _own;
    if (own == null || _clearing) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text(
          'Limpar cache da Espaceiro?',
          style: TextStyle(color: AppColors.textPrimary),
        ),
        content: Text(
          'Isto remove apenas ficheiros temporários da própria Espaceiro '
          '(${AppStorageService.formatBytes(own.totalCacheBytes)}). '
          'Não apaga dados internos, definições nem ficheiros de outras '
          'aplicações.',
          style: const TextStyle(color: AppColors.textSecondary, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.cleaning_services_outlined),
            label: const Text('Limpar cache'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.orange,
              foregroundColor: Colors.black,
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _clearing = true);
    try {
      final result = await _service.clearOwnCache();
      if (!mounted) return;
      setState(() {
        _own = result.info;
        _clearing = false;
      });

      final freed = result.freedBytes;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            freed > 0
                ? '${AppStorageService.formatBytes(freed)} de cache libertados.'
                : 'Não havia cache para limpar.',
          ),
          backgroundColor:
              freed > 0 ? AppColors.success : AppColors.orange,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _clearing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Falha ao limpar cache: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  Future<void> _openSettings(
    Future<void> Function() action,
    String label,
  ) async {
    try {
      await action();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível abrir $label: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Aplicações e cache'),
        backgroundColor: AppColors.background,
        actions: [
          IconButton(
            tooltip: 'Atualizar',
            onPressed: _loading ? null : () => _load(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _buildError()
              : RefreshIndicator(
                  color: AppColors.orange,
                  onRefresh: () => _load(showSpinner: false),
                  child: _buildContent(),
                ),
    );
  }

  Widget _buildContent() {
    final filtered = _filteredApps;
    final own = _own;

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              _buildUsageAccessCard(),
              const SizedBox(height: 12),
              _buildPrivacyHeader(),
              const SizedBox(height: 12),
              if (own != null) _buildOwnStorageCard(own),
              if (own != null) const SizedBox(height: 12),
              if (_chromeInstalled) ...[
                _buildShortcutCard(
                  icon: Icons.public,
                  iconColor: const Color(0xFF2563EB),
                  title: 'Chrome',
                  description:
                      'A cache do Chrome é privada. A Espaceiro abre apenas as '
                      'definições oficiais do Android para que a possa gerir.',
                  buttonLabel: 'Abrir definições do Chrome',
                  onPressed: () => _openSettings(
                    _service.openChromeSettings,
                    'as definições do Chrome',
                  ),
                ),
                const SizedBox(height: 12),
              ],
              _buildShortcutCard(
                icon: Icons.settings_suggest_outlined,
                iconColor: AppColors.orange,
                title: 'Armazenamento do Android',
                description:
                    'Ver espaço total, por tipo de ficheiro e por aplicação '
                    'nas definições do sistema.',
                buttonLabel: 'Abrir definições de armazenamento',
                onPressed: () => _openSettings(
                  _service.openSystemStorageSettings,
                  'as definições de armazenamento',
                ),
              ),
              const SizedBox(height: 20),
              _buildSectionHeader(filtered.length),
              const SizedBox(height: 12),
              _buildSearchField(),
              _buildSystemToggle(),
              const SizedBox(height: 4),
            ]),
          ),
        ),
        if (filtered.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            sliver: SliverToBoxAdapter(child: _buildEmpty()),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) => _buildAppTile(filtered[index]),
                childCount: filtered.length,
              ),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          sliver: SliverToBoxAdapter(child: _buildFooter()),
        ),
      ],
    );
  }

  Widget _buildUsageAccessCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _usageAccess
            ? const Color(0xFFE8F5EC)
            : AppColors.orangeSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: _usageAccess
              ? const Color(0xFFBFE0CB)
              : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _usageAccess
                    ? Icons.check_circle_outline
                    : Icons.info_outline,
                color: _usageAccess
                    ? AppColors.success
                    : AppColors.orange,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _usageAccess
                      ? 'Cache de outras apps medida'
                      : 'Cache de outras apps indisponível',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _usageAccess
                ? 'Com o acesso de utilização concedido, a cache aparece separada do APK e dos dados. A Espaceiro não limpa cache de terceiros: abre as definições oficiais.'
                : 'A Espaceiro mostra Indisponível em vez de zero. Para medir a cache de outras apps, concede acesso de utilização no Android.',
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              height: 1.45,
            ),
          ),
          if (!_usageAccess) ...[
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () async {
                try {
                  await _service.openUsageAccessSettings();
                } catch (e) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Falha ao abrir definições: $e')),
                  );
                }
              },
              child: const Text('Abrir acesso de utilização'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPrivacyHeader() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.shield_outlined, color: AppColors.orange, size: 22),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'A Espaceiro não acede a dados privados de outras aplicações. '
              'Com acesso de utilização, mostra a cache medida separada do APK '
              'e dos dados; sem acesso, mostra Indisponível. A limpeza de cache '
              'de terceiros é sempre feita nas definições oficiais do Android.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOwnStorageCard(OwnStorageInfo own) {
    final canClear = own.totalCacheBytes > 0 && !_clearing;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.orangeSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: AppColors.orangeSoft,
                child: Icon(Icons.android, color: AppColors.orange),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Espaceiro (esta aplicação)',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'A única cache que a Espaceiro pode limpar diretamente.',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _buildStat(
                'Cache',
                own.totalCacheBytes,
                Icons.cached,
                AppColors.orange,
              ),
              const SizedBox(width: 8),
              _buildStat(
                'Dados internos',
                own.filesBytes,
                Icons.folder_outlined,
                AppColors.orange,
              ),
              const SizedBox(width: 8),
              _buildStat(
                'APK',
                own.apkBytes,
                Icons.android,
                AppColors.success,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Soma dos componentes acessíveis: '
            '${AppStorageService.formatBytes(own.totalAccessibleBytes)}. '
            'Não inclui bibliotecas nativas nem bases de dados do sistema.',
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 11,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _openSettings(
                    () => _service.openAppSettings(
                      AppStorageService.ownPackage,
                    ),
                    'as definições da Espaceiro',
                  ),
                  icon: const Icon(Icons.settings_outlined, size: 18),
                  label: const Text('Definições'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.orange,
                    side: const BorderSide(color: AppColors.orangeSoft),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: canClear ? _confirmClearOwnCache : null,
                  icon: _clearing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cleaning_services_outlined, size: 18),
                  label: Text(
                    canClear || _clearing ? 'Limpar cache' : 'Cache vazia',
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.orange,
                    foregroundColor: Colors.black,
                    disabledBackgroundColor: AppColors.border,
                    disabledForegroundColor: AppColors.textMuted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStat(
    String label,
    int bytes,
    IconData icon,
    Color color,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                AppStorageService.formatBytes(bytes),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textMuted,
                fontSize: 10,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShortcutCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String description,
    required String buttonLabel,
    required VoidCallback onPressed,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: iconColor, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            description,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onPressed,
              icon: const Icon(Icons.open_in_new, size: 16),
              label: Text(buttonLabel),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.orange,
                side: const BorderSide(color: AppColors.orangeSoft),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(int count) {
    return Row(
      children: [
        const Text(
          'Aplicações instaladas',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: AppColors.orangeSoft,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            '$count',
            style: const TextStyle(
              color: AppColors.orange,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSearchField() {
    return TextField(
      controller: _searchController,
      onChanged: (value) => setState(() => _query = value),
      style: const TextStyle(fontSize: 14),
      decoration: InputDecoration(
        hintText: 'Procurar por nome ou pacote',
        hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 13),
        prefixIcon:
            const Icon(Icons.search, color: AppColors.textMuted, size: 20),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                tooltip: 'Limpar procura',
                onPressed: () {
                  _searchController.clear();
                  setState(() => _query = '');
                },
                icon: const Icon(
                  Icons.clear,
                  size: 18,
                  color: AppColors.textMuted,
                ),
              ),
        filled: true,
        fillColor: AppColors.surface,
        contentPadding:
            const EdgeInsets.symmetric(vertical: 0, horizontal: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.orange),
        ),
      ),
    );
  }

  Widget _buildSystemToggle() {
    return SwitchListTile(
      value: _includeSystem,
      onChanged: (value) {
        setState(() => _includeSystem = value);
        _load();
      },
      activeThumbColor: AppColors.orange,
      contentPadding: EdgeInsets.zero,
      title: const Text(
        'Mostrar apps de sistema',
        style: TextStyle(fontSize: 13, color: AppColors.textPrimary),
      ),
      subtitle: const Text(
        'Apps sem lançador podem não aparecer. A visibilidade é limitada pelo Android.',
        style: TextStyle(fontSize: 11, color: AppColors.textMuted),
      ),
    );
  }

  Widget _buildAppTile(InstalledApp app) {
    final apk = app.apkSizeBytes;
    final details = <String>[
      app.packageName,
      if (app.versionName != null && app.versionName!.isNotEmpty)
        'v${app.versionName}',
      app.hasMeasuredCache
          ? 'Cache ${AppStorageService.formatBytes(app.cacheBytes!)}'
          : 'Cache: Indisponível',
      if (apk != null) 'APK ${AppStorageService.formatBytes(apk)}',
      if (app.isSystem) 'sistema',
    ];

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.border),
      ),
      child: ListTile(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        leading: CircleAvatar(
          radius: 20,
          backgroundColor: _avatarColor(app.packageName),
          child: Text(
            _initial(app.label),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                app.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ),
            if (app.isOwnApp)
              Container(
                margin: const EdgeInsets.only(left: 6),
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: AppColors.orangeSoft,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'Espaceiro',
                  style: TextStyle(
                    color: AppColors.orange,
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
          ],
        ),
        subtitle: Text(
          details.join(' • '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 11,
            height: 1.35,
          ),
        ),
        trailing: IconButton(
          tooltip: 'Abrir definições',
          onPressed: () => _openSettings(
            () => _service.openAppSettings(app.packageName),
            'as definições de ${app.label}',
          ),
          icon: const Icon(
            Icons.settings_outlined,
            size: 20,
            color: AppColors.textSecondary,
          ),
        ),
        onTap: () => _openSettings(
          () => _service.openAppSettings(app.packageName),
          'as definições de ${app.label}',
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    final hasQuery = _query.trim().isNotEmpty;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Icon(
            hasQuery ? Icons.search_off : Icons.apps_outlined,
            size: 40,
            color: AppColors.textMuted,
          ),
          const SizedBox(height: 10),
          Text(
            hasQuery
                ? 'Nenhuma aplicação corresponde a "$_query".'
                : 'Nenhuma aplicação com lançador encontrada.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
          if (!hasQuery) ...[
            const SizedBox(height: 6),
            const Text(
              'Ative "Mostrar apps de sistema" ou verifique as definições do Android.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.textMuted,
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _load(),
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('Atualizar'),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    return const Text(
      'Tamanho do APK = base + splits. Dados e cache de outras apps não são '
      'visíveis para a Espaceiro. A limpeza de cache de terceiros é feita nas '
      'definições do Android. Nenhuma métrica é estimada ou inventada.',
      style: TextStyle(
        color: AppColors.textMuted,
        fontSize: 11,
        height: 1.45,
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.error_outline,
              size: 56,
              color: AppColors.error,
            ),
            const SizedBox(height: 14),
            const Text(
              'Não foi possível carregar as aplicações.',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 6),
            Text(
              '$_error',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => _load(),
              icon: const Icon(Icons.refresh),
              label: const Text('Tentar novamente'),
            ),
          ],
        ),
      ),
    );
  }

  Color _avatarColor(String packageName) {
    const palette = [
      AppColors.orange,
      Color(0xFF6366F1),
      Color(0xFF0EA5E9),
      Color(0xFF14B8A6),
      AppColors.orange,
      Color(0xFFEC4899),
    ];
    if (packageName.isEmpty) return palette.first;
    final hash = packageName.codeUnits.fold<int>(
      0,
      (acc, code) => (acc * 31 + code) & 0x7FFFFFFF,
    );
    return palette[hash % palette.length];
  }

  String _initial(String label) {
    final trimmed = label.trim();
    if (trimmed.isEmpty) return '?';
    return trimmed[0].toUpperCase();
  }
}
