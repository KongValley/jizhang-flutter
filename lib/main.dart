import 'package:flutter/material.dart';

import 'app.dart';
import 'core/file_storage.dart';
import 'core/store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final adapter = await FileStorageAdapter.create();
  final store = AppStore(adapter: adapter);
  runApp(JizhangApp(store: store));
}
