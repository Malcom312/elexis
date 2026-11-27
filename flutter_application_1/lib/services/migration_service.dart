import 'elexis_cloud_repository.dart';

class MigrationService {
  MigrationService._();

  /// Copia datos locales (SQLite) a Firestore la primera vez que aplica.
  static Future<void> migrateLocalToServerIfNeeded({
    required int localUserId,
  }) async {
    await ElexisCloudRepository.migrateSqliteToFirestoreIfNeeded(
      localUserId: localUserId,
    );
  }
}
