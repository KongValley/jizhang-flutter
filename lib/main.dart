import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/file_storage.dart';
import 'core/store.dart';
import 'core/turso_env.dart';
import 'core/turso_sync.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }
  final adapter = await FileStorageAdapter.create();
  final store = AppStore(adapter: adapter);
  final envConfig = await TursoEnvLoader.load();
  final syncService = TursoSyncService(
    store: store,
    adapter: adapter,
    envConfig: envConfig,
  );
  runApp(JizhangApp(store: store, syncService: syncService));
}
