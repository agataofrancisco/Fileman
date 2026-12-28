import 'dart:async';

import 'package:flutter/services.dart';

/// Serviço que comunica com o código nativo Android via MethodChannel.
/// Canal: ao.libre.fileman/storage
///
/// Também recebe eventos nativos:
///  - `onTrashResult`: resultado do diálogo de lixo/eliminação do sistema.
///  - `onPermissionsResult`: resposta ao pedido de permissões de mídia.
class StorageService {
  static const MethodChannel _channel = MethodChannel(
    'ao.libre.fileman/storage',
  );

  static final StreamController<Map<String, dynamic>> _trashController =
      StreamController<Map<String, dynamic>>.broadcast();
  static final StreamController<Map<String, dynamic>> _permissionController =
      StreamController<Map<String, dynamic>>.broadcast();
  static final StreamController<Map<String, dynamic>> _safTreeController =
      StreamController<Map<String, dynamic>>.broadcast();
  static StreamController<Map<String, dynamic>>? _allFilesController;

  static bool _handlerInstalled = false;

  /// Resultados do diálogo de lixo/eliminação do sistema.
  static Stream<Map<String, dynamic>> get trashResults =>
      _trashController.stream;

  /// Resultados de pedidos de permissão de mídia.
  static Stream<Map<String, dynamic>> get permissionResults =>
      _permissionController.stream;

  /// Árvores SAF escolhidas pelo utilizador.
  static Stream<Map<String, dynamic>> get safTreeSelections =>
      _safTreeController.stream;

