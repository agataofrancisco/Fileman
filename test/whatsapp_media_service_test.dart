import 'package:flutter_test/flutter_test.dart';
import 'package:livre/features/whatsapp/whatsapp_media_service.dart';

void main() {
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
      expect(
        WhatsappMediaService.folderSegmentsForPath(null, null),
        ['Média do WhatsApp'],
      );
    });
  });
}
