import 'package:flutter_test/flutter_test.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/storage_overview.dart';
import 'package:livre/features/home/storage_overview_builder.dart';

const int gb = 1000000000;

IndexedFile file(
  String id, {
  required int size,
  MediaKind kind = MediaKind.video,
  String? path,
  String? name,
  String? sourceKind,
  String? volumeName,
  String? uri,
}) {
  return IndexedFile(
    id: id,
    sourceId: 'mediastore_external',
    contentUri: uri ?? 'content://media/$id',
    displayName: name ?? '$id.bin',
    relativePath: path,
    sizeBytes: size,
    mediaKind: kind,
    scanGeneration: 1,
    sourceKind: sourceKind,
    volumeName: volumeName,
  );
}

CategoryUsage usageOf(List<CategoryUsage> usage, UsageCategory category) =>
    usage.singleWhere((entry) => entry.category == category);

void main() {
  const space = SpaceStatus(totalBytes: 128 * gb, freeBytes: 6 * gb);

  group('espaço recomendado', () {
    test('é 15% da capacidade e o que falta arredonda para cima', () {
      expect(space.recommendedFreeBytes, 19200000000);
      expect(space.missingBytes, 14 * gb);
      expect(space.isComfortable, isFalse);
    });

    test('no limite exacto já há folga e não falta nada', () {
      const exact = SpaceStatus(totalBytes: 100 * gb, freeBytes: 15 * gb);
      expect(exact.isComfortable, isTrue);
      expect(exact.missingBytes, 0);
    });
  });

  group('consumo por categoria', () {
    test('a média do WhatsApp conta só em WhatsApp', () {
      final usage = buildCategoryUsage(
        files: [
          file('v1', size: 2 * gb, sourceKind: 'whatsapp_media'),
          file('v2', size: 5 * gb),
        ],
        space: space,
        appsBytes: null,
      );
      expect(usageOf(usage, UsageCategory.whatsapp).bytes, 2 * gb);
      expect(usageOf(usage, UsageCategory.whatsapp).fileIds, ['v1']);
      expect(usageOf(usage, UsageCategory.videos).bytes, 5 * gb);
      expect(usageOf(usage, UsageCategory.videos).fileIds, ['v2']);
    });

    test('ordena do maior para o menor, com Sistema e outros no fim', () {
      final usage = buildCategoryUsage(
        files: [
          file('f', size: 1 * gb, kind: MediaKind.image),
          file('v', size: 5 * gb),
        ],
        space: space,
        appsBytes: 3 * gb,
      );
      expect(usage.first.category, UsageCategory.videos);
      expect(usage[1].category, UsageCategory.apps);
      expect(usage[2].category, UsageCategory.photos);
      expect(usage.last.category, UsageCategory.other);
      expect(usage.last.bytes, (122 - 9) * gb);
    });

    test('aplicações não medidas ficam sem valor, antes da última linha', () {
      final usage = buildCategoryUsage(
        files: [file('v', size: gb)],
        space: space,
        appsBytes: null,
      );
      expect(usage[usage.length - 2].category, UsageCategory.apps);
      expect(usage[usage.length - 2].bytes, isNull);
    });

    test('Sistema e outros nunca fica negativo', () {
      final usage = buildCategoryUsage(
        files: [file('v', size: 200 * gb)],
        space: space,
        appsBytes: 5 * gb,
      );
      expect(usage.last.bytes, 0);
    });

    test('ficheiros de cartão não contam no armazenamento interno', () {
      final usage = buildCategoryUsage(
        files: [
          file('interno', size: gb, volumeName: 'external_primary'),
          file('cartao', size: 9 * gb, volumeName: '1a2b-3c4d'),
          file(
            'caminho_interno',
            size: gb,
            uri: 'file:///storage/emulated/0/Movies/a.mp4',
          ),
          file(
            'caminho_cartao',
            size: 9 * gb,
            uri: 'file:///storage/1A2B-3C4D/Movies/b.mp4',
          ),
        ],
        space: space,
        appsBytes: null,
      );
      expect(usageOf(usage, UsageCategory.videos).fileIds, [
        'interno',
        'caminho_interno',
      ]);
    });
  });

  group('pastas maiores', () {
    test('mostra no máximo cinco', () {
      final files = [
        for (var i = 0; i < 6; i++) file('$i', size: i + 1, path: 'Pasta$i/'),
      ];
      expect(topFolders(files), hasLength(5));
      expect(topFolders(files).first.path, 'Pasta5');
    });

    test('soma por pasta, do maior para o menor, com limite', () {
      final folders = topFolders([
        file('a', size: 1, path: 'DCIM/Camera/'),
        file('b', size: 2, path: 'DCIM/Camera/'),
        file('c', size: 10, path: 'Movies/c.mp4', name: 'c.mp4'),
        file('d', size: 1, path: 'Download/'),
        file('e', size: 50),
      ], limit: 2);
      expect(folders.map((folder) => folder.path), ['Movies', 'DCIM/Camera']);
      expect(folders.last.bytes, 3);
      expect(folders.last.count, 2);
    });
  });
}
