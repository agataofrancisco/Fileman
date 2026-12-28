import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/domain/entities/review_suggestion.dart';
import 'package:livre/domain/entities/storage_overview.dart';
import 'package:livre/features/home/home_controller.dart';
import 'package:livre/features/home/home_screen.dart';
import 'package:livre/features/scanner/scan_status_provider.dart';
import 'package:livre/features/scanner/scanner_service.dart';

import 'support/fake_storage_channel.dart';

class _FakeController extends HomeController {
  _FakeController(this.result);
  final AsyncValue<HomeState>? result;
  static int refreshes = 0;

  @override
  Future<HomeState> build() async => switch (result) {
    AsyncData(:final value) => value,
    AsyncError(:final error) => throw error,
    _ => await Future.delayed(const Duration(hours: 1), () => throw 'nunca'),
  };

  @override
  Future<void> refresh() async => refreshes++;
}

class _FakeScanStatus extends ScanStatusNotifier {
  _FakeScanStatus(this.value);
  final ScannerStatus value;
  @override
  ScannerStatus build() => value;
}

const _usage = [
  CategoryUsage(
    category: UsageCategory.videos,
    bytes: 34 * gb,
    fileIds: ['v1', 'v2'],
  ),
  CategoryUsage(category: UsageCategory.apps, bytes: 31 * gb),
  CategoryUsage(
    category: UsageCategory.whatsapp,
    bytes: 22 * gb,
    fileIds: ['w'],
  ),
  CategoryUsage(category: UsageCategory.audio, bytes: 0),
  CategoryUsage(category: UsageCategory.other, bytes: 35 * gb),
];

const _usageWithoutApps = [
  CategoryUsage(
    category: UsageCategory.videos,
    bytes: 34 * gb,
    fileIds: ['v1'],
  ),
  CategoryUsage(category: UsageCategory.apps, bytes: null),
  CategoryUsage(category: UsageCategory.other, bytes: 88 * gb),
];

HomeState _state({
  SpaceStatus? space = const SpaceStatus(
    totalBytes: 128 * gb,
    freeBytes: 6 * gb,
  ),
  List<CategoryUsage> usage = _usage,
  bool analysed = true,
  bool hasMediaAccess = true,
  bool limitedAccess = false,
  bool needsUsageAccess = false,
  bool isMeasuringApps = false,
  bool isPartial = false,
  bool hasOldReceipts = false,
}) => HomeState(
  space: space,
  usage: usage,
  overview: ReviewOverview(
    suggestions: [
      const ReviewSuggestion(
        id: 'whatsapp',
        kind: SuggestionKind.whatsapp,
        title: 'WhatsApp',
        reason: 'Média acessível',
        count: 3410,
        bytes: 22 * gb,
      ),
      if (hasOldReceipts)
        const ReviewSuggestion(
          id: 'receipts',
          kind: SuggestionKind.receipts,
          title: 'Comprovativos com mais de 6 meses',
          reason: 'Do mais velho para o mais novo',
          count: 84,
          bytes: 12000000,
        ),
      const ReviewSuggestion(
        id: 'large_videos',
        kind: SuggestionKind.largeVideos,
        title: 'Vídeos grandes',
        reason: 'Vídeos com mais de 100 MB',
        count: 2,
        bytes: 3 * gb,
        fileIds: ['v1', 'v2'],
      ),
    ],
    totalFiles: 5000,
    totalBytes: 73 * gb,
    whatsappCount: 3410,
    whatsappBytes: 22 * gb,
    publishedAt: analysed ? DateTime(2026, 12, 28, 9, 40) : null,
  ),
  hasMediaAccess: hasMediaAccess,
  limitedAccess: limitedAccess,
  appsBytes: null,
  needsUsageAccess: needsUsageAccess,
  isMeasuringApps: isMeasuringApps,
  isPartial: isPartial,
);

