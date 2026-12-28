import 'package:flutter/material.dart';

import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/receipt_record.dart';
import 'package:livre/features/ocr/document_taxonomy.dart';
import 'package:livre/features/ocr/ocr_service.dart';
import 'package:livre/features/ocr/payment_date_parser.dart';
import 'package:livre/features/receipts/receipt_recognizer.dart';
import 'package:livre/features/jev/jev_models.dart';
import 'package:livre/features/jev/jev_service.dart';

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
  /// URI já conhecido (por exemplo, aberto a partir da secção WhatsApp).
  final String? initialUri;

  /// Identificador do ficheiro no inventário local. Quando presente, os
  /// metadados da classificação ficam guardados no índice.
  final String? fileId;

  /// Serviços substituíveis em testes; por omissão usam-se os partilhados.
  final JevService? jevService;
  final OcrService? ocrService;

  const ClassificationScreen({
    super.key,
    this.initialUri,
    this.fileId,
    this.jevService,
    this.ocrService,
  });

  @override
  State<ClassificationScreen> createState() => _ClassificationScreenState();
}

class _ClassificationScreenState extends State<ClassificationScreen> {
  late final _ocrService = widget.ocrService ?? OcrService.shared;
  final _repository = StorageInventoryRepositoryImpl.shared;
  final _uriController = TextEditingController();

  String _extractedText = '';
  DocumentClassification? _classification;
  bool _ocrInFlight = false;
  bool _classifying = false;
  bool _jevInFlight = false;
  String? _error;
  String? _info;
  late final _jevService = widget.jevService ?? jevService;
  JevClassifyResponse? _jevResult;

  @override
  void initState() {
    super.initState();
    final uri = widget.initialUri?.trim();
    if (uri != null && uri.isNotEmpty) {
      _uriController.text = uri;
    }
  }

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

