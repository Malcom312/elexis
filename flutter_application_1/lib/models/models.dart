class UserModel {
  int? id;
  String name;
  String email;
  String? imagePath; // local file path
  /// `docente` | `admin` (panel de control en la app).
  String role;

  UserModel({
    this.id,
    required this.name,
    required this.email,
    this.imagePath,
    this.role = 'docente',
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'email': email,
        'imagePath': imagePath,
        'role': role,
      };

  factory UserModel.fromMap(Map<String, dynamic> m) => UserModel(
        id: m['id'],
        name: m['name'],
        email: m['email'],
        imagePath: m['imagePath'],
        role: (m['role'] as String?) ?? 'docente',
      );
}

class CourseModel {
  int? id;
  int userId;
  String name;
  String description;
  /// Documento en `users/{uid}/courses/{firestoreId}` (nube). Si es null, curso solo en SQLite.
  String? firestoreId;

  CourseModel({
    this.id,
    required this.userId,
    required this.name,
    this.description = '',
    this.firestoreId,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'userId': userId,
        'name': name,
        'description': description,
        if (firestoreId != null) 'firestoreId': firestoreId,
      };

  factory CourseModel.fromMap(Map<String, dynamic> m) => CourseModel(
        id: m['id'],
        userId: m['userId'],
        name: m['name'],
        description: m['description'] ?? '',
        firestoreId: m['firestoreId'] as String?,
      );
}

class StudentModel {
  int? id;
  int courseId;
  int userId;
  String name;
  /// Coincide con la columna `apellidos` en MySQL.
  String apellidos;
  int? age;
  String grade;
  /// `femenino` | `masculino` | `no_especificar` | vacío si no se indicó.
  /// También se aceptan valores antiguos `nina` / `nino` / `otro`.
  String gender;
  /// `id` del registro en MySQL (`alumnos`) tras sincronizar con la API.
  int? remoteAlumnoId;
  /// Documento en `.../courses/{courseFs}/students/{firestoreId}`.
  String? firestoreId;
  /// Curso padre en Firestore (si el alumno viene de la nube).
  String? courseFirestoreId;
  /// Clave canónica para compartir diagnósticos entre profesores.
  String? sharedStudentKey;

  StudentModel({
    this.id,
    required this.courseId,
    required this.userId,
    required this.name,
    this.apellidos = '',
    this.age,
    this.grade = '',
    this.gender = '',
    this.remoteAlumnoId,
    this.firestoreId,
    this.courseFirestoreId,
    this.sharedStudentKey,
  });

  String get fullDisplayName {
    final n = name.trim();
    final a = apellidos.trim();
    if (a.isEmpty) return n.isEmpty ? 'Sin nombre' : n;
    return n.isEmpty ? a : '$n $a';
  }

  String get genderLabel {
    switch (gender) {
      case 'femenino':
      case 'nina':
        return 'Femenino';
      case 'masculino':
      case 'nino':
        return 'Masculino';
      case 'no_especificar':
      case 'otro':
        return '';
      default:
        return '';
    }
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'courseId': courseId,
        'userId': userId,
        'name': name,
        'apellidos': apellidos,
        'age': age,
        'grade': grade,
        'gender': gender,
        'remoteAlumnoId': remoteAlumnoId,
        if (firestoreId != null) 'firestoreId': firestoreId,
        if (courseFirestoreId != null) 'courseFirestoreId': courseFirestoreId,
        if (sharedStudentKey != null) 'sharedStudentKey': sharedStudentKey,
      };

  factory StudentModel.fromMap(Map<String, dynamic> m) => StudentModel(
        id: m['id'],
        courseId: m['courseId'],
        userId: m['userId'],
        name: m['name'],
        apellidos: (m['apellidos'] as String?) ?? '',
        age: m['age'],
        grade: m['grade'] ?? '',
        gender: (m['gender'] as String?) ?? '',
        remoteAlumnoId: m['remoteAlumnoId'] as int?,
        firestoreId: m['firestoreId'] as String?,
        courseFirestoreId: m['courseFirestoreId'] as String?,
        sharedStudentKey: m['sharedStudentKey'] as String?,
      );
}

class AnalysisModel {
  int? id;
  int studentId;
  int userId;
  String date;
  String result;
  String? imagePath;
  /// Ruta local de respaldo cuando [imagePath] es una URL de Storage.
  String? fallbackImagePath;

  AnalysisModel({
    this.id,
    required this.studentId,
    required this.userId,
    required this.date,
    required this.result,
    this.imagePath,
    this.fallbackImagePath,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'studentId': studentId,
        'userId': userId,
        'date': date,
        'result': result,
        'imagePath': imagePath,
      };

  factory AnalysisModel.fromMap(Map<String, dynamic> m) => AnalysisModel(
        id: m['id'],
        studentId: m['studentId'],
        userId: m['userId'],
        date: m['date'],
        result: m['result'],
        imagePath: m['imagePath'],
      );
}

