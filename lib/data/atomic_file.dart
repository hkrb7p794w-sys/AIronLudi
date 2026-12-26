import 'dart:io';

/// Schreibt eine Datei ganz oder gar nicht: erst daneben, dann umbenennen. Bricht die App mittendrin ab (Akku leer, vom
/// System beendet), bleibt der alte Stand lesbar.
extension AtomicFile on File {
  Future<void> replaceString(String text) => _replace((temporary) => temporary.writeAsString(text, flush: true));

  Future<void> replaceBytes(List<int> bytes) => _replace((temporary) => temporary.writeAsBytes(bytes, flush: true));

  Future<void> _replace(Future<File> Function(File temporary) write) async {
    await parent.create(recursive: true);
    final temporary = await write(File('$path.tmp'));
    await temporary.rename(path);
  }
}
