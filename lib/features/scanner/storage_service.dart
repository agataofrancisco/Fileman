import 'dart:async';
import 'package:flutter/services.dart';

/// Serviço que comunica com o código nativo Android via MethodChannel.
/// Canal: ao.libre.fileman/storage
class StorageService {
  static const MethodChannel _channel = MethodChannel('ao.libre.fileman/storage');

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

  /// Solicita permissões de mídia.
  static Future<void> requestMediaPermissions({int requestCode = 2001}) async {
    try {
      await _channel.invokeMethod('requestMediaPermissions', {'requestCode': requestCode});
    } on PlatformException catch (e) {
      throw StorageException(e.message ?? 'Falha ao solicitar permissões', e.code);
    }
  }

  /// Consulta itens de mídia via MediaStore.
  /// [mediaType]: 'image', 'video', 'audio' ou null para todos.
  /// [limit]: número máximo de itens.
  /// [whatsappOnly]: filtrar apenas origem WhatsApp.
  static Future<List<Map<String, dynamic>>> queryMedia({
    String? mediaType,
    int limit = 200,
    bool whatsappOnly = false,
  }) async {
    try {
      final result = await _channel.invokeMethod('queryMedia', {
        'mediaType': mediaType,
        'limit': limit,
        'whatsappOnly': whatsappOnly,
      });
      return _toStringMapList(result);
    } on PlatformException catch (e) {
      throw StorageException(e.message ?? 'Falha ao consultar mídia', e.code);
    }
  }

  /// Move URIs do MediaStore para o lixo (createTrashRequest).
  static Future<List<Map<String, dynamic>>> trashUris(List<String> uris) async {
    try {
      final result = await _channel.invokeMethod('trashUris', {'uris': uris});
      return _toStringMapList(result);
    } on PlatformException catch (e) {
      throw StorageException(e.message ?? 'Falha ao mover para lixo', e.code);
    }
  }

  /// Eliminação permanente de URIs (createDeleteRequest).
  static Future<List<Map<String, dynamic>>> deleteUrisPermanently(List<String> uris) async {
    try {
      final result = await _channel.invokeMethod('deleteUrisPermanently', {'uris': uris});
      return _toStringMapList(result);
    } on PlatformException catch (e) {
      throw StorageException(e.message ?? 'Falha ao eliminar', e.code);
    }
  }

  /// Obtém estatísticas de armazenamento de uma aplicação.
  static Future<Map<String, dynamic>> getAppStorageInfo(String packageName) async {
    try {
      final result = await _channel.invokeMethod('getAppStorageInfo', {'packageName': packageName});
      return _toStringMap(result);
    } on PlatformException catch (e) {
      return {'error': e.message, 'code': e.code};
    }
  }

  /// Abre definições de armazenamento de uma aplicação.
  static Future<void> openAppStorageSettings(String packageName) async {
    try {
      await _channel.invokeMethod('openAppStorageSettings', {'packageName': packageName});
    } on PlatformException catch (e) {
      throw StorageException(e.message ?? 'Falha ao abrir definições', e.code);
    }
  }

  /// Abre definições de armazenamento do Chrome.
  static Future<void> openChromeStorageSettings() async {
    try {
      await _channel.invokeMethod('openChromeStorageSettings');
    } on PlatformException catch (e) {
      throw StorageException(e.message ?? 'Falha ao abrir definições do Chrome', e.code);
    }
  }

  /// Verifica se MANAGE_EXTERNAL_STORAGE está concedido.
  static Future<bool> isManageExternalStorageGranted() async {
    try {
      final result = await _channel.invokeMethod<bool>('isManageExternalStorageGranted');
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  // ========== SAF (Storage Access Framework) ==========

  /// Abre o picker do sistema para o utilizador escolher uma pasta (ex.: WhatsApp Media).
  static Future<void> safOpenTreePicker() async {
    try {
      await _channel.invokeMethod('safOpenTreePicker');
    } on PlatformException catch (e) {
      throw StorageException(e.message ?? 'Falha ao abrir seletor de pasta', e.code);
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
      throw StorageException(e.message ?? 'Falha ao verificar eliminação SAF', e.code);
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
      throw StorageException(e.message ?? 'Falha ao eliminar documento SAF', e.code);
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
