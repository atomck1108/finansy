import 'dart:io';

/// Удаляет временную папку теста. Хранилище может в этот миг дописывать файл:
/// macOS тогда отказывается удалять папку, поэтому пробуем ещё раз.
void removeTemp(Directory dir) {
  for (var i = 0; dir.existsSync(); i++) {
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      if (i == 40) rethrow;
      sleep(const Duration(milliseconds: 50));
    }
  }
}
