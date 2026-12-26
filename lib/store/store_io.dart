import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<File> _file(String name) async => File('${(await getApplicationSupportDirectory()).path}/$name.json');

Future<String?> readCache(String name) async {
  final f = await _file(name);
  return f.existsSync() ? f.readAsString() : null;
}

Future<void> writeCache(String name, String data) async => (await _file(name)).writeAsString(data);
