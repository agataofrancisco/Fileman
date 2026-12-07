import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livre/features/whatsapp/whatsapp_media_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WhatsappMediaService.folderSegmentsForPath', () {
    test('usa o último segmento Media, não o de Android/media', () {
      expect(
        WhatsappMediaService.folderSegmentsForPath(
          'Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Images/Sent/',
          null,
        ),
        ['WhatsApp Images', 'Sent'],
      );
    });

    test('preserva subpastas de notas de voz', () {
      expect(
        WhatsappMediaService.folderSegmentsForPath(
          'Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Voice Notes/202611/',
          null,
        ),
        ['WhatsApp Voice Notes', '202611'],
      );
    });

    test('ficheiros diretamente em Media caem na pasta raiz', () {
      expect(
        WhatsappMediaService.folderSegmentsForPath(
          'Android/media/com.whatsapp/WhatsApp/Media/',
          null,
        ),
        ['Média do WhatsApp'],
      );
    });

    test('caminho relativo já começado em WhatsApp/Media', () {
      expect(
        WhatsappMediaService.folderSegmentsForPath(
          'WhatsApp/Media/WhatsApp Video/',
          null,
        ),
        ['WhatsApp Video'],
      );
    });

    test('sem relativePath usa o bucket como nome de pasta', () {
      expect(
        WhatsappMediaService.folderSegmentsForPath(null, 'WhatsApp Images'),
        ['WhatsApp Images'],
      );
    });

    test('sem caminho nem bucket devolve pasta raiz', () {
      expect(WhatsappMediaService.folderSegmentsForPath(null, null), [
        'Média do WhatsApp',
      ]);
    });
  });

  test('carrega mais de 5000 imagens WhatsApp em páginas sem truncar', () async {
    const total = 5001;
    final offsets = <int>[];
    const channel = MethodChannel('ao.libre.fileman/storage');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'queryMedia');
          final args = Map<String, dynamic>.from(call.arguments as Map);
          final offset = args['offset'] as int;
          offsets.add(offset);
          final limit = args['limit'] as int;
          final count = (total - offset).clamp(0, limit).toInt();
          return List.generate(count, (index) {
            final id = offset + index;
            return {
              'id': '$id',
              'uri': 'content://media/external/images/media/$id',
              'displayName': 'WhatsApp Image $id.jpg',
              'mimeType': 'image/jpeg',
              'relativePath':
                  'Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Images/',
              'sizeBytes': 1024,
              'mediaKind': 'image',
              'sourceKind': 'whatsapp_media',
            };
          });
        });

    try {
      final snapshot = await WhatsappMediaService().loadFromMediaStore(
        filter: WhatsappMediaFilter.images,
      );
      expect(snapshot.totalItems, total);
      expect(snapshot.truncated, isFalse);
      expect(offsets.first, 0);
      expect(offsets.last, 5000);
    } finally {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    }
  });

  test('percorre mais de 1200 imagens SAF numa pasta escolhida', () async {
    const total = 1201;
    final offsets = <int>[];
    const channel = MethodChannel('ao.libre.fileman/storage');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'safListChildren');
          final args = Map<String, dynamic>.from(call.arguments as Map);
          final offset = args['offset'] as int;
          offsets.add(offset);
          final limit = args['limit'] as int;
          final count = (total - offset).clamp(0, limit).toInt();
          return List.generate(count, (index) {
            final id = offset + index;
            return {
              'id': 'document-$id',
              'uri': 'content://tree/document/$id',
              'displayName': 'imagem-$id.jpg',
              'mimeType': 'image/jpeg',
              'mediaKind': 'image',
              'sizeBytes': 2048,
              'isDirectory': false,
            };
          });
        });

    try {
      final snapshot = await WhatsappMediaService().loadFromSaf(
        treeUri: 'content://tree',
        filter: WhatsappMediaFilter.images,
      );
      expect(offsets, [0, 250, 500, 750, 1000]);
      expect(snapshot.totalItems, total);
      expect(snapshot.truncated, isFalse);
      expect(offsets.last, 1000);
    } finally {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    }
  });
}
