import 'package:flutter_test/flutter_test.dart';
import 'package:livre/domain/entities/cleanup_period.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/features/cleanup/media_cleanup_builder.dart';

import 'support/media_files.dart';

void main() {
  final now = DateTime(2026, 12, 28);

  List<String> ids(Iterable<CleanupItem>? items) =>
      items!.map((item) => item.file.id).toList();

  group('groupByType', () {
    test('cada ficheiro fica num só tipo e o comprovativo tem precedência', () {
      final groups = groupByType(
        [
          mediaFile('v', kind: MediaKind.video),
          mediaFile('f'),
          mediaFile('r'),
          mediaFile('a', kind: MediaKind.audio),
          mediaFile('d', kind: MediaKind.document),
        ],
        {'r': receipt('r')},
        CleanupScope.whatsapp,
      );
      expect(ids(groups[CleanupType.videos]), ['v']);
      expect(ids(groups[CleanupType.photos]), ['f']);
      expect(ids(groups[CleanupType.audio]), ['a']);
      expect(ids(groups[CleanupType.documents]), ['d']);
      expect(ids(groups[CleanupType.receipts]), ['r']);
    });

    test('dentro do WhatsApp só entram ficheiros do WhatsApp', () {
      final files = [mediaFile('w'), mediaFile('x', path: 'Download')];
      final receipts = {'w': receipt('w'), 'x': receipt('x')};
      expect(
        ids(
          groupByType(
            files,
            receipts,
            CleanupScope.whatsapp,
          )[CleanupType.receipts],
        ),
        ['w'],
      );
      final all = groupByType(files, receipts, CleanupScope.allReceipts);
      expect(ids(all[CleanupType.receipts]), ['w', 'x']);
      expect(all.keys, [CleanupType.receipts]);
    });

    test('um reconhecimento pouco seguro continua no tipo original', () {
      final groups = groupByType(
        [mediaFile('f')],
        {'f': receipt('f', confidence: 0.5)},
        CleanupScope.whatsapp,
      );
      expect(ids(groups[CleanupType.photos]), ['f']);
    });

    test('ficheiros protegidos ficam de fora', () {
      final groups = groupByType(
        [mediaFile('p').copyWith(protected: true)],
        {},
        CleanupScope.whatsapp,
      );
      expect(groups[CleanupType.photos], isEmpty);
    });

    test('sem data de pagamento usa a do ficheiro e diz que é aproximada', () {
      final groups = groupByType(
        [mediaFile('a', date: DateTime(2025, 2)), mediaFile('b')],
        {'a': receipt('a'), 'b': receipt('b', paid: DateTime(2024, 5, 3))},
        CleanupScope.whatsapp,
      );
      final [b, a] = groups[CleanupType.receipts]!;
      expect((b.date, b.isApproximate), (DateTime(2024, 5, 3), false));
      expect((a.date, a.isApproximate), (DateTime(2025, 2), true));
    });
  });

  test('os meses vão do mais velho para o mais novo, com sem data à parte', () {
    final items = groupByType(
      [
        mediaFile('novo', date: DateTime(2025, 3, 9), bytes: 5),
        mediaFile('semdata', bytes: 100),
        mediaFile('velho', date: DateTime(2025, 1, 2), bytes: 7),
        mediaFile('fora', date: DateTime(2026, 12, 1)),
      ],
      {},
      CleanupScope.whatsapp,
    )[CleanupType.photos]!;
    final selection = selectPeriod(items, const OlderThanSixMonths(), now);
    expect(selection.months.map((month) => month.month), [
      DateTime(2025),
      DateTime(2025, 3),
    ]);
    expect(ids(selection.undated), ['semdata']);
    expect(selection.bytes, 12);
    expect(selection.count, 2);
    expect(selection.recentCount, 0);
  });

  test('conta os que têm menos de 6 meses', () {
    final items = groupByType(
      [
        mediaFile('a', date: DateTime(2026, 2)),
        mediaFile('b', date: DateTime(2026, 11)),
      ],
      {},
      CleanupScope.whatsapp,
    )[CleanupType.photos]!;
    expect(selectPeriod(items, const CalendarYear(2026), now).recentCount, 1);
  });

  group('selectionSummary', () {
    List<CleanupItem> marked(List<DateTime?> dates, {int bytes = 1000000}) => [
      for (final (index, date) in dates.indexed)
        CleanupItem(
          file: mediaFile('$index', bytes: bytes),
          date: date,
        ),
    ];

    test('meses seguidos', () {
      final items = marked([
        for (var i = 0; i < 84; i++) DateTime(2025, 1 + i % 3, 5),
      ], bytes: 12000000 ~/ 84 + 1);
      expect(
        selectionSummary(items, CleanupType.receipts),
        'Janeiro a Março de 2025: 84 comprovativos, 12 MB',
      );
    });

    test('um mês, anos diferentes, meses soltos e sem data', () {
      expect(
        selectionSummary(marked([DateTime(2025, 3, 4)]), CleanupType.photos),
        'Março de 2025: 1 foto, 1 MB',
      );
      expect(
        selectionSummary(
          marked([DateTime(2024, 12), DateTime(2025)]),
          CleanupType.videos,
        ),
        'Dezembro de 2024 a Janeiro de 2025: 2 vídeos, 2 MB',
      );
      expect(
        selectionSummary(
          marked([DateTime(2025), DateTime(2025, 3)]),
          CleanupType.videos,
        ),
        'Janeiro e Março de 2025: 2 vídeos, 2 MB',
      );
      expect(
        selectionSummary(
          marked([DateTime(2025), DateTime(2025, 3), DateTime(2025, 8)]),
          CleanupType.videos,
        ),
        '3 meses entre Janeiro e Agosto de 2025: 3 vídeos, 3 MB',
      );
      expect(
        selectionSummary(marked([null, null]), null),
        'Sem data: 2 itens, 2 MB',
      );
    });
  });

  test('as cópias das conversas nunca entram na limpeza do WhatsApp', () {
    const root = 'Android/media/com.whatsapp/WhatsApp';
    final groups = groupByType(
      [
        for (final (id, path, name) in [
          ('db', '$root/Databases', 'msgstore.db.crypt15'),
          ('bk', '$root/Backups', 'chatsettingsbackup.db.crypt15'),
          ('key', 'Android/media/com.whatsapp', 'whatsapp.key'),
          ('oculto', '$root/Media/WhatsApp Documents', '.nomedia'),
          ('doc', '$root/Media/WhatsApp Documents', 'contrato.pdf'),
          ('biz', 'WhatsApp Business/Media/WhatsApp Documents', 'acta.pdf'),
        ])
          mediaFile(
            id,
            kind: MediaKind.document,
            path: '$path/$name',
            name: name,
          ),
      ],
      const {},
      CleanupScope.whatsapp,
    );
    expect(
      groups.values.expand((items) => items).map((item) => item.file.id),
      unorderedEquals(['doc', 'biz']),
    );
  });
}
