import 'package:flutter/material.dart';
import '../scanner/storage_service.dart';
import '../scanner/poc_auto_test.dart';

/// Ecrã de Prova de Viabilidade (PoC) — valida capacidades reais de armazenamento Android.
/// Executa automaticamente todas as validações na inicialização e exibe os resultados.
/// Inclui suporte a SAF para selecionar pastas específicas (ex.: WhatsApp Media).
class PocScreen extends StatefulWidget {
  const PocScreen({super.key});

  @override
  State<PocScreen> createState() => _PocScreenState();
}

class _PocScreenState extends State<PocScreen> {
  Map<String, dynamic>? _results;
  bool _loading = true;

  // SAF
  String? _safTreeUri;
  List<Map<String, dynamic>> _safItems = [];
  bool _safLoading = false;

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

  /// Abre o seletor de pasta do sistema (SAF).
  Future<void> _openTreePicker() async {
    try {
      await StorageService.safOpenTreePicker();
      // O resultado vem via onActivityResult; aqui apenas notificamos o utilizador
      setState(() {});
    } catch (e) {
      setState(() {});
    }
  }

  /// Lista os documentos da árvore SAF selecionada (ou última usada).
  Future<void> _listSafTree() async {
    setState(() => _safLoading = true);
    try {
      final items = await StorageService.safListTree(treeUri: _safTreeUri, limit: 100);
      setState(() {
        _safItems = items;
        _safLoading = false;
      });
    } catch (e) {
      setState(() {
        _safLoading = false;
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
            else ...[
              _buildSection('1. Permissões de mídia', _results!['media_permissions']),
              _buildSection('2. MediaStore — imagens (50 itens)', _results!['mediastore_images']),
              _buildSection('3. MediaStore — origem WhatsApp', _results!['mediastore_whatsapp']),
              _buildSection('4. MANAGE_EXTERNAL_STORAGE', _results!['manage_external_storage']),
              _buildSection('5. Chrome — info de armazenamento', _results!['chrome_storage_info']),
              _buildSection('6. createTrashRequest API', _results!['trash_request_api']),
              const SizedBox(height: 24),

              // ========== SAF ==========
              const Text(
                '7. SAF — Selecionar pasta específica (ex.: WhatsApp Media)',
                style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF8B5CF6)),
              ),
              const SizedBox(height: 8),
              const Text(
                'O utilizador escolhe a pasta através do picker do sistema. Sem MANAGE_EXTERNAL_STORAGE.',
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _safLoading ? null : _openTreePicker,
                      icon: const Icon(Icons.folder_open),
                      label: const Text('Selecionar pasta (SAF)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: (_safTreeUri != null && !_safLoading) ? _listSafTree : null,
                      icon: const Icon(Icons.list),
                      label: const Text('Listar itens'),
                    ),
                  ),
                ],
              ),
              if (_safTreeUri != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Árvore: ${_safTreeUri!.length > 60 ? _safTreeUri!.substring(0, 60) + '...' : _safTreeUri}',
                  style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                ),
              ],
              if (_safLoading) const CircularProgressIndicator(),
              if (_safItems.isNotEmpty) ...[
                const SizedBox(height: 8),
                const Text('Itens na pasta:', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                SizedBox(
                  height: 200,
                  child: ListView.builder(
                    itemCount: _safItems.length,
                    itemBuilder: (context, index) {
                      final item = _safItems[index];
                      return ListTile(
                        title: Text(item['displayName'] ?? 'sem nome',
                            style: const TextStyle(fontSize: 12)),
                        subtitle: Text(
                          '${item['mediaKind']} • ${item['sizeBytes'] ?? 0} bytes',
                          style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                        ),
                        leading: const Icon(Icons.insert_drive_file, size: 20),
                      );
                    },
                  ),
                ),
              ],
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
