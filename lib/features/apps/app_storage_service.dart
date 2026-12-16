import 'package:livre/features/scanner/storage_service.dart';

/// Aplicação visível para o utilizador (com lançador).
///
/// O tamanho é o dos APKs (base + splits). Dados e cache de outras apps não são
/// acessíveis sem `PACKAGE_USAGE_STATS`, permissão especial que a Espaceiro não pede.
class InstalledApp {
  final String packageName;
  final String label;
  final String? versionName;
  final bool isSystem;
  final int? apkSizeBytes;
  final int? cacheBytes;
  final String cacheSource;
  final DateTime? installedAt;
  final DateTime? updatedAt;

  const InstalledApp({
    required this.packageName,
    required this.label,
    this.versionName,
    this.isSystem = false,
    this.apkSizeBytes,
    this.cacheBytes,
    this.cacheSource = 'unavailable',
    this.installedAt,
    this.updatedAt,
  });

  /// A métrica de cache só existe com acesso de utilização concedido.
  bool get hasMeasuredCache => cacheBytes != null && cacheSource == 'system';

  factory InstalledApp.fromMap(Map<String, dynamic> map) {
    final packageName = (map['packageName'] as String?)?.trim() ?? '';
    final label = (map['label'] as String?)?.trim();
    return InstalledApp(
      packageName: packageName,
      label: (label == null || label.isEmpty) ? packageName : label,
      versionName: (map['versionName'] as String?)?.trim(),
      isSystem: map['isSystem'] == true,
      apkSizeBytes: (map['apkSizeBytes'] as num?)?.toInt(),
      cacheBytes: (map['cacheBytes'] as num?)?.toInt(),
      cacheSource: map['cacheSource'] as String? ?? 'unavailable',
      installedAt: _dateFromMilliseconds(map['installedAtMs']),
      updatedAt: _dateFromMilliseconds(map['updatedAtMs']),
    );
  }

  bool get isOwnApp => packageName == 'ao.libre.fileman';

  static DateTime? _dateFromMilliseconds(dynamic value) {
    final ms = (value as num?)?.toInt();
    if (ms == null || ms <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }
}

/// Componentes de armazenamento da própria Espaceiro que a app consegue medir.
class OwnStorageInfo {
  final int cacheBytes;
  final int externalCacheBytes;
  final int filesBytes;
  final int apkBytes;

  const OwnStorageInfo({
    required this.cacheBytes,
    required this.externalCacheBytes,
    required this.filesBytes,
    required this.apkBytes,
  });

  factory OwnStorageInfo.fromMap(Map<String, dynamic> map) {
    return OwnStorageInfo(
      cacheBytes: (map['cacheBytes'] as num?)?.toInt() ?? 0,
      externalCacheBytes: (map['externalCacheBytes'] as num?)?.toInt() ?? 0,
      filesBytes: (map['filesBytes'] as num?)?.toInt() ?? 0,
      apkBytes: (map['apkBytes'] as num?)?.toInt() ?? 0,
    );
  }

  int get totalCacheBytes => cacheBytes + externalCacheBytes;

  /// Soma dos componentes acessíveis — não representa o footprint completo da app.
  int get totalAccessibleBytes =>
      cacheBytes + externalCacheBytes + filesBytes + apkBytes;
}

/// Resultado da limpeza da cache da própria app.
class ClearCacheResult {
  final int freedBytes;
  final OwnStorageInfo info;

  const ClearCacheResult({required this.freedBytes, required this.info});
}

/// Serviço de domínio para aplicações e cache.
///
/// Regras:
/// - Só a cache da própria Espaceiro é limpa diretamente.
/// - Outras apps: apenas atalhos para as definições oficiais do Android.
/// - Nenhuma métrica inventada para dados/cache de terceiros.
class AppStorageService {
  static const String chromePackage = 'com.android.chrome';
  static const String ownPackage = 'ao.libre.fileman';

  Future<List<InstalledApp>> listInstalledApps({
    bool includeSystem = false,
  }) async {
    final maps = await StorageService.listInstalledApps(
      includeSystem: includeSystem,
    );
    return maps
        .map(InstalledApp.fromMap)
        .where((app) => app.packageName.isNotEmpty)
        .toList();
  }

  Future<OwnStorageInfo> getOwnStorageInfo() async {
    return OwnStorageInfo.fromMap(await StorageService.getOwnStorageInfo());
  }

  Future<ClearCacheResult> clearOwnCache() async {
    final map = await StorageService.clearOwnCache();
    return ClearCacheResult(
      freedBytes: (map['freedBytes'] as num?)?.toInt() ?? 0,
      info: OwnStorageInfo.fromMap(map),
    );
  }

  Future<bool> isChromeInstalled() {
    return StorageService.isPackageInstalled(chromePackage);
  }

  Future<void> openAppSettings(String packageName) {
    return StorageService.openAppStorageSettings(packageName);
  }

  Future<void> openChromeSettings() {
    return StorageService.openChromeStorageSettings();
  }

  Future<void> openSystemStorageSettings() {
    return StorageService.openSystemStorageSettings();
  }

  Future<bool> hasUsageAccess() {
    return StorageService.hasUsageAccess();
  }

  Future<void> openUsageAccessSettings() {
    return StorageService.openUsageAccessSettings();
  }

  /// Ordena por cache medida quando o acesso está concedido; caso contrário
  /// mantém a ordem por APK. Valores desconhecidos ficam sempre no fim.
  List<InstalledApp> sortApps(List<InstalledApp> apps, {required bool byCache}) {
    final sorted = [...apps];
    if (byCache) {
      sorted.sort((a, b) {
        final cacheA = a.cacheBytes;
        final cacheB = b.cacheBytes;
        if (cacheA == null && cacheB == null) {
          return (b.apkSizeBytes ?? 0).compareTo(a.apkSizeBytes ?? 0);
        }
        if (cacheA == null) return 1;
        if (cacheB == null) return -1;
        final byCacheSize = cacheB.compareTo(cacheA);
        if (byCacheSize != 0) return byCacheSize;
        return (b.apkSizeBytes ?? 0).compareTo(a.apkSizeBytes ?? 0);
      });
    } else {
      sorted.sort((a, b) {
        final byApk = (b.apkSizeBytes ?? 0).compareTo(a.apkSizeBytes ?? 0);
        if (byApk != 0) return byApk;
        return a.label.toLowerCase().compareTo(b.label.toLowerCase());
      });
    }
    return sorted;
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}
