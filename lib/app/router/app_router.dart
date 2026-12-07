import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/scanner/poc_screen.dart';
import '../../features/scanner/scanner_screen.dart';
import '../../features/onboarding/permissions_screen.dart';
import '../../features/dashboard/dashboard_screen.dart';
import '../../features/explorer/explorer_screen.dart';
import '../../features/duplicates/duplicates_screen.dart';
import '../../features/large_files/large_files_screen.dart';
import '../../features/whatsapp/whatsapp_screen.dart';
import '../../features/whatsapp/whatsapp_image_review_screen.dart';
import '../../features/whatsapp/whatsapp_media_service.dart';
import '../../features/ocr/classification_screen.dart';
import '../../features/apps/apps_screen.dart';
import '../../features/cleanup/review_queue_screen.dart';
import '../../features/cleanup/cleanup_report_screen.dart';

/// Definição das rotas da aplicação Espaceiro.
///
/// Fluxo principal:
/// Onboarding -> Permissões -> Dashboard -> Análise -> Resultados -> Categoria
/// -> Pré-visualização/Seleção -> Revisão -> Confirmação do sistema -> Relatório.
///
/// Vias laterais: WhatsApp, Duplicados, Aplicações e cache,
/// Classificação inteligente, Definições/Privacidade.
final GoRouter livreRouter = GoRouter(
  initialLocation: '/dashboard',
  routes: [
    // PoC (temporário, para validação técnica)
    GoRoute(path: '/poc', builder: (context, state) => const PocScreen()),

    // Fluxo principal
    GoRoute(path: '/', builder: (context, state) => const DashboardScreen()),
    GoRoute(
      path: '/dashboard',
      builder: (context, state) => const DashboardScreen(),
    ),
    GoRoute(
      path: '/onboarding',
      builder: (context, state) => const _PlaceholderScreen('Boas-vindas'),
    ),
    GoRoute(
      path: '/permissions',
      builder: (context, state) => const PermissionsScreen(),
    ),
    GoRoute(path: '/scan', builder: (context, state) => const ScannerScreen()),
    GoRoute(
      path: '/results',
      builder: (context, state) => const DashboardScreen(),
    ),
    GoRoute(
      path: '/results/largeFiles',
      builder: (context, state) => const LargeFilesScreen(),
    ),
    GoRoute(
      path: '/results/:category',
      builder: (context, state) =>
          ExplorerScreen(category: state.pathParameters['category'] ?? 'other'),
    ),
    GoRoute(
      path: '/whatsapp',
      builder: (context, state) => const WhatsappScreen(),
    ),
    GoRoute(
      path: '/whatsapp/review-images',
      builder: (context, state) {
        final args = state.extra is Map ? state.extra as Map : const {};
        final filterName = args['filter'] as String? ?? 'images';
        final filter = WhatsappMediaFilter.values.firstWhere(
          (value) => value.name == filterName,
          orElse: () => WhatsappMediaFilter.images,
        );
        return WhatsappImageReviewScreen(
          treeUri: args['treeUri'] as String?,
          filter: filter,
          folderPath: args['folderPath'] as String?,
        );
      },
    ),
    GoRoute(
      path: '/duplicates',
      builder: (context, state) => const DuplicatesScreen(),
    ),
    GoRoute(
      path: '/large-files',
      builder: (context, state) => const LargeFilesScreen(),
    ),
    GoRoute(path: '/apps', builder: (context, state) => const AppsScreen()),
    GoRoute(
      path: '/review',
      builder: (context, state) => const ReviewQueueScreen(),
    ),
    GoRoute(
      path: '/cleanup-report',
      builder: (context, state) => const CleanupReportScreen(),
    ),
    GoRoute(
      path: '/classification',
      builder: (context, state) => const ClassificationScreen(),
    ),
    GoRoute(
      path: '/review',
      builder: (context, state) => const _PlaceholderScreen('Revisão'),
    ),
    GoRoute(
      path: '/cleanup-report',
      builder: (context, state) => const _PlaceholderScreen('Relatório'),
    ),
    GoRoute(
      path: '/settings',
      builder: (context, state) => const _PlaceholderScreen('Definições'),
    ),
  ],
);

class _PlaceholderScreen extends StatelessWidget {
  final String title;
  const _PlaceholderScreen(this.title);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(child: Text('$title — em implementação.')),
    );
  }
}
