import 'package:flutter_test/flutter_test.dart';
import 'package:livre/domain/entities/file_date.dart';
import 'package:livre/domain/entities/indexed_file.dart';

IndexedFile _file({
  required String id,
  DateTime? capturedAt,
  int sizeBytes = 100,
  String? displayName,
}) {
  return IndexedFile(
    id: id,
    sourceId: 'source',
    contentUri: 'content://media/$id',
    displayName: displayName ?? id,
    sizeBytes: sizeBytes,
    capturedAt: capturedAt,
    mediaKind: MediaKind.image,
    scanGeneration: 1,
  );
}

void main() {
  final older = _file(id: 'antigo', capturedAt: DateTime(2020, 1, 1));
  final newer = _file(id: 'recente', capturedAt: DateTime(2024, 1, 1));
  final unknown = _file(id: 'sem-data', displayName: 'zzz');

  test('mais antigos deixa os ficheiros sem data no fim', () {
    final sorted = sortIndexedFiles(
      [unknown, newer, older],
      sort: FileSort.oldest,
    );
    expect(sorted.map((file) => file.id), ['antigo', 'recente', 'sem-data']);
  });

  test('mais recentes também deixa os ficheiros sem data no fim', () {
    final sorted = sortIndexedFiles(
      [unknown, older, newer],
      sort: FileSort.newest,
    );
    expect(sorted.map((file) => file.id), ['recente', 'antigo', 'sem-data']);
  });

  test('maiores ordena por tamanho e desempata pela data', () {
    final small = _file(id: 'pequeno', sizeBytes: 10);
    final bigOld = _file(
      id: 'grande-antigo',
      sizeBytes: 500,
      capturedAt: DateTime(2020),
    );
    final bigNew = _file(
      id: 'grande-recente',
      sizeBytes: 500,
      capturedAt: DateTime(2024),
    );

    final sorted = sortIndexedFiles(
      [small, bigOld, bigNew],
      sort: FileSort.largest,
    );
    expect(
      sorted.map((file) => file.id),
      ['grande-recente', 'grande-antigo', 'pequeno'],
    );
  });

  test('a data de pagamento tem prioridade sobre a data da captura', () {
    final info = effectiveFileDate(
      older,
      paymentDate: DateTime(2025, 5, 1),
    );
    expect(info.date, DateTime(2025, 5, 1));
    expect(info.origin, FileDateOrigin.payment);
  });

  test('sem qualquer data a origem é desconhecida', () {
    final info = effectiveFileDate(unknown);
    expect(info.date, isNull);
    expect(info.origin, FileDateOrigin.unknown);
  });

  group('data no nome do WhatsApp', () {
    FileDateInfo dateOf(String name, {DateTime? payment}) => effectiveFileDate(
      _file(id: 'w', displayName: name, capturedAt: DateTime(2026, 5)),
      paymentDate: payment,
    );

    test('vale mais do que a data do sistema', () {
      for (final prefix in ['IMG', 'VID', 'AUD', 'PTT', 'DOC']) {
        final info = dateOf('$prefix-20240315-WA0001.jpg');
        expect(info.date, DateTime(2024, 3, 15));
        expect(info.origin, FileDateOrigin.fileName);
      }
    });

    test('a data do pagamento continua a mandar', () {
      final info = dateOf(
        'IMG-20240315-WA0001.jpg',
        payment: DateTime(2023, 1, 2),
      );
      expect(info.date, DateTime(2023, 1, 2));
    });

    test('uma data impossível ou outro formato usa a data seguinte', () {
      expect(dateOf('IMG-20241345-WA0001.jpg').date, DateTime(2026, 5));
      expect(dateOf('IMG_20240315_101500.jpg').date, DateTime(2026, 5));
    });
  });
}
