import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const int gb = 1000000000;

/// Canal nativo simulado, com valores que cada teste pode alterar.
class FakeStorageChannel {
  static const _channel = MethodChannel('ao.libre.fileman/storage');

  Map<String, Object> permissions = {
    'granted': true,
    'denied': false,
    'limited': false,
  };
  bool allFilesAccess = false;
  bool usageAccess = false;
  bool permissionsFail = false;
  bool volumesFail = false;
  bool settingsFail = false;
  int freeBytes = 6 * gb;
  int? appsBytes;
  List<Map<String, Object>>? volumes;
  final List<String> calls = [];

  /// Substitui a resposta de `getAppsTotalBytes`, para simular uma medição lenta.
  Future<Object?> Function()? onGetApps;

  /// Substitui a resposta de `getVolumes`, para controlar a ordem de chegada.
  Future<Object?> Function()? onGetVolumes;

  List<Map<String, Object>> internalVolume(int free) => [
    {
      'id': 'primary',
      'displayName': 'Armazenamento interno',
      'totalBytes': 128 * gb,
      'freeBytes': free,
      'mounted': true,
      'kind': 'internal',
    },
  ];

  void install() {
    final messenger = TestWidgetsFlutterBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, _handle);
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
  }

  Future<Object?> _handle(MethodCall call) async {
    calls.add(call.method);
    switch (call.method) {
      case 'checkMediaPermissions':
        if (permissionsFail) throw PlatformException(code: 'FALHA');
        return permissions;
      case 'isManageExternalStorageGranted':
        return allFilesAccess;
      case 'hasUsageAccess':
        return usageAccess;
      case 'getVolumes':
        if (volumesFail) throw PlatformException(code: 'FALHA');
        if (onGetVolumes != null) return onGetVolumes!();
        return volumes ?? internalVolume(freeBytes);
      case 'requestMediaPermissions' || 'openUsageAccessSettings':
        if (settingsFail) throw PlatformException(code: 'FALHA');
        return null;
      case 'getAppsTotalBytes':
        if (onGetApps != null) return onGetApps!();
        return appsBytes;
    }
    return null;
  }
}
