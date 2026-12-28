import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/scanner/poc_screen.dart';
import '../../features/scanner/scanner_screen.dart';
import '../../features/onboarding/permissions_screen.dart';
import '../../features/home/home_screen.dart';
import '../../features/library/library_screen.dart';
import '../../features/explorer/explorer_screen.dart';
import '../../features/duplicates/duplicates_screen.dart';
import '../../features/large_files/large_files_screen.dart';
import '../../features/whatsapp/whatsapp_screen.dart';
import '../../features/whatsapp/whatsapp_image_review_screen.dart';
import '../../features/whatsapp/whatsapp_media_service.dart';
import '../../features/ocr/classification_screen.dart';
import '../../features/apps/apps_screen.dart';
import '../../features/review/context_review_screen.dart';
import '../../features/cleanup/media_cleanup_builder.dart';
import '../../features/cleanup/media_cleanup_screen.dart';
import '../../features/cleanup/review_queue_screen.dart';
import '../../features/cleanup/cleanup_report_screen.dart';

Map<String, dynamic>? _extraMap(Object? extra) =>
    extra is Map ? Map<String, dynamic>.from(extra) : null;

/// Definição das rotas da aplicação Espaceiro.
///
/// Fluxo principal:
/// Início -> Análise -> Para rever -> Biblioteca -> Revisão contextual
/// -> Confirmação do sistema -> Relatório.
///
/// Vias laterais: WhatsApp, Duplicados, Aplicações e cache,
/// Classificação inteligente, Definições/Privacidade.
final GoRouter livreRouter = GoRouter(
  initialLocation: '/',
  routes: [
    // PoC (temporário, para validação técnica)
    GoRoute(path: '/poc', builder: (context, state) => const PocScreen()),

    // Início
    GoRoute(path: '/', builder: (context, state) => const HomeScreen()),
    GoRoute(path: '/dashboard', builder: (context, state) => const HomeScreen()),
    GoRoute(
      path: '/onboarding',
      builder: (context, state) => const _PlaceholderScreen('Boas-vindas'),
    ),
    GoRoute(
      path: '/permissions',
      builder: (context, state) => const PermissionsScreen(),
    ),
    GoRoute(path: '/scan', builder: (context, state) => const ScannerScreen()),

    // Biblioteca e revisão contextual
    GoRoute(
      path: '/results',
      builder: (context, state) => const HomeScreen(),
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
      path: '/library',
      builder: (context, state) =>
          LibraryScreen(arguments: _extraMap(state.extra)),
    ),
    GoRoute(
      path: '/review/context',
      builder: (context, state) =>
          ContextReviewScreen(arguments: _extraMap(state.extra)),
    ),

    // WhatsApp
    GoRoute(
      path: '/whatsapp',
      builder: (context, state) =>
          const MediaCleanupScreen(scope: CleanupScope.whatsapp),
    ),
    GoRoute(
      path: '/receipts',
      builder: (context, state) =>
          const MediaCleanupScreen(scope: CleanupScope.allReceipts),
    ),
    GoRoute(
      path: '/whatsapp/folders',
      builder: (context, state) => const WhatsappScreen(),
    ),
    GoRoute(
      path: '/whatsapp/review-images',
      builder: (context, state) {
        final args = _extraMap(state.extra) ?? const {};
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

    // Vias laterais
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
      builder: (context, state) {
        final args = _extraMap(state.extra) ?? const {};
        return ClassificationScreen(
          initialUri: args['uri'] as String?,
          fileId: args['fileId'] as String?,
        );
      },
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