void main() {
  late FakeStorageChannel channel;
  late List<(String, Object?)> opened;

  setUp(() {
    opened = [];
    _FakeController.refreshes = 0;
  });

  Future<void> pumpHome(
    WidgetTester tester, {
    AsyncValue<HomeState>? result,
    ScannerStatus scan = ScannerStatus.idle,
    double textScale = 1,
    double height = 3000,
  }) async {
    channel = FakeStorageChannel()..install();
    tester.view.physicalSize = Size(360, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const HomeScreen()),
        for (final path in [
          '/library',
          '/whatsapp',
          '/receipts',
          '/apps',
          '/settings',
          '/permissions',
        ])
          GoRoute(
            path: path,
            builder: (_, state) {
              opened.add((path, state.extra));
              return Scaffold(body: Text('rota $path'));
            },
          ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          homeControllerProvider.overrideWith(() => _FakeController(result)),
          scanStatusProvider.overrideWith(() => _FakeScanStatus(scan)),
        ],
        child: MaterialApp.router(
          theme: AppTheme.warm(),
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Finder usageRow(String label) => find.bySemanticsLabel(RegExp('^$label, '));

  testWidgets('com pouco espaço diz quanto falta libertar', (tester) async {
    await pumpHome(tester, result: AsyncData(_state()));
    expect(find.text('6 GB'), findsOneWidget);
    expect(
      find.text(
        'Tens 6 GB livres de 128. Liberta 14 GB para ficares à vontade.',
      ),
      findsOneWidget,
    );
    expect(find.text('recomendado: 20 GB livres'), findsOneWidget);
    expect(find.text('Áudio'), findsNothing);
  });

  testWidgets('com folga não pede para apagar nada', (tester) async {
    await pumpHome(
      tester,
      result: AsyncData(
        _state(
          space: const SpaceStatus(totalBytes: 128 * gb, freeBytes: 42 * gb),
        ),
      ),
    );
    expect(
      find.text(
        'Tens 42 GB livres de 128. Há folga, não precisas de apagar nada.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('com menos de 1 GB livre mostra as duas unidades', (
    tester,
  ) async {
    await pumpHome(
      tester,
      result: AsyncData(
        _state(
          space: const SpaceStatus(totalBytes: 128 * gb, freeBytes: 500000000),
        ),
      ),
    );
    expect(
      find.textContaining('Tens 500 MB livres de 128 GB.'),
      findsOneWidget,
    );
  });

  testWidgets('sem leitura do espaço permite tentar de novo e não mostra zero', (
    tester,
  ) async {
    await pumpHome(tester, result: AsyncData(_state(space: null, usage: [])));
    expect(find.text('Não consegui ler o espaço do telefone'), findsOneWidget);
    expect(find.text('0 B'), findsNothing);
    expect(find.text('Para rever'), findsOneWidget);
    await tester.tap(find.text('Tentar de novo'));
    expect(_FakeController.refreshes, 1);
  });

  testWidgets('sem análise convida a analisar em vez de mostrar zeros', (
    tester,
  ) async {
    await pumpHome(
      tester,
      result: AsyncData(_state(usage: [], analysed: false)),
    );
    expect(find.text('6 GB'), findsOneWidget);
    expect(
      find.text('Analisa o telefone para veres o que ocupa espaço'),
      findsOneWidget,
    );
    expect(find.text('0 B'), findsNothing);
  });

  testWidgets('ao regressar à aplicação volta a ler o espaço', (tester) async {
    await pumpHome(tester, result: AsyncData(_state()));
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    expect(_FakeController.refreshes, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(_FakeController.refreshes, 1);
  });

  testWidgets('explica quando o Android recusa abrir as Definições', (
    tester,
  ) async {
    await pumpHome(
      tester,
      result: AsyncData(
        _state(usage: _usageWithoutApps, needsUsageAccess: true),
      ),
    );
    channel.settingsFail = true;
    await tester.tap(find.text('Autorizar'));
    await tester.pump();
    expect(
      find.text('Não consegui abrir as Definições do Android.'),
      findsOneWidget,
    );
  });

  testWidgets('explica quando não consegue pedir a permissão', (tester) async {
    await pumpHome(
      tester,
      result: AsyncData(_state(hasMediaAccess: false)),
    );
    channel.settingsFail = true;
    await tester.runAsync(() async {
      await tester.tap(find.text('Permitir acesso'));
      await pumpEventQueue();
    });
    await tester.pump();
    expect(
      find.text('Não consegui pedir a permissão. Tenta nas Definições.'),
      findsOneWidget,
    );
    expect(find.text('Permitir acesso'), findsOneWidget);
  });

  testWidgets('a primeira leitura mostra que está a carregar', (tester) async {
    await pumpHome(tester);
    expect(find.text('A ler o espaço do telefone…'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(hours: 2));
    tester.takeException();
  });

  testWidgets('um erro geral não mostra texto técnico', (tester) async {
    await pumpHome(
      tester,
      result: const AsyncError('PlatformException(XPTO)', StackTrace.empty),
    );
    expect(find.textContaining('XPTO'), findsNothing);
    await tester.tap(find.text('Tentar de novo'));
    expect(_FakeController.refreshes, 1);
    await tester.tap(find.text('WhatsApp'));
    await tester.pumpAndSettle();
    expect(opened.last.$1, '/whatsapp');
  });

  testWidgets('Vídeos abre os ficheiros que deram o valor, maiores primeiro', (
    tester,
  ) async {
    await pumpHome(tester, result: AsyncData(_state()));
    await tester.tap(usageRow('Vídeos'));
    await tester.pumpAndSettle();
    final (path, extra) = opened.last;
    expect(path, '/library');
    expect(extra, {
      'title': 'Vídeos',
      'fileIds': ['v1', 'v2'],
      'sort': 'largest',
      'showFolders': true,
    });
  });

  testWidgets('a categoria Aplicações abre as aplicações', (tester) async {
    await pumpHome(tester, result: AsyncData(_state()));
    await tester.tap(usageRow('Aplicações'));
    await tester.pumpAndSettle();
    expect(opened.last.$1, '/apps');
  });

  testWidgets('a categoria WhatsApp abre o WhatsApp', (tester) async {
    await pumpHome(tester, result: AsyncData(_state()));
    await tester.tap(usageRow('WhatsApp').last);
    await tester.pumpAndSettle();
    expect(opened.last.$1, '/whatsapp');
  });

  testWidgets('aplicações sem acesso: não medido, com acção para autorizar', (
    tester,
  ) async {
    await pumpHome(
      tester,
      result: AsyncData(
        _state(usage: _usageWithoutApps, needsUsageAccess: true),
      ),
    );
    expect(find.text('não medido'), findsOneWidget);
    expect(find.text('Sistema, aplicações e outros'), findsOneWidget);
    await tester.tap(find.text('Autorizar'));
    await tester.pump();
    expect(channel.calls, contains('openUsageAccessSettings'));
  });

  testWidgets('sem forma de medir não pede uma autorização inútil', (
    tester,
  ) async {
    await pumpHome(
      tester,
      result: AsyncData(_state(usage: _usageWithoutApps)),
    );
    expect(find.text('não medido'), findsOneWidget);
    expect(find.text('Autorizar'), findsNothing);
  });

  testWidgets('enquanto mede as aplicações diz que está a medir', (
    tester,
  ) async {
    await pumpHome(
      tester,
      result: AsyncData(
        _state(usage: _usageWithoutApps, isMeasuringApps: true),
      ),
    );
    expect(find.text('a medir…'), findsOneWidget);
    expect(find.text('não medido'), findsNothing);
  });

  testWidgets('acesso parcial avisa que os valores são parciais', (
    tester,
  ) async {
    await pumpHome(tester, result: AsyncData(_state(isPartial: true)));
    expect(
      find.text('Valores parciais: só contam os ficheiros a que tenho acesso'),
      findsOneWidget,
    );
  });

  testWidgets('sem permissão pede acesso e analisar leva às permissões', (
    tester,
  ) async {
    await pumpHome(
      tester,
      result: AsyncData(
        _state(usage: [], analysed: false, hasMediaAccess: false),
      ),
    );
    expect(find.text('Permite o acesso aos teus ficheiros'), findsOneWidget);
    await tester.tap(find.text('Analisar armazenamento'));
    await tester.pumpAndSettle();
    expect(opened.last.$1, '/permissions');
  });

  testWidgets('com acesso parcial, analisar passa pelas permissões', (
    tester,
  ) async {
    await pumpHome(
      tester,
      result: AsyncData(_state(hasMediaAccess: false, limitedAccess: true)),
    );
    expect(
      find.text('O Android só me deixa ver parte dos ficheiros'),
      findsOneWidget,
    );
    await tester.tap(find.text('Analisar de novo'));
    await tester.pumpAndSettle();
    expect(opened.last.$1, '/permissions');
  });

  testWidgets('sem análise continua a haver caminho para as aplicações', (
    tester,
  ) async {
    await pumpHome(
      tester,
      result: AsyncData(_state(usage: [], analysed: false)),
    );
    await tester.tap(find.text('Aplicações e cache'));
    await tester.pumpAndSettle();
    expect(opened.last.$1, '/apps');
  });

  testWidgets('análise falhada mantém os valores e explica', (tester) async {
    await pumpHome(
      tester,
      result: AsyncData(_state()),
      scan: ScannerStatus.error,
    );
    expect(
      find.text(
        'A análise não terminou. Vês os valores da última análise concluída.',
      ),
      findsOneWidget,
    );
    expect(find.text('Vídeos'), findsOneWidget);
  });

  testWidgets('Para rever não repete o WhatsApp e abre a sugestão', (
    tester,
  ) async {
    await pumpHome(tester, result: AsyncData(_state()));
    expect(find.text('Rever'), findsOneWidget);
    expect(find.text('Vídeos grandes'), findsOneWidget);
    await tester.tap(find.text('Rever'));
    await tester.pumpAndSettle();
    expect(opened.last.$1, '/library');
  });

  testWidgets('os comprovativos antigos abrem o ecrã próprio', (tester) async {
    await pumpHome(tester, result: AsyncData(_state(hasOldReceipts: true)));
    expect(find.text('Comprovativos com mais de 6 meses'), findsOneWidget);
    await tester.tap(find.text('Rever').first);
    await tester.pumpAndSettle();
    expect(opened.last.$1, '/receipts');
  });

  testWidgets('o TalkBack anuncia nome, tamanho e acção num só elemento', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpHome(tester, result: AsyncData(_state()));
    expect(
      find.bySemanticsLabel('Vídeos, 34 GB, abrir ficheiros'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Sistema e outros, 35 GB'), findsOneWidget);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  for (final scan in [ScannerStatus.idle, ScannerStatus.scanning]) {
    testWidgets('360 dp com texto a 200% sem cortes (${scan.name})', (
      tester,
    ) async {
      await pumpHome(
        tester,
        result: AsyncData(
          _state(
            usage: _usageWithoutApps,
            needsUsageAccess: true,
            limitedAccess: true,
          ),
        ),
        scan: scan,
        textScale: 2,
        height: 6000,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Todos os ficheiros'), findsOneWidget);
    });
  }
}
