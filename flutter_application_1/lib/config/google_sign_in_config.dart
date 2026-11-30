/// Web client ID de Firebase (p. ej. `123-abc.apps.googleusercontent.com`).
/// Compilar con:
/// `flutter run --dart-define=GOOGLE_WEB_CLIENT_ID=tu-id.apps.googleusercontent.com`
const String kGoogleWebClientId = String.fromEnvironment(
  'GOOGLE_WEB_CLIENT_ID',
  defaultValue: '',
);

/// Huella SHA-1 del keystore de depuración. No se guarda en el repositorio.
/// Se obtiene en este equipo con:
/// `keytool -list -v -keystore %USERPROFILE%\.android\debug.keystore -alias androiddebugkey -storepass android -keypass android`
const String kAndroidDebugSha1ForFirebase = '';
