/// Interface do repositório de operações de limpeza.
library livre.domain.repositories.cleanup;

import '../entities/cleanup.dart';

abstract class CleanupRepository {
  Future<CleanupReport> executePlan(CleanupPlan plan);
  Future<CleanupReport?> getReport(String id);
  Future<List<CleanupReport>> listReports({int? limit, int? offset});
  Future<void> clearLocalHistory();
}
