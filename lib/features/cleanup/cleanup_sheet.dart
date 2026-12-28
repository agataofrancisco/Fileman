import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:livre/app/format/storage_size.dart';
import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/features/cleanup/cleanup_executor.dart';
import 'package:livre/features/cleanup/media_cleanup_builder.dart';
import 'package:livre/features/scanner/storage_service.dart';

/// Resumo, confirmação, remoção e resultado de um conjunto de ficheiros.
///
/// Devolve `null` se a pessoa desistir antes de pedir a remoção. [onRemove]
/// é chamado quando ela retira um ficheiro da selecção.
Future<CleanupOutcome?> reviewAndRemove(
  BuildContext context, {
  required CleanupExecutor executor,
  required List<CleanupItem> items,
  required CleanupType? type,
  required DateTime now,
  required String source,
  required ValueChanged<String> onRemove,
}) async {
  final CleanupPlan plan;
  try {
    plan = await executor.plan([for (final item in items) item.file]);
  } on StorageException {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não consegui preparar a revisão. Tenta outra vez.'),
        ),
      );
    }
    return null;
  }
  if (!context.mounted) return null;

  final choice = await showModalBottomSheet<_Choice>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _CleanupSheet(
      items: items,
      plan: plan,
      type: type,
      now: now,
      onRemove: onRemove,
    ),
  );
  if (choice == null || !context.mounted) return null;

  final navigator = Navigator.of(context, rootNavigator: true);
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 20),
              Expanded(
                child: Text(
                  choice.isPermanent
                      ? 'A apagar…'
                      : 'A mover para a Reciclagem…',
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  final CleanupOutcome outcome;
  try {
    outcome = await executor.run(
      choice.plan,
      permanent: choice.isPermanent,
      source: source,
    );
  } finally {
    if (navigator.mounted) navigator.pop();
  }
  if (!context.mounted) return outcome;

  final removed = [
    for (final item in items)
      if (outcome.removedIds.contains(item.file.id)) item,
  ];
  final retry = await showDialog<bool>(
    context: context,
    builder: (_) => _ResultDialog(
      outcome: outcome,
      removed: removed,
      requestedCount: choice.plan.removableCount,
      type: type,
    ),
  );
  if (retry == true && context.mounted) {
    final again = await reviewAndRemove(
      context,
      executor: executor,
      // Sem os ficheiros que a pessoa retirou antes de confirmar.
      items: [
        for (final item in items)
          if (choice.plan.contains(item.file.id)) item,
      ],
      type: type,
      now: now,
      source: source,
      onRemove: onRemove,
    );
    return again ?? outcome;
  }
  return outcome;
}

class _Choice {
  final CleanupPlan plan;
  final bool isPermanent;
  const _Choice(this.plan, {required this.isPermanent});
}

class _CleanupSheet extends StatefulWidget {
  final List<CleanupItem> items;
  final CleanupPlan plan;
  final CleanupType? type;
  final DateTime now;
  final ValueChanged<String> onRemove;

  const _CleanupSheet({
    required this.items,
    required this.plan,
    required this.type,
    required this.now,
    required this.onRemove,
  });

  @override
  State<_CleanupSheet> createState() => _CleanupSheetState();
}

class _CleanupSheetState extends State<_CleanupSheet> {
  late List<CleanupItem> _items = widget.items;
  late CleanupPlan _plan = widget.plan;
  bool _showFiles = false;

  void _remove(CleanupItem item) {
    final id = item.file.id;
    widget.onRemove(id);
    final left = [
      for (final other in _items)
        if (other.file.id != id) other,
    ];
    if (left.isEmpty) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _items = left;
      _plan = _plan.where((file) => file.id != id);
    });
  }

  List<CleanupItem> _itemsOf(List<IndexedFile> files) {
    final ids = {for (final file in files) file.id};
    return [
      for (final item in _items)
        if (ids.contains(item.file.id)) item,
    ];
  }

  Future<void> _confirm({required bool permanent}) async {
    final lost = _itemsOf([
      if (permanent) ..._plan.recyclable,
      ..._plan.permanentOnly,
    ]);
    if (lost.isNotEmpty) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Apagar de vez?'),
          content: Text(
            '${countLabel(lost.length, widget.type)}, '
            '${formatStorageSize(bytesOf(lost))}. '
            'Não há forma de os recuperar.',
          ),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.error,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Apagar de vez'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    if (mounted) {
      Navigator.pop(context, _Choice(_plan, isPermanent: permanent));
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: CustomScrollView(
                shrinkWrap: true,
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
                    sliver: SliverList.list(
                      children: [
                        Text('Rever selecção', style: text.headlineMedium),
                        const SizedBox(height: 8),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            selectionSummary(_items, widget.type),
                            style: text.titleMedium,
                          ),
                        ),
                        for (final line in _notes()) ...[
                          const SizedBox(height: 8),
                          Text(
                            line,
                            style: line.contains('de vez')
                                ? text.bodyLarge
                                : text.bodyMedium,
                          ),
                        ],
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            style: TextButton.styleFrom(
                              padding: EdgeInsets.zero,
                            ),
                            onPressed: () =>
                                setState(() => _showFiles = !_showFiles),
                            child: Text(_filesLabel()),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_showFiles)
                    SliverList.builder(
                      itemCount: _items.length,
                      itemBuilder: (_, index) => _buildFile(_items[index]),
                    ),
                ],
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _buildActions(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _filesLabel() {
    if (_showFiles) return 'Esconder os ficheiros';
    return _items.length == 1
        ? 'Ver o ficheiro'
        : 'Ver os ${_items.length} ficheiros';
  }

  List<String> _notes() {
    final recent = _items
        .where((item) => item.date != null && isRecent(item.date!, widget.now))
        .length;
    final undated = _items.where((item) => item.date == null).length;
    final approximate = _items.where((item) => item.isApproximate).length;
    final missing = _plan.missing.length;
    final blocked = _plan.unsupported.length;
    final permanent = _plan.permanentOnly.length;
    return [
      if (recent > 0) recentLabel(recent),
      if (undated > 0 && undated < _items.length) '$undated sem data',
      if (approximate > 0) '$approximate com data aproximada',
      if (missing > 0)
        missing == 1
            ? '1 já não está no telefone'
            : '$missing já não estão no telefone',
      if (blocked > 0)
        'Este telefone não me deixa apagar $blocked '
            '${blocked == 1 ? 'destes ficheiros. Apaga-o' : 'destes ficheiros. Apaga-os'} '
            'na galeria ou no WhatsApp.',
      if (permanent > 0)
        permanent == 1
            ? '1 destes ficheiros não pode ir para a Reciclagem e é apagado '
                  'de vez.'
            : '$permanent destes ficheiros não podem ir para a Reciclagem e '
                  'são apagados de vez.',
      if (_plan.recyclable.isNotEmpty)
        permanent > 0
            ? 'Os outros vão para a Reciclagem. O espaço só fica livre quando '
                  'a esvaziares.'
            : 'Vão para a Reciclagem. O espaço só fica livre quando a '
                  'esvaziares.',
    ];
  }

  List<Widget> _buildActions() {
    final hasRecyclable = _plan.recyclable.isNotEmpty;
    final hasPermanent = _plan.permanentOnly.isNotEmpty;
    return [
      if (hasRecyclable)
        FilledButton(
          onPressed: () => _confirm(permanent: false),
          child: Text(hasPermanent ? 'Continuar' : 'Mover para a Reciclagem'),
        )
      else if (hasPermanent)
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.error,
            foregroundColor: Colors.white,
          ),
          onPressed: () => _confirm(permanent: true),
          child: const Text('Apagar de vez'),
        )
      else if (_plan.missing.isNotEmpty)
        FilledButton(
          onPressed: () =>
              Navigator.pop(context, _Choice(_plan, isPermanent: false)),
          child: const Text('Tirar da lista'),
        ),
      if (hasRecyclable)
        TextButton(
          style: TextButton.styleFrom(foregroundColor: AppColors.error),
          onPressed: () => _confirm(permanent: true),
          child: const Text('Apagar de vez'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
    ];
  }

  Widget _buildFile(CleanupItem item) {
    final name = item.file.displayName ?? 'Sem nome';
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 20, right: 8),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(formatStorageSize(item.bytes)),
      trailing: IconButton(
        tooltip: 'Retirar $name',
        onPressed: () => _remove(item),
        icon: const Icon(Icons.close),
      ),
    );
  }
}

