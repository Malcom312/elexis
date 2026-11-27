/// Web client ID de Firebase (p. ej. `123-abc.apps.googleusercontent.com`).
/// Compilar con:
/// `flutter run --dart-define=GOOGLE_WEB_CLIENT_ID=tu-id.apps.googleusercontent.com`
const String kGoogleWebClientId = String.fromEnvironment(
  'GOOGLE_WEB_CLIENT_ID',
  defaultValue:
      '691512448951-5ba70ep6v5246sgp2q0bch571l75vau5.apps.googleusercontent.com',
);

/// SHA-1 del keystore de depuración (esta PC). Firebase → Configuración del proyecto → tu app Android → Añadir huella.
/// Regenerar con: `keytool -list -v -keystore %USERPROFILE%\.android\debug.keystore -alias androiddebugkey -storepass android -keypass android`
const String kAndroidDebugSha1ForFirebase =
    'D8:32:C0:00:76:2F:CE:EF:B1:75:35:EF:6F:80:D2:4B:53:E6:67:60';