    final fileId = widget.fileId;
    final file = fileId == null ? null : await _repository.getFile(fileId);
    final result = await _ocrService.recognizeTextFromUri(
      uri,
      isPdf: file != null && isPdf(file),
    );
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
    await _persistReceiptMetadata(classification);
    if (!mounted) return;
    setState(() {
      _classification = classification;
      _classifying = false;
    });
  }

  /// Guarda apenas metadados locais (categoria, data, confiança e motivos).
  ///
  /// O texto extraído nunca é persistido. Se o utilizador já tinha corrigido a
  /// data, a correção manual prevalece sobre uma nova leitura do OCR.
  Future<void> _persistReceiptMetadata(
    DocumentClassification classification,
  ) async {
    final fileId = widget.fileId;
    if (fileId == null || fileId.isEmpty) return;

    final existing = _repository.receiptFor(fileId);
    DateTime? paymentDate;
    if (classification.category == DocumentCategory.receipt) {
      paymentDate = existing?.dateCorrectedByUser == true
          ? existing?.paymentDate
          : PaymentDateParser.parse(_extractedText);
    }

    try {
      await _repository.saveReceipt(
        ReceiptRecord(
          fileId: fileId,
          category: classification.category.name,
          paymentDate: paymentDate,
          confidence: classification.confidence,
          reasonCodes: classification.reasonCodes,
          taxonomyVersion: classification.taxonomyVersion,
          dateCorrectedByUser: existing?.dateCorrectedByUser ?? false,
          updatedAt: DateTime.now(),
        ),
      );
    } catch (_) {
      // Uma falha ao guardar metadados não impede a classificação no ecrã.
    }
  }

  Future<void> _toggleJevEnabled(bool value) async {
    // O serviço muda de estado antes de contactar o gateway: o ecrã não espera.
    final pending = _jevService.setEnabled(value);
    setState(() {
      if (!value) _jevResult = null;
    });
    await pending;
  }

  Future<void> _classifyJev() async {
    if (_extractedText.isEmpty) {
      setState(() => _error = 'Extraia o texto antes de classificar via Jev.');
      return;
    }
    setState(() {
      _jevInFlight = true;
      _error = null;
    });
    try {
      final result = await _jevService.classifyDocument(
        fileRef: 'ocr-local', // o URI nunca sai do dispositivo
        mime: 'image/jpeg',
        sizeBytes: 0,
        modifiedAt: null,
        sourceKind: null,
        ocrText: _extractedText,
        sendImage: false,
      );
      if (!mounted) return;
      setState(() {
        _jevResult = result;
        _jevInFlight = false;
      });
      if (result == null) {
        setState(() => _error =
            'A classificação via Jev não está disponível (verifique o gateway, o orçamento e o consentimento).');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _jevInFlight = false;
        _error = 'Erro na classificação Jev: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('OCR local e classificação')),
      body: _ocrInFlight || _classifying || _jevInFlight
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
                  _buildJevSection(),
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
            hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 12),
            filled: true,
            fillColor: AppColors.surface,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: AppColors.border),
            ),
          ),
          style: const TextStyle(fontSize: 12),
          maxLines: 1,
        ),
        const SizedBox(height: 4),
        const Text(
          'Obtenha o URI no ecrã de ficheiros (MediaStore).',
          style: TextStyle(color: AppColors.textMuted, fontSize: 11),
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
          backgroundColor: AppColors.orange,
          foregroundColor: AppColors.textPrimary,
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
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: Text(
            _extractedText,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 12,
              height: 1.4,
            ),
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
              foregroundColor: AppColors.orange,
              side: const BorderSide(color: AppColors.orange),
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
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.category, color: AppColors.orange, size: 20),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Categoria sugerida',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.orangeSoft,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    c.confidence >= 0.6 ? 'Classificado' : 'Baixa confiança',
                    style: TextStyle(
                      color: c.confidence >= 0.6
                          ? AppColors.success
                          : AppColors.warning,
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
              style: const TextStyle(color: AppColors.textPrimary, fontSize: 16),
            ),
            const SizedBox(height: 6),
            Text(
              'Confiança: ${(c.confidence * 100).toStringAsFixed(0)}%  •  Taxonomia: ${c.taxonomyVersion}',
              style: const TextStyle(color: AppColors.textSecondary, fontSize: 11),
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
                          color: AppColors.surfaceMuted,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          code,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 9,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
            const SizedBox(height: 8),
            const Row(
              children: [
                Icon(
                  Icons.info_outline,
                  size: 16,
                  color: AppColors.textSecondary,
                ),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Regras determinísticas (palavras-chave). Não é IA e não usa o Jev/TypeSafe. '
                    'A classificação nunca autoriza eliminação.',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 10,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildJevSection() {
    final canSendText = _jevService.consentScope.covers(JevConsentScope.ocr);
    return Card(
      margin: const EdgeInsets.only(top: 16),
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.smart_toy,
                  color: AppColors.warning,
                  size: 20,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Classificação comercial Jev/TypeSafe',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        'Beta · opt-in · visão experimental · sem conta obrigatória',
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: _jevService.jevEnabled,
                  onChanged: _toggleJevEnabled,
                  activeThumbColor: AppColors.orange,
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_jevService.jevEnabled) ...[
              _buildJevBudget(),
              const SizedBox(height: 10),
              _buildJevConsentSelector(),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _jevInFlight || _extractedText.isEmpty || !canSendText
                      ? null
                      : _classifyJev,
                  icon: const Icon(Icons.auto_awesome),
                  label: const Text('Classificar via Jev/TypeSafe'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.warning,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
              if (!canSendText) ...[
                const SizedBox(height: 6),
                const Text(
                  'Escolha «Texto OCR» para permitir o envio do texto.',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                ),
              ],
              if (_jevResult != null) _buildJevResult(),
            ] else
              const Text(
                'Ative o interruptor para usar a classificação comercial Jev/TypeSafe (beta). '
                'Não envia imagens nem texto sem o seu consentimento explícito.',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildJevBudget() {
    final b = _jevService;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.account_balance_wallet,
            size: 16,
            color: AppColors.textSecondary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Orçamento da sessão',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
                Text('${b.spentCents} cêntimos / ${b.limitCents} cêntimos',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              ],
            ),
          ),
          if (b.budgetExceeded)
            const Text('Esgotado',
                style: TextStyle(color: AppColors.error, fontSize: 11, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _buildJevConsentSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Consentimento',
          style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            _consentChip('Nenhum', JevConsentScope.none),
            const SizedBox(width: 8),
            _consentChip('Texto OCR', JevConsentScope.ocr),
            const SizedBox(width: 8),
            _consentChip('Imagem', JevConsentScope.image),
          ],
        ),
      ],
    );
  }

  Widget _consentChip(String label, JevConsentScope scope) {
    final selected = _jevService.consentScope == scope;
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => _selectConsent(scope),
    );
  }

  Future<void> _selectConsent(JevConsentScope scope) async {
    if (scope == JevConsentScope.none) {
      final pending = _jevService.revokeConsent();
      setState(() => _error = null);
      await pending;
      return;
    }
    String? error;
    try {
      await _jevService.grantConsent(scope);
    } catch (_) {
      error = 'Não foi possível registar o consentimento.';
    }
    if (!mounted) return;
    setState(() => _error = error);
  }

  Widget _buildJevResult() {
    final r = _jevResult!;
    return Card(
      margin: const EdgeInsets.only(top: 10),
      color: AppColors.surface,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Resultado Jev/TypeSafe',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            const SizedBox(height: 6),
            Text('${r.category}${r.subcategory != null ? ' • ${r.subcategory!}' : ''}',
                style: const TextStyle(color: AppColors.textPrimary, fontSize: 16)),
            const SizedBox(height: 4),
            Text(
              'Confiança: ${(r.confidence ?? 0) * 100}%  •  Modelo: ${r.modelId}  •  Sensível: ${r.sensitive ? 'sim' : 'não'}',
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 11,
              ),
            ),
            if (r.reasonCodes.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Razões: ${r.reasonCodes.join(', ')}',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 10,
                  )),
            ],
            const SizedBox(height: 6),
            const Text(
              'Nunca autoriza eliminação (deleteAuthorized = false).',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 10),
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
        color: AppColors.orangeSoft,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.orange),
      ),
      child: Text(
        message,
        style: const TextStyle(color: AppColors.textPrimary, fontSize: 12),
      ),
    );
  }

  Widget _buildInfo(String message) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(
        message,
        style: const TextStyle(color: AppColors.textPrimary, fontSize: 12),
      ),
    );
  }

  Widget _buildNotes() {
    return Container(
      margin: const EdgeInsets.only(top: 20),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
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
            style: TextStyle(color: AppColors.textSecondary, fontSize: 11, height: 1.4),
          ),
          Text(
            '• Primeira utilização pode descarregar o modelo do ML Kit (ligação à Internet uma única vez).',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 11, height: 1.4),
          ),
          Text(
            '• Classificação por regras determinísticas (pt-AO / inglês). Não envia dados para o Jev/TypeSafe.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 11, height: 1.4),
          ),
          Text(
            '• A classificação nunca autoriza eliminação de ficheiros (deleteAuthorized = false).',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 11, height: 1.4),
          ),
        ],
      ),
    );
  }
}
