import 'package:flutter/material.dart';

import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/domain/entities/cleanup_period.dart';

/// Atalhos de período e escolha de um intervalo de meses.
class PeriodSelector extends StatelessWidget {
  final CleanupPeriod period;
  final DateTime now;

  /// Datas do ficheiro mais velho e do mais novo; limitam os anos à escolha.
  final DateTime? oldest;
  final DateTime? newest;
  final ValueChanged<CleanupPeriod> onSelected;

  const PeriodSelector({
    super.key,
    required this.period,
    required this.now,
    required this.oldest,
    required this.newest,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final range = period;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Período', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (label, value) in [
              ('Mais de 6 meses', const OlderThanSixMonths()),
              ('Este ano', CalendarYear(now.year)),
              ('Ano passado', CalendarYear(now.year - 1)),
            ])
              ChoiceChip(
                label: Text(label, maxLines: 2, softWrap: true),
                selected: period == value,
                onSelected: (_) => onSelected(value),
              ),
            ChoiceChip(
              label: Text(
                range is MonthRange
                    ? monthPairLabel(range.from, range.to, 'a')
                    : 'Escolher meses',
                maxLines: 2,
                softWrap: true,
              ),
              selected: range is MonthRange,
              onSelected: (_) => chooseMonths(context),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> chooseMonths(BuildContext context) async {
    final current = period;
    final first = oldest ?? now;
    final last = newest ?? now;
    final chosen = await showModalBottomSheet<MonthRange>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _MonthRangeSheet(
        initial: current is MonthRange ? current : MonthRange(first, last),
        years: [for (var y = first.year; y <= last.year; y++) y],
      ),
    );
    if (chosen != null) onSelected(chosen);
  }
}

class _MonthRangeSheet extends StatefulWidget {
  final MonthRange initial;
  final List<int> years;

  const _MonthRangeSheet({required this.initial, required this.years});

  @override
  State<_MonthRangeSheet> createState() => _MonthRangeSheetState();
}

class _MonthRangeSheetState extends State<_MonthRangeSheet> {
  late DateTime _from = DateTime(
    widget.initial.from.year,
    widget.initial.from.month,
  );
  late DateTime _to = DateTime(widget.initial.to.year, widget.initial.to.month);

  // Um intervalo escolhido antes pode ficar fora dos anos deste tipo.
  late final List<int> _years = {...widget.years, _from.year, _to.year}.toList()
    ..sort();

  @override
  Widget build(BuildContext context) {
    final isInverted = _from.isAfter(_to);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Escolher meses',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 16),
            _buildMonth(
              'De',
              'inicial',
              _from,
              (value) => setState(() => _from = value),
            ),
            const SizedBox(height: 16),
            _buildMonth(
              'Até',
              'final',
              _to,
              (value) => setState(() => _to = value),
            ),
            if (isInverted) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  'O início é depois do fim',
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: AppColors.error),
                ),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: isInverted
                  ? null
                  : () => Navigator.pop(context, MonthRange(_from, _to)),
              child: const Text('Ver'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMonth(
    String title,
    String which,
    DateTime value,
    ValueChanged<DateTime> onChanged,
  ) {
    final month = DropdownButtonFormField<int>(
      initialValue: value.month,
      isExpanded: true,
      decoration: InputDecoration(labelText: 'Mês $which'),
      items: [
        for (var m = 1; m <= 12; m++)
          DropdownMenuItem(value: m, child: Text(monthName(m))),
      ],
      onChanged: (m) => onChanged(DateTime(value.year, m!)),
    );
    final year = DropdownButtonFormField<int>(
      initialValue: value.year,
      isExpanded: true,
      decoration: InputDecoration(labelText: 'Ano $which'),
      items: [
        for (final y in _years) DropdownMenuItem(value: y, child: Text('$y')),
      ],
      onChanged: (y) => onChanged(DateTime(y!, value.month)),
    );
    final isLarge = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        if (isLarge) ...[
          month,
          year,
        ] else
          Row(
            children: [
              Expanded(flex: 3, child: month),
              const SizedBox(width: 12),
              Expanded(flex: 2, child: year),
            ],
          ),
      ],
    );
  }
}
