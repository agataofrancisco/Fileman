import 'package:flutter_test/flutter_test.dart';
import 'package:livre/domain/entities/file_date.dart';
import 'package:livre/domain/entities/receipt_record.dart';
import 'package:livre/features/ocr/payment_date_parser.dart';

void main() {
  group('PaymentDateParser', () {
    test('lê uma data numérica depois da palavra pagamento', () {
      final date = PaymentDateParser.parse('Pagamento efetuado em 15/03/2024');
      expect(date, DateTime(2024, 3, 15));
    });

    test('lê uma data ISO', () {
      final date = PaymentDateParser.parse('Data: 2024-03-15\nTotal pago: 1000');
      expect(date, DateTime(2024, 3, 15));
    });

    test('lê uma data por extenso em português', () {
      final date = PaymentDateParser.parse('Pago a 3 de março de 2024');
      expect(date, DateTime(2024, 3, 3));
    });

    test('não inventa uma data quando o texto não tem uma', () {
      expect(PaymentDateParser.parse('Recibo sem data legível'), isNull);
    });

    test('rejeita uma data impossível', () {
      expect(PaymentDateParser.parse('Pagamento em 31/02/2024'), isNull);
    });

    test('corrobora pagamento apenas em documentos de recibo', () {
      expect(
        corroboratesPayment(
          'Recibo de pagamento recebido',
          classifiedAsReceipt: true,
        ),
        isTrue,
      );
      expect(
        corroboratesPayment(
          'Fatura emitida a pagar',
          classifiedAsReceipt: true,
        ),
        isFalse,
      );
      expect(
        corroboratesPayment(
          'Recibo de pagamento',
          classifiedAsReceipt: false,
        ),
        isFalse,
      );
    });
  });

  group('elegibilidade de comprovativos', () {
    ReceiptRecord receipt(DateTime date) => ReceiptRecord(
      fileId: 'f1',
      category: 'receipt',
      paymentDate: date,
      confidence: 0.9,
      updatedAt: DateTime(2024),
    );

    test('só fica elegível ao completar seis meses de calendário', () {
      final record = receipt(DateTime(2024, 3, 15));

      expect(record.eligibleFrom, DateTime(2024, 9, 15));
      expect(record.isEligible(DateTime(2024, 9, 14)), isFalse);
      expect(record.isEligible(DateTime(2024, 9, 15)), isTrue);
      expect(record.isEligible(DateTime(2024, 9, 16)), isTrue);
    });

    test('ajusta ao último dia do mês de destino', () {
      expect(
        addCalendarMonths(DateTime(2024, 8, 31), 6),
        DateTime(2025, 2, 28),
      );
      expect(
        addCalendarMonths(DateTime(2024, 2, 29), 12),
        DateTime(2025, 2, 28),
      );
    });

    test('sem data de pagamento nunca é elegível', () {
      final record = ReceiptRecord(
        fileId: 'f1',
        category: 'receipt',
        confidence: 0.9,
        updatedAt: DateTime(2024),
      );
      expect(record.isEligible(DateTime(2030)), isFalse);
    });
  });
}
