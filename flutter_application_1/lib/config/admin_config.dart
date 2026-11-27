import '../models/models.dart';

/// Quién puede ver el panel **Admin** en la app.
class AdminConfig {
  AdminConfig._();

  /// Añade aquí correos en minúsculas (mismo correo que en la cuenta local de la app).
  /// También puedes poner `role = admin` en SQLite (tabla `users`) para ese usuario.
  static const Set<String> adminEmailsLowercase = {
    'admin@elexis.local',
    'amgellopes420@gmail.com',
  };

  static bool isAdminUser(UserModel u) {
    if (u.role == 'admin') return true;
    return adminEmailsLowercase.contains(u.email.trim().toLowerCase());
  }
}
