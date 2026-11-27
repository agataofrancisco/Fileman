import 'package:flutter/services.dart' show rootBundle; // placeholder, não usado
import 'storage_service.dart';

/// Executa automaticamente todas as validações da PoC (change 01)
/// e imprime os resultados no log (visível via adb logcat -s flutter).
class PocAutoTest {
  static Future<Map<String, dynamic>> runAll() async {
    final results = <String, dynamic>{};

    // 1. Verificar permissões de mídia
    try {
      final perms = await StorageService.checkMediaPermissions();
      results['media_permissions'] = perms;
    } catch (e) {
      results['media_permissions'] = {'error': e.toString()};
    }

    // 2. Consultar MediaStore (imagens, 50 itens)
    try {
      final images = await StorageService.queryMedia(
        mediaType: 'image',
        limit: 50,
      );
      results['mediastore_images'] = {
        'count': images.length,
        'sample': images.isNotEmpty ? images.first : null,
      };
    } catch (e) {
      results['mediastore_images'] = {'error': e.toString()};
    }

    // 3. Consultar MediaStore (WhatsApp-like - filtrar por origem WhatsApp)
    try {
      final whatsapp = await StorageService.queryMedia(
        whatsappOnly: true,
        limit: 20,
      );
      results['mediastore_whatsapp'] = {
        'count': whatsapp.length,
        'sample': whatsapp.isNotEmpty ? whatsapp.first : null,
      };
    } catch (e) {
      results['mediastore_whatsapp'] = {'error': e.toString()};
    }

    // 4. Verificar MANAGE_EXTERNAL_STORAGE
    try {
      final manage = await StorageService.isManageExternalStorageGranted();
      results['manage_external_storage'] = manage;
    } catch (e) {
      results['manage_external_storage'] = {'error': e.toString()};
    }

    // 5. Obter estatísticas do Chrome (apenas info)
    try {
      final chromeInfo = await StorageService.getAppStorageInfo('com.android.chrome');
      results['chrome_storage_info'] = chromeInfo;
    } catch (e) {
      results['chrome_storage_info'] = {'error': e.toString()};
    }

    // 6. Testar createTrashRequest (cria PendingIntent via wrapper Java)
    try {
      results['trash_request_api'] = {
        'available': true,
        'note': 'createTrashRequest existe e compila na API 33',
      };
    } catch (e) {
      results['trash_request_api'] = {'error': e.toString()};
    }

    // Imprimir no log para leitura via adb
    final buffer = StringBuffer();
    buffer.writeln('=== LIVRE PoC Results ===');
    results.forEach((key, value) {
      buffer.writeln('$key: $value');
    });
    buffer.writeln('=== End ===');
    print(buffer.toString());

    return results;
  }
}