  /// Instala o handler nativo -> Dart uma única vez.
  static void _installHandler() {
    if (_handlerInstalled) return;
    _handlerInstalled = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onTrashResult':
          _trashController.add(_toStringMap(call.arguments));
          break;
        case 'onPermissionsResult':
          _permissionController.add(_toStringMap(call.arguments));
          break;
        case 'onSafTreeSelected':
          _safTreeController.add(_toStringMap(call.arguments));
          break;
        case 'onAllFilesPage':
          final event = _toStringMap(call.arguments);
          final controller = _allFilesController;
          if (event['error'] != null) {
            controller?.addError(StorageException(event['error'] as String));
            controller?.close();
            _allFilesController = null;
          } else {
            for (final item in _toStringMapList(event['items'])) {
              controller?.add(item);
            }
            if (event['done'] == true) {
              controller?.close();
              _allFilesController = null;
            }
          }
          break;
      }
      return null;
    });
  }

  /// Converte Map<Object?, Object?> (retorno do MethodChannel) para Map<String, dynamic>.
  static Map<String, dynamic> _toStringMap(dynamic result) {
    if (result == null) return {};
    final map = result as Map;
    return map.map((key, value) => MapEntry(key.toString(), value));
  }

  /// Converte List<dynamic> (retorno do MethodChannel) para List<Map<String, dynamic>>.
  static List<Map<String, dynamic>> _toStringMapList(dynamic result) {
    if (result == null) return [];
    final list = result as List;
    return list.cast<Map>().map(_toStringMap).toList();
  }

  /// Verifica estado das permissões de mídia.
  static Future<Map<String, dynamic>> checkMediaPermissions() async {
    try {
      final result = await _channel.invokeMethod('checkMediaPermissions');
      return _toStringMap(result);
    } on PlatformException catch (e) {
      return {'error': e.message, 'code': e.code};
    }
  }

  /// Solicita permissões de mídia (não espera pela resposta).
  static Future<void> requestMediaPermissions({int requestCode = 2002}) async {
    try {
      await _channel.invokeMethod('requestMediaPermissions', {
        'requestCode': requestCode,
      });
    } on PlatformException catch (e) {
      throw StorageException(
        e.message ?? 'Falha ao solicitar permissões',
        e.code,
      );
    }
  }

  /// Solicita permissões de mídia e espera pela resposta do sistema.
  ///
  /// Se o utilizador não responder dentro de [timeout], devolve o estado atual.
  static Future<Map<String, dynamic>> requestMediaPermissionsAndWait({
    int requestCode = 2002,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    _installHandler();
    final completer = Completer<Map<String, dynamic>>();
    late StreamSubscription<Map<String, dynamic>> sub;

    sub = _permissionController.stream.listen((event) {
      if (event['requestCode'] == requestCode && !completer.isCompleted) {
        completer.complete(event);
      }
    });

    try {
      await requestMediaPermissions(requestCode: requestCode);
    } catch (e) {
      await sub.cancel();
      rethrow;
    }

    try {
      return await completer.future.timeout(timeout);
    } on TimeoutException {
      return checkMediaPermissions();
    } finally {
      await sub.cancel();
    }
  }

  /// Consulta itens de mídia via MediaStore.
  /// [mediaType]: 'image', 'video', 'audio', 'document' ou null para todos.
  /// [limit]: número máximo de itens.
  /// [whatsappOnly]: filtrar apenas origem WhatsApp.
  /// [relativePath]: filtrar por pasta exata (ex.: 'Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Images/').
  /// [minSizeBytes]: tamanho mínimo em bytes.
  /// [modifiedAfterMs]: modificado depois de (epoch ms).
  /// [sortBySize]: ordenar por tamanho decrescente.
  static Future<List<Map<String, dynamic>>> queryMedia({
    String? mediaType,
    int limit = 200,
    int offset = 0,
    bool whatsappOnly = false,
    String? relativePath,
    int? minSizeBytes,
    int? modifiedAfterMs,
    bool sortBySize = false,
  }) async {
    try {
      final result = await _channel.invokeMethod('queryMedia', {
        'mediaType': mediaType,
        'limit': limit,
        'offset': offset,
        'whatsappOnly': whatsappOnly,
        'relativePath': relativePath,
        'minSizeBytes': minSizeBytes,
        'modifiedAfterMs': modifiedAfterMs,
        'sortBySize': sortBySize,
      });
      return _toStringMapList(result);
    } on PlatformException catch (e) {
      throw StorageException(e.message ?? 'Falha ao consultar mídia', e.code);
    }
  }

  /// Lê todas as páginas das coleções pedidas, sem limite global de itens.
  /// Cada chamada nativa devolve uma página pequena para evitar uma resposta
  /// MethodChannel gigante em telefones com muitos ficheiros.
  static Stream<Map<String, dynamic>> queryMediaPages({
    required List<String> mediaTypes,
    bool whatsappOnly = false,
    String? relativePath,
    int? minSizeBytes,
    int? modifiedAfterMs,
    bool sortBySize = false,
    int pageSize = 250,
  }) async* {
    for (final mediaType in mediaTypes) {
      var offset = 0;
      while (true) {
        final page = await queryMedia(
          mediaType: mediaType,
          limit: pageSize,
          offset: offset,
          whatsappOnly: whatsappOnly,
          relativePath: relativePath,
          minSizeBytes: minSizeBytes,
          modifiedAfterMs: modifiedAfterMs,
          sortBySize: sortBySize,
        );
        for (final item in page) {
          yield item;
        }
        if (page.length < pageSize) break;
        offset += page.length;
      }
    }
  }

  /// Calcula SHA-256 por streaming sobre um content:// URI.
  ///
  /// [maxBytes] = 0 para hash completo; >0 para hashing parcial.
  /// Devolve `{hash, bytesRead, truncated, error}`.
  static Future<Map<String, dynamic>> hashFile({
    required String uri,
    int maxBytes = 0,
    String algorithm = 'SHA-256',
  }) async {
    try {
      final result = await _channel.invokeMethod('hashFile', {
        'uri': uri,
        'maxBytes': maxBytes,
        'algorithm': algorithm,
      });
      return _toStringMap(result);
    } on PlatformException catch (e) {
      return {'error': e.message, 'code': e.code};
    }
  }

  /// Carrega uma miniatura (JPEG) de um content:// URI.
  static Future<Uint8List?> loadThumbnail(String uri, {int size = 256}) async {
    try {
      return await _channel.invokeMethod<Uint8List>('loadThumbnail', {
        'uri': uri,
        'size': size,
      });
    } on PlatformException {
      return null;
    }
  }

  /// Pede ao sistema para mover URIs do MediaStore para o lixo.
  /// Devolve `{launched, count}`; o resultado final chega por [trashResults].
  static Future<Map<String, dynamic>> trashUris(List<String> uris) async {
    _installHandler();
    try {
      final result = await _channel.invokeMethod('trashUris', {'uris': uris});
      return _toStringMap(result);
    } on PlatformException catch (e) {
      throw StorageException(e.message ?? 'Falha ao mover para lixo', e.code);
    }
  }

  /// Pede ao sistema para eliminar permanentemente URIs do MediaStore.
  /// Devolve `{launched, count}`; o resultado final chega por [trashResults].
  static Future<Map<String, dynamic>> deleteUrisPermanently(
    List<String> uris,
  ) async {
    _installHandler();
    try {
      final result = await _channel.invokeMethod('deleteUrisPermanently', {
        'uris': uris,
      });
      return _toStringMap(result);
    } on PlatformException catch (e) {
      throw StorageException(e.message ?? 'Falha ao eliminar', e.code);
    }
  }

  /// Obtém estatísticas de armazenamento de uma aplicação.
  static Future<Map<String, dynamic>> getAppStorageInfo(
    String packageName,
  ) async {
    try {
      final result = await _channel.invokeMethod('getAppStorageInfo', {
        'packageName': packageName,
      });
      return _toStringMap(result);
    } on PlatformException catch (e) {
      return {'error': e.message, 'code': e.code};
    }
  }

  /// Abre definições de armazenamento de uma aplicação.
  static Future<void> openAppStorageSettings(String packageName) async {
    try {
      await _channel.invokeMethod('openAppStorageSettings', {
        'packageName': packageName,
      });
    } on PlatformException catch (e) {
      throw StorageException(e.message ?? 'Falha ao abrir definições', e.code);
    }
  }

  /// Abre definições de armazenamento do Chrome.
  static Future<void> openChromeStorageSettings() async {
    try {
      await _channel.invokeMethod('openChromeStorageSettings');
    } on PlatformException catch (e) {
      throw StorageException(
        e.message ?? 'Falha ao abrir definições do Chrome',
        e.code,
      );
    }
  }

  /// Abre as definições de armazenamento do Android.
  static Future<void> openSystemStorageSettings() async {    try {
      await _channel.invokeMethod('openSystemStorageSettings');
    } on PlatformException catch (e) {
      throw StorageException(
        e.message ?? 'Falha ao abrir definições do sistema',
        e.code,
      );
    }
  }

  /// Abre a Reciclagem do sistema quando o fabricante a expõe.
  /// Devolve `false` quando não existe um ecrã acessível.
  static Future<bool> openTrash() async {
    try {
      final result = await _channel.invokeMethod<bool>('openTrash');
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Verifica se o acesso de utilização está concedido (cache de terceiros).
  static Future<bool> hasUsageAccess() async {
    try {
      final result = await _channel.invokeMethod<bool>('hasUsageAccess');
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Abre as definições de acesso de utilização do Android.
  static Future<void> openUsageAccessSettings() async {
    try {
      await _channel.invokeMethod('openUsageAccessSettings');
    } on PlatformException catch (e) {
      throw StorageException(
        e.message ?? 'Falha ao abrir acesso de utilização',
        e.code,
      );
    }
  }

  /// Lista aplicações com lançador visíveis para a app (sem QUERY_ALL_PACKAGES).
  static Future<List<Map<String, dynamic>>> listInstalledApps({
    bool includeSystem = false,
  }) async {
    try {
      final result = await _channel.invokeMethod('listInstalledApps', {
        'includeSystem': includeSystem,
      });
      return _toStringMapList(result);
    } on PlatformException catch (e) {
      throw StorageException(e.message ?? 'Falha ao listar aplicações', e.code);
    }
  }

  /// Verifica se um pacote está instalado/visível.
  static Future<bool> isPackageInstalled(String packageName) async {
    try {
      final result = await _channel.invokeMethod<bool>('isPackageInstalled', {
        'packageName': packageName,
      });
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Estatísticas da própria app (cache, dados internos, APK).
  static Future<Map<String, dynamic>> getOwnStorageInfo() async {
    try {
      final result = await _channel.invokeMethod('getOwnStorageInfo');
      return _toStringMap(result);
    } on PlatformException catch (e) {
      throw StorageException(
        e.message ?? 'Falha ao obter armazenamento da app',
        e.code,
      );
    }
  }

  /// Limpa apenas a cache da própria Espaceiro.
  /// Devolve `{freedBytes, cacheBytes, externalCacheBytes, filesBytes, apkBytes}`.
  static Future<Map<String, dynamic>> clearOwnCache() async {
    try {
      final result = await _channel.invokeMethod('clearOwnCache');
      return _toStringMap(result);
    } on PlatformException catch (e) {
      throw StorageException(
        e.message ?? 'Falha ao limpar cache da app',
        e.code,
      );
    }
  }

  /// Copia um URI de conteúdo (MediaStore/SAF) para um ficheiro temporário na
  /// cache da app, necessário para executar OCR local.
  /// Devolve o caminho do ficheiro temporário ou null em caso de falha.
  static Future<String?> copyUriToTempFile(String uri) async {
    try {
      final result = await _channel.invokeMethod<String>('copyUriToTempFile', {
        'uri': uri,
      });
      return result;
    } on PlatformException catch (e) {
      throw StorageException(
        e.message ?? 'Falha ao copiar URI para ficheiro temporário',
        e.code,
      );
    }
  }

  /// Converte a primeira página de um PDF numa imagem temporária da cache.
  static Future<String?> renderPdfPageToTempFile(String uri) async {
    try {
      return await _channel.invokeMethod<String>('renderPdfPageToTempFile', {
        'uri': uri,
      });
    } on PlatformException catch (e) {
      throw StorageException(e.message ?? 'Falha ao ler o PDF', e.code);
    }
  }

  /// Diz como cada ficheiro pode ser removido: `{uri, kind, target}`, com
  /// `kind` igual a `media`, `file`, `missing` ou `unsupported`.
  static Future<List<Map<String, dynamic>>> resolveRemovalTargets(
    List<String> uris,
  ) async {
    try {
      final result = await _channel.invokeMethod('resolveRemovalTargets', {
        'uris': uris,
      });
      return _toStringMapList(result);
    } on PlatformException catch (e) {
      throw StorageException(
        e.message ?? 'Falha ao preparar a remoção',
        e.code,
      );
    }
  }

  /// Verifica se MANAGE_EXTERNAL_STORAGE está concedido.
  static Future<bool> isManageExternalStorageGranted() async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'isManageExternalStorageGranted',
      );
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  static Future<void> openAllFilesAccessSettings() async {
    try {
      await _channel.invokeMethod('openAllFilesAccessSettings');
    } on PlatformException catch (e) {
      throw StorageException(
        e.message ?? 'Falha ao abrir permissões de ficheiros',
        e.code,
      );
    }
  }

  static Future<void> openMedia(String uri, String mimeType) async {
    try {
      await _channel.invokeMethod('openMedia', {
        'uri': uri,
        'mimeType': mimeType,
      });
    } on PlatformException catch (e) {
      throw StorageException(
        e.message ?? 'Não foi possível abrir o ficheiro',
        e.code,
      );
    }
  }

  static Future<List<Map<String, dynamic>>> deleteSharedFiles(
    List<String> uris,
  ) async {
    try {
      final result = await _channel.invokeMethod('deleteSharedFiles', {
        'uris': uris,
      });
      return _toStringMapList(result);
    } on PlatformException catch (e) {
      throw StorageException(
        e.message ?? 'Falha ao eliminar ficheiros',
        e.code,
      );
    }
  }

  static Stream<Map<String, dynamic>> queryAllSharedFiles() async* {
    _installHandler();
    final controller = StreamController<Map<String, dynamic>>();
    _allFilesController = controller;
    try {
      await _channel.invokeMethod('queryAllSharedFiles');
    } on PlatformException catch (e) {
      controller.addError(
        StorageException(
          e.message ?? 'Falha ao percorrer armazenamento',
          e.code,
        ),
      );
      await controller.close();
    }
    await for (final item in controller.stream) {
      yield item;
    }
  }

  /// Obtém estatísticas reais dos volumes de armazenamento (StatFs).
  static Future<List<Map<String, dynamic>>> getVolumes() async {
    try {
      final result = await _channel.invokeMethod('getVolumes');
      return _toStringMapList(result);
    } on PlatformException catch (e) {
      throw StorageException(e.message ?? 'Falha ao obter volumes', e.code);
    }
  }

  /// Espaço ocupado por todas as aplicações e respectivos dados.
  ///
  /// Devolve `null` quando não foi possível medir (sem acesso de utilização,
  /// Android anterior ao 8 ou falha do sistema).
  static Future<int?> getAppsTotalBytes() async {
    try {
      return await _channel.invokeMethod<int>('getAppsTotalBytes');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  // ========== SAF (Storage Access Framework) ==========

  /// Abre o picker do sistema para o utilizador escolher uma pasta (ex.: WhatsApp Media).
  /// [initialUri] é uma sugestão de pasta inicial (o picker pode ignorar).
  static Future<void> safOpenTreePicker({String? initialUri}) async {
    _installHandler();
    try {
      await _channel.invokeMethod('safOpenTreePicker', {
        'initialUri': initialUri,
      });
    } on PlatformException catch (e) {
      throw StorageException(
        e.message ?? 'Falha ao abrir seletor de pasta',
        e.code,
      );
    }
  }

  /// Lista documentos de uma árvore SAF selecionada.
  /// [treeUri]: URI da árvore (se null, usa a última selecionada na sessão).
  static Future<List<Map<String, dynamic>>> safListTree({
    String? treeUri,
    int limit = 200,
  }) async {
    try {
      final result = await _channel.invokeMethod<List>('safListTree', {
        'treeUri': treeUri,
        'limit': limit,
      });
      return _toStringMapList(result);
    } on PlatformException catch (e) {
      throw StorageException(e.message ?? 'Falha ao listar pasta SAF', e.code);
    }
  }

  /// Lista os filhos diretos de uma pasta dentro de uma árvore SAF.
  /// [parentDocumentUri] = null para a raiz da árvore.
  static Future<List<Map<String, dynamic>>> safListChildren({
    String? treeUri,
    String? parentDocumentUri,
    int limit = 500,
    int offset = 0,
  }) async {
    try {
      final result = await _channel.invokeMethod<List>('safListChildren', {
        'treeUri': treeUri,
        'parentDocumentUri': parentDocumentUri,
        'limit': limit,
        'offset': offset,
      });
      return _toStringMapList(result);
    } on PlatformException catch (e) {
      throw StorageException(e.message ?? 'Falha ao listar pasta SAF', e.code);
    }
  }

  /// Verifica se um documento SAF suporta eliminação.
  static Future<bool> safSupportsDelete({
    required String documentUri,
    String? treeUri,
  }) async {
    try {
      final result = await _channel.invokeMethod<Map>('safSupportsDelete', {
        'documentUri': documentUri,
        'treeUri': treeUri,
      });
      return (result?['supportsDelete'] as bool?) ?? false;
    } on PlatformException catch (e) {
      throw StorageException(
        e.message ?? 'Falha ao verificar eliminação SAF',
        e.code,
      );
    }
  }

  /// Elimina um documento via SAF (se suportado pelo provider).
  static Future<bool> safDeleteDocument(String documentUri) async {
    try {
      final result = await _channel.invokeMethod<Map>('safDeleteDocument', {
        'documentUri': documentUri,
      });
      return (result?['success'] as bool?) ?? false;
    } on PlatformException catch (e) {
      throw StorageException(
        e.message ?? 'Falha ao eliminar documento SAF',
        e.code,
      );
    }
  }
}

class StorageException implements Exception {
  final String message;
  final String? code;
  StorageException(this.message, [this.code]);
  @override
  String toString() => 'StorageException($code: $message)';
}
