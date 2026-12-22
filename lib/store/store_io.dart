import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/catalog.json');

Future<String?> readCatalog() async {
  final f = await _file();
  return f.existsSync() ? f.readAsString() : null;
}

Future<void> writeCatalog(String data) async => (await _file()).writeAsString(data);
