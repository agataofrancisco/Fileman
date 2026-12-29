import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:livre/data/repositories/receipt_store.dart';
import 'package:livre/domain/entities/receipt_record.dart';

ReceiptRecord _record(String id, {int updatedAt = 0, bool corrected = false}) =>
    ReceiptRecord(
      fileId: id,
      category: 'receipt',
      paymentDate: DateTime(2025, 2, 14),
      confidence: 0.9,
      reasonCodes: const ['texto-de-comprovativo'],
      taxonomyVersion: 'local-rules-v2',
      dateCorrectedByUser: corrected,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(updatedAt),
    );

void main() {
  group('ReceiptStore', () {
    test('load() retorna null quando o ficheiro não existe', () async {
      final directory = await Directory.systemTemp.createTemp('receipt_store_');
      try {
        final store = ReceiptStore(File('${directory.path}/nao_existe.jsonl'));
        expect(await store.load(), isNull);
      } finally {
        await directory.delete(recursive: true);
      }
    });

    test('load() lê registos e o último vence para o mesmo fileId', () async {
      final directory = await Directory.systemTemp.createTemp('receipt_store_');
      try {
        final file = File('${directory.path}/receipts.jsonl');
        await file.writeAsString('''
${jsonEncode(_record('a', updatedAt: 100).toJson())}
${jsonEncode(_record('a', updatedAt: 200, corrected: true).toJson())}
''');
        final store = ReceiptStore(file);
        final loaded = await store.load();
        expect(loaded, isNotNull);
        final record = loaded!['a'];
        expect(record, isNotNull);
        expect(record!.confidence, 0.9);
        expect(record.dateCorrectedByUser, isTrue);
        expect(record.updatedAt.millisecondsSinceEpoch, 200);
      } finally {
        await directory.delete(recursive: true);
      }
    });

    test(
      'load() ignora linhas vazias e incompletas sem perder as outras',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'receipt_store_',
        );
        try {
          final file = File('${directory.path}/receipts.jsonl');
          await file.writeAsString('''
${jsonEncode(_record('a', updatedAt: 100).toJson())}

linha partida {
${jsonEncode(_record('b', updatedAt: 200).toJson())}
''');
          final store = ReceiptStore(file);
          final loaded = await store.load();
          expect(loaded, isNotNull);
          expect(loaded!, hasLength(2));
          expect(loaded.containsKey('a'), isTrue);
          expect(loaded.containsKey('b'), isTrue);
        } finally {
          await directory.delete(recursive: true);
        }
      },
    );

    test('load() lê os outros quando um acento ficou cortado', () async {
      final directory = await Directory.systemTemp.createTemp('receipt_store_');
      try {
        final file = File('${directory.path}/receipts.jsonl');
        await file.writeAsBytes([
          ...utf8.encode(
            '${jsonEncode(_record('a').toJson())}\n{"fileId":"recibo_',
          ),
          utf8.encode('ç').first,
        ]);
        final store = ReceiptStore(file);
        await store.append([_record('b')]);
        expect((await store.load())?.keys, ['a', 'b']);
      } finally {
        await directory.delete(recursive: true);
      }
    });

    test('append() acrescenta registos como linhas JSON', () async {
      final directory = await Directory.systemTemp.createTemp('receipt_store_');
      try {
        final file = File('${directory.path}/receipts.jsonl');
        final store = ReceiptStore(file);
        await store.append([_record('a', updatedAt: 100)]);
        await store.append([_record('b', updatedAt: 200)]);
        final loaded = await store.load();
        expect(loaded, isNotNull);
        expect(loaded!, hasLength(2));
        expect(loaded['a']?.fileId, 'a');
        expect(loaded['b']?.fileId, 'b');
      } finally {
        await directory.delete(recursive: true);
      }
    });

    test('append() cria o ficheiro quando ainda não existe', () async {
      final directory = await Directory.systemTemp.createTemp('receipt_store_');
      try {
        final file = File('${directory.path}/receipts.jsonl');
        expect(await file.exists(), isFalse);
        final store = ReceiptStore(file);
        await store.append([_record('a', updatedAt: 100)]);
        expect(await file.exists(), isTrue);
        final loaded = await store.load();
        expect(loaded, isNotNull);
        expect(loaded!, hasLength(1));
      } finally {
        await directory.delete(recursive: true);
      }
    });

    test('append() começa cada escrita com nova linha', () async {
      final directory = await Directory.systemTemp.createTemp('receipt_store_');
      try {
        final file = File('${directory.path}/receipts.jsonl');
        // Simula uma linha cortada no final (sem nova linha a fechar).
        await file.writeAsString('linha cortada sem fechar');
        final store = ReceiptStore(file);
        await store.append([_record('a', updatedAt: 100)]);
        final content = await file.readAsString();
        expect(content, contains('\n'));
        final loaded = await store.load();
        expect(loaded, isNotNull);
        // A linha cortada é ignorada; o registo novo é lido.
        expect(loaded!, hasLength(1));
        expect(loaded.containsKey('a'), isTrue);
      } finally {
        await directory.delete(recursive: true);
      }
    });

    test('rewrite() substitui todo o conteúdo atómicamente', () async {
      final directory = await Directory.systemTemp.createTemp('receipt_store_');
      try {
        final file = File('${directory.path}/receipts.jsonl');
        await file.writeAsString(
          jsonEncode(_record('velho', updatedAt: 1).toJson()),
        );
        final store = ReceiptStore(file);
        await store.rewrite([_record('novo', updatedAt: 2)]);
        final loaded = await store.load();
        expect(loaded, isNotNull);
        expect(loaded!, hasLength(1));
        expect(loaded.containsKey('velho'), isFalse);
        expect(loaded.containsKey('novo'), isTrue);
        // O ficheiro temporário não fica para trás.
        expect(
          await File('${directory.path}/receipts.jsonl.tmp').exists(),
          isFalse,
        );
      } finally {
        await directory.delete(recursive: true);
      }
    });
  });
}
