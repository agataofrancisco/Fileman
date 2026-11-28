import 'package:flutter/material.dart';

import 'package:livre/features/ocr/document_taxonomy.dart';
import 'package:livre/features/ocr/ocr_service.dart';

/// Ecrã de extração de texto (OCR local) e classificação de documentos.
///
/// Fluxo:
///  1. O utilizador indica um URI de conteúdo (MediaStore/SAF) de um documento.
///  2. OCR local (ML Kit) extrai o texto no dispositivo, sem enviar nada para
///     a nuvem.
///  3. A taxonomia local (regras determinísticas, palavras-chave) sugere uma
///     categoria. O utilizador decide a categoria final.
///
/// Honestidade:
/// - O modelo de OCR pode ter de ser descarregado na primeira utilização (ligação
///   à Internet necessária apenas uma vez).
/// - A classificação é baseada em regras determinísticas; não é um modelo de IA
///   e não usa o Jev/TypeSafe (classificação comercial, change 09).
/// - `deleteAuthorized` é sempre false: a classificação nunca autoriza eliminação.
class ClassificationScreen extends StatefulWidget {
  const ClassificationScreen({super.key});

  @override
  State<ClassificationScreen> createState() => _ClassificationScreenState();
}

class _ClassificationScreenState extends State<ClassificationScreen> {
  final _ocrService = OcrService.shared;
  final _uriController = TextEditingController();

  String _extractedText = '';
  DocumentClassification? _classification;
  bool _ocrInFlight = false;
  bool _classifying = false;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _uriController.dispose();
    super.dispose();
  }

  Future<void> _extractText() async {
    final uri = _uriController.text.trim();
    if (uri.isEmpty) {
      setState(() => _error = 'Indique um URI de conteúdo (ex.: content://media/...)');
      return;
    }
    setState(() {
      _ocrInFlight = true;
      _error = null;
      _info = null;
    });

    final result = await _ocrService.recognizeTextFromUri(uri);
    if (!mounted) return;
    setState(() => _ocrInFlight = false);

    if (result.success) {
      setState(() {
        _extractedText = result.text;
        _classification = null;
        _info =
            'Texto extraído localmente (${result.blocks.length} bloco(s)). Nada enviado para a nuvem.';
      });
    } else {
      setState(() => _error = 'Falha no OCR: ${result.error ?? 'erro desconhecido'}');
    }
  }

  Future<void> _classify() async {
    if (_extractedText.isEmpty) {
      setState(() => _error = 'Extraia o texto antes de classificar.');
      return;
    }
    setState(() {
      _classifying = true;
      _error = null;
    });

    final classification = DocumentTaxonomy.classify(_extractedText);
    if (!mounted) return;
    setState(() {
      _classification = classification;
      _classifying = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('OCR local e classificação'),
        backgroundColor: const Color(0xFF0B0F19),
      ),
      body: _ocrInFlight || _classifying
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(16),
              child: ListView(
                children: [
                  _buildUriInput(),
                  const SizedBox(height: 16),
                  _buildOcrButton(),
                  const SizedBox(height: 16),
                  if (_error != null) _buildError(_error!),
                  if (_info != null) _buildInfo(_info!),
                  if (_extractedText.isNotEmpty) _buildTextPreview(),
                  if (_classification != null) _buildClassification(),
                  const SizedBox(height: 16),
                  _buildNotes(),
                ],
              ),
            ),
    );
  }

  Widget _buildUriInput() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'URI do documento',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _uriController,
          decoration: InputDecoration(
            hintText: 'content://media/external/images/media/123',
            hintStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
            filled: true,
            fillColor: const Color(0xFF151B2A),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: Color(0xFF1E293B)),
            ),
          ),
          style: const TextStyle(fontSize: 12),
          maxLines: 1,
        ),
        const SizedBox(height: 4),
        const Text(
          'Obtenha o URI no ecrã de ficheiros (MediaStore).',
          style: TextStyle(color: Color(0xFF64748B), fontSize: 11),
        ),
      ],
    );
  }

  Widget _buildOcrButton() {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: _ocrInFlight ? null : _extractText,
        icon: const Icon(Icons.text_fields),
        label: const Text('Extrair texto (OCR local)'),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF8B5CF6),
          foregroundColor: Colors.white,
        ),
      ),
    );
  }

  Widget _buildTextPreview() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        const Text(
          'Texto extraído',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF151B2A),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF1E293B)),
          ),
          child: Text(
            _extractedText,
            style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12, height: 1.4),
            maxLines: 12,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _classifying ? null : _classify,
            icon: const Icon(Icons.category),
            label: const Text('Classificar (taxonomia local)'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFA78BFA),
              side: const BorderSide(color: Color(0xFF2A1F3D)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildClassification() {
    final c = _classification!;
    return Card(
      margin: const EdgeInsets.only(top: 16),
      color: const Color(0xFF151B2A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: const Color(0xFF1E293B)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.category, color: Color(0xFFA78BFA), size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Categoria sugerida',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2A1F3D),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    c.confidence >= 0.6 ? 'Classificado' : 'Baixa confiança',
                    style: TextStyle(
                      color: c.confidence >= 0.6
                          ? const Color(0xFF22C55E)
                          : const Color(0xFFF59E0B),
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${c.categoryLabel}${c.subcategory != null ? ' • ${c.subcategory!}' : ''}',
              style: const TextStyle(color: Colors.white, fontSize: 16),
            ),
            const SizedBox(height: 6),
            Text(
              'Confiança: ${(c.confidence * 100).toStringAsFixed(0)}%  •  Taxonomia: ${c.taxonomyVersion}',
              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
            ),
            if (c.reasonCodes.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: c.reasonCodes
                    .map(
                      (code) => Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF2A1F3D),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          code,
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 9,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.info_outline, size: 16, color: Color(0xFF94A3B8)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Regras determinísticas (palavras-chave). Não é IA e não usa o Jev/TypeSafe. '
                    'A classificação nunca autoriza eliminação.',
                    style: const TextStyle(color: Color(0xFF64748B), fontSize: 10),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildError(String message) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1110),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF3E2723)),
      ),
      child: Text(
        message,
        style: const TextStyle(color: Color(0xFFF59E0B), fontSize: 11),
      ),
    );
  }

  Widget _buildInfo(String message) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1F2D),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF2A4A6D)),
      ),
      child: Text(
        message,
        style: const TextStyle(color: Color(0xFF93C5FD), fontSize: 11),
      ),
    );
  }

  Widget _buildNotes() {
    return Container(
      margin: const EdgeInsets.only(top: 20),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF151B2A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF1E293B)),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Notas',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          ),
          SizedBox(height: 6),
          Text(
            '• OCR local via ML Kit (texto fica no dispositivo).',
            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11, height: 1.4),
          ),
          Text(
            '• Primeira utilização pode descarregar o modelo do ML Kit (ligação à Internet uma única vez).',
            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11, height: 1.4),
          ),
          Text(
            '• Classificação por regras determinísticas (pt-AO / inglês). Não envia dados para o Jev/TypeSafe.',
            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11, height: 1.4),
          ),
          Text(
            '• A classificação nunca autoriza eliminação de ficheiros (deleteAuthorized = false).',
            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11, height: 1.4),
          ),
        ],
      ),
    );
  }
}
