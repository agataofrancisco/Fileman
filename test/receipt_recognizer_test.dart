import 'package:flutter_test/flutter_test.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/features/receipts/receipt_recognizer.dart';

import 'support/media_files.dart';

void main() {
  group('matchReceiptName', () {
    test('reconhece o nome e lê a data', () {
      for (final suffix in ['.pdf', ' (1).pdf', '(2).PDF']) {
        final match = matchReceiptName(
          'comprovativo_20250214_101500_000001_signed$suffix',
        );
        expect(match?.date, DateTime(2025, 2, 14), reason: suffix);
      }
    });

    test('ignora outros nomes e datas impossíveis', () {
      expect(matchReceiptName('contrato_20250214_101500_1_signed.pdf'), isNull);
      expect(matchReceiptName('comprovativo.pdf'), isNull);
      expect(
        matchReceiptName('comprovativo_20251345_101500_1_signed.pdf'),
        isNull,
      );
    });
  });

  group('matchReceiptText', () {
    test('um termo forte e dois de apoio, sem acentos nem maiúsculas', () {
      final match = matchReceiptText(
        'multicaixa EXPRESS\nData - Hora 14/02/2025 10:15\nMONTANTE 1.000,00',
      );
      expect(match?.date, DateTime(2025, 2, 14));
      expect(
        matchReceiptText('COMPROVATIVO DIGITAL\nMontante 10\nTransaccao 0001'),
        isNotNull,
      );
      expect(
        matchReceiptText('Comprovativo Digital\nMontante 10\nTransação 1')?.date,
        isNull,
      );
    });

    test('um só termo de apoio não chega', () {
      expect(matchReceiptText('MULTICAIXA Express\nMontante 10'), isNull);
    });

    test('facturas, contratos e identificação não entram', () {
      for (final text in [
        'FACTURA\nNIF 000\nMontante 10\nData - Hora 01/01/2025\nTransacção 1',
        'FACTURA/RECIBO\nNIF 000\nMULTICAIXA Express\nMontante\nTransacção',
        'CONTRATO de prestação\nCláusula 1\nMontante 10\nTransacção',
        'BILHETE DE IDENTIDADE\nValidade 01/01/2030',
      ]) {
        expect(matchReceiptText(text), isNull);
      }
    });
  });

  group('isReceiptCandidate', () {
    bool candidate(String path, {String name = 'x.jpg', String? mime}) =>
        isReceiptCandidate(
          mediaFile(
            'x',
            path: path,
            name: name,
            mime: mime,
            kind: name.endsWith('.jpg') ? MediaKind.image : MediaKind.document,
          ),
        );

    test('WhatsApp, Transferências, Documentos e capturas', () {
      expect(candidate('WhatsApp/Media/WhatsApp Images'), isTrue);
      expect(candidate('Download'), isTrue);
      expect(candidate('Documents/Banco', name: 'x.pdf'), isTrue);
      expect(candidate('Pictures/Screenshots'), isTrue);
      expect(candidate('DCIM/Screenshots'), isTrue);
    });

    test('câmara, outras pastas e outros formatos ficam de fora', () {
      expect(candidate('DCIM/Camera'), isFalse);
      expect(candidate('Music'), isFalse);
      expect(candidate('Download', name: 'x.zip'), isFalse);
      expect(
        candidate('WhatsApp/Media/WhatsApp Stickers', mime: 'image/webp'),
        isFalse,
      );
    });
  });
}
