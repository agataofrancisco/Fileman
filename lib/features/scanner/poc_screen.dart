import 'package:flutter/material.dart';
import '../scanner/storage_service.dart';
import '../scanner/poc_auto_test.dart';

/// Ecrã de Prova de Viabilidade (PoC) — valida capacidades reais de armazenamento Android.
/// Executa automaticamente todas as validações na inicialização e exibe os resultados.
/// Os resultados também são impressos no log (visível via adb logcat -s flutter).
class PocScreen extends StatefulWidget {
  const PocScreen({super.key});

  @override
  State<PocScreen> createState() => _PocScreenState();
}

class _PocScreenState extends State<PocScreen> {
  Map<String, dynamic>? _results;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _runAutoTest();
  }

  Future<void> _runAutoTest() async {
    try {
      final results = await PocAutoTest.runAll();
      setState(() {
        _results = results;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('LIVRE — PoC Armazenamento'),
        backgroundColor: const Color(0xFF0B0F19),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Prova de Viabilidade (PoC) — Change 01',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF8B5CF6)),
            ),
            const SizedBox(height: 8),
            const Text(
              'Valida as capacidades obrigatórias de armazenamento Android neste dispositivo físico.',
              style: TextStyle(color: Color(0xFF94A3B8)),
            ),
            const SizedBox(height: 16),

            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_results != null) ...[
              _buildSection('1. Permissões de mídia', _results!['media_permissions']),
              _buildSection('2. MediaStore — imagens (50 itens)', _results!['mediastore_images']),
              _buildSection('3. MediaStore — origem WhatsApp', _results!['mediastore_whatsapp']),
              _buildSection('4. MANAGE_EXTERNAL_STORAGE', _results!['manage_external_storage']),
              _buildSection('5. Chrome — info de armazenamento', _results!['chrome_storage_info']),
              _buildSection('6. createTrashRequest API', _results!['trash_request_api']),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSection(String title, dynamic data) {
    return Card(
      color: const Color(0xFF151B2A),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            const SizedBox(height: 6),
            Text(_formatData(data), style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8))),
          ],
        ),
      ),
    );
  }

  String _formatData(dynamic data) {
    if (data == null) return 'não disponível';
    if (data is Map) {
      final entries = (data as Map).entries.map((e) => '${e.key}=${e.value}').join(', ');
      return '{ $entries }';
    }
    return data.toString();
  }
}