/// "12 têm menos de 6 meses".
String recentLabel(int count) =>
    '$count ${count == 1 ? 'tem' : 'têm'} menos de 6 meses';

class _ResultDialog extends StatelessWidget {
  final CleanupOutcome outcome;
  final List<CleanupItem> removed;
  final int requestedCount;
  final CleanupType? type;

  const _ResultDialog({
    required this.outcome,
    required this.removed,
    required this.requestedCount,
    required this.type,
  });

  @override
  Widget build(BuildContext context) {
    final (title, body) = _text();
    final hasFailed =
        removed.isEmpty && !outcome.isCancelled && requestedCount > 0;
    return AlertDialog(
      title: Text(title),
      content: body == null ? null : Text(body),
      actions: [
        if (outcome.trashedCount > 0)
          TextButton(
            onPressed: () => _openTrash(context),
            child: const Text('Ver Reciclagem'),
          ),
        if (removed.isNotEmpty)
          TextButton(
            onPressed: () {
              final router = GoRouter.of(context);
              Navigator.pop(context);
              router.push('/cleanup-report');
            },
            child: const Text('Ver relatório'),
          ),
        if (hasFailed)
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Tentar novamente'),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Concluir'),
        ),
      ],
    );
  }

  (String, String?) _text() {
    if (outcome.isCancelled) return ('Cancelado. Nada foi apagado.', null);
    if (requestedCount == 0) {
      return (
        'Lista actualizada',
        'Esses ficheiros já não estavam no telefone.',
      );
    }
    if (removed.isEmpty) {
      return (
        'Nada foi apagado',
        'O Android não concluiu a operação. Os ficheiros continuam marcados.',
      );
    }
    const trashNote = 'O espaço só fica livre quando a esvaziares.';
    final failed = outcome.failedCount;
    final trashed = outcome.trashedCount;
    if (failed > 0) {
      return (
        '${trashed == removed.length ? 'Movi' : 'Apaguei'} '
            '${removed.length} de $requestedCount',
        '$failed ${failed == 1 ? 'continua no telefone e fica marcado' : 'continuam no telefone e ficam marcados'}.'
            '${trashed > 0 ? ' $trashNote' : ''}',
      );
    }
    final amount =
        '${countLabel(removed.length, type)}, '
        '${formatStorageSize(bytesOf(removed))}.';
    if (trashed == removed.length) {
      return ('Movidos para a Reciclagem', '$amount $trashNote');
    }
    if (trashed == 0) return ('Apagados', amount);
    return (
      'Apagados',
      '$amount $trashed na Reciclagem e ${outcome.deletedIds.length} de vez. '
          '$trashNote',
    );
  }

  Future<void> _openTrash(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    if (await StorageService.openTrash()) return;
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'Abre a Reciclagem na galeria ou na aplicação Ficheiros.',
        ),
      ),
    );
  }
}
