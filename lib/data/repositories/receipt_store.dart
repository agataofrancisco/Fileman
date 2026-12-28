import 'dart:convert';
import 'dart:io';

import 'package:livre/domain/entities/receipt_record.dart';

/// Leitura, acrescento e reescrita atómica dos registos de comprovativos.
///
/// Cada registo fica numa linha JSON de [`receipts.jsonl`]. Para o mesmo
/// `fileId` vale a última linha. Linhas vazias ou ilegíveis são ignoradas.
/// Cada acrescento começa com nova linha, para que uma linha cortada por falta
/// de energia não estrague a seguinte.
class ReceiptStore {
  final File _file;

  ReceiptStore(File file) : _file = file;

  /// Lê todos os registos. Retorna `null` quando o ficheiro ainda não existe.
  Future<Map<String, ReceiptRecord>?> load() async {
    if (!await _file.exists()) return null;
    final result = <String, ReceiptRecord>{};
    final lines = await _file.readAsLines();
    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      try {
        final map = jsonDecode(line) as Map<String, dynamic>;
        final record = ReceiptRecord.fromJson(map);
        if (record.fileId.isNotEmpty) result[record.fileId] = record;
      } catch (_) {
        // Linha incompleta ou ilegível: ignora só essa, não as outras.
      }
    }
    return result;
  }

  /// Acrescenta registos no fim do ficheiro, um por linha.
  ///
  /// Cada escrita começa com nova linha, de modo que uma linha anterior
  /// truncada é encerrada e a nova fica completa.
  Future<void> append(Iterable<ReceiptRecord> records) async {
    final buffer = StringBuffer();
    for (final record in records) {
      // Cada gravação começa com nova linha, para que uma linha anterior
      // truncada (sem newline a fechar) seja encerrada e a nova fique completa.
      buffer.write('\n');
      buffer.write(jsonEncode(record.toJson()));
    }
    await _file.writeAsString(buffer.toString(), mode: FileMode.append, flush: true);
  }

  /// Substitui todo o conteúdo por estes registos, de forma atómica
  /// (ficheiro temporário e `rename`).
  Future<void> rewrite(Iterable<ReceiptRecord> records) async {
    final temporary = File('${_file.path}.tmp');
    final buffer = StringBuffer();
    for (final record in records) {
      buffer.writeln(jsonEncode(record.toJson()));
    }
    await temporary.writeAsString(buffer.toString(), flush: true);
    await temporary.rename(_file.path);
  }
}
