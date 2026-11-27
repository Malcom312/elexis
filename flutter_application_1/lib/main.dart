import 'package:flutter/material.dart';

import 'app/bootstrap.dart';
import 'db/sqflite_ffi_init.dart'
    if (dart.library.html) 'db/sqflite_ffi_init_stub.dart'
    as sqflite_desktop;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  sqflite_desktop.initSqfliteFfiIfNeeded();
  runApp(BootstrapApp(bootstrapFuture: initializeApp()));
}
