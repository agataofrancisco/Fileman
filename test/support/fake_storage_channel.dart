import 'dart:async';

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

  /// Destino de remoção por URI; sem entrada, `content:` é média e `file:` não.
  final Map<String, Map<String, Object?>> targets = {};

  /// Pedidos de remoção, por ordem.
  final List<(String, List<String>)> requests = [];

  /// Respostas da pessoa ao diálogo do Android; por omissão, aceita.
  final List<bool> dialogAnswers = [];
  bool dialogLaunches = true;
  bool dialogResponds = true;
  Duration? dialogDelay;
  Duration? resolveDelay;
  final Set<String> deleteFails = {};
  bool deleteThrows = false;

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
      case 'resolveRemovalTargets':
        if (resolveDelay != null) await Future<void>.delayed(resolveDelay!);
        return [
          for (final uri in _urisOf(call))
            {
              'uri': uri,
              ...targets[uri] ??
                  (uri.startsWith('content://media/')
                      ? {'kind': 'media', 'target': uri}
                      : {'kind': 'file'}),
            },
        ];
      case 'trashUris' || 'deleteUrisPermanently':
        final uris = _urisOf(call);
        requests.add((call.method, uris));
        if (dialogLaunches && dialogResponds) {
          final delay = dialogDelay;
          if (delay == null) {
            _answerDialog(uris);
          } else {
            Timer(delay, () => _answerDialog(uris));
          }
        }
        return {'launched': dialogLaunches, 'count': uris.length};
      case 'deleteSharedFiles':
        final uris = _urisOf(call);
        requests.add((call.method, uris));
        if (deleteThrows) throw PlatformException(code: 'PERMISSION_DENIED');
        return [
          for (final uri in uris)
            {'uri': uri, 'success': !deleteFails.contains(uri)},
        ];
      case 'getAppsTotalBytes':
        if (onGetApps != null) return onGetApps!();
        return appsBytes;
    }
    return null;
  }

  List<String> _urisOf(MethodCall call) =>
      ((call.arguments as Map)['uris'] as List).cast<String>();

  /// O resultado do diálogo chega pelo canal, como no Android.
  void _answerDialog(List<String> uris) {
    final accepted = dialogAnswers.isEmpty || dialogAnswers.removeAt(0);
    TestWidgetsFlutterBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          _channel.name,
          _channel.codec.encodeMethodCall(
            MethodCall('onTrashResult', {
              'success': accepted,
              'results': [
                for (final uri in uris)
                  {
                    'uri': uri,
                    'success': accepted,
                    if (!accepted) 'errorCode': 'USER_CANCELLED',
                  },
              ],
            }),
          ),
          (_) {},
        );
  }
}
