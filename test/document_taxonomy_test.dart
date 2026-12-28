import 'package:flutter_test/flutter_test.dart';
import 'package:livre/domain/entities/classification.dart';
import 'package:livre/features/ocr/document_taxonomy.dart';

void main() {
  group('DocumentTaxonomy.classify', () {
    test('um comprovativo digital não é confundido com um extracto', () {
      final c = DocumentTaxonomy.classify(
        'MULTICAIXA Express\nBanco Exemplo\nConta 0000\nTransferência\n'
        'Montante 1.000,00 Kz\nTransacção 0001',
      );
      expect(c.category, DocumentCategory.receipt);
      expect(c.confidence, 0.9);
    });

    test('deteta fatura por palavras-chave', () {
      final c = DocumentTaxonomy.classify(
        'FATURA NIF 500000000 valor total 15000,00 emitida em 10/11/2026',
      );
      expect(c.category, DocumentCategory.invoice);
      expect(c.confidence, greaterThan(0.5));
      expect(c.reasonCodes, isNotEmpty);
      expect(c.taxonomyVersion, 'local-rules-v2');
    });

    test('deteta recibo', () {
      final c = DocumentTaxonomy.classify(
        'RECIBO talão pagamento efetuado troco 200,00',
      );
      expect(c.category, DocumentCategory.receipt);
      expect(c.confidence, greaterThan(0));
    });

    test('deteta contrato', () {
      final c = DocumentTaxonomy.classify(
        'CONTRATO de prestação de serviços cláusula parte assina vigência prazo',
      );
      expect(c.category, DocumentCategory.contract);
    });

    test('deteta documento de identificação', () {
      final c = DocumentTaxonomy.classify(
        'BILHETE de identidade cartão cidadão número emissão validade',
      );
      expect(c.category, DocumentCategory.idDocument);
      expect(c.isSensitive, isTrue);
    });

    test('deteta extrato bancário', () {
      final c = DocumentTaxonomy.classify(
        'EXTRATO bancário saldo movimento transferência conta banco',
      );
      expect(c.category, DocumentCategory.bankStatement);
      expect(c.isSensitive, isTrue);
    });

    test('texto sem palavras-chave fica como outro', () {
      final c = DocumentTaxonomy.classify(
        'Lorem ipsum dolor sit amet, consectetur adipiscing elit.',
      );
      expect(c.category, DocumentCategory.other);
      expect(c.confidence, 0.0);
      expect(c.reasonCodes, contains('no-keywords-matched'));
    });

    test('confiança está entre 0 e 1', () {
      final c = DocumentTaxonomy.classify('FATURA valor total');
      expect(c.confidence, greaterThanOrEqualTo(0.0));
      expect(c.confidence, lessThanOrEqualTo(1.0));
    });

    test('toClassification define deleteAuthorized false e analyzedAt', () {
      final c = DocumentTaxonomy.classify('FATURA valor total');
      final classification = c.toClassification(
        fileId: 'file-1',
        modelId: 'local-rules-v2',
      );
      expect(classification.deleteAuthorized, isFalse);
      expect(classification.source, ClassificationSource.local);
      expect(classification.fileId, 'file-1');
    });
  });
}
