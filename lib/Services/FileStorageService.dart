import 'dart:io';
import 'package:path_provider/path_provider.dart';

class FileStorageService {
  static Future<String> get _localPath async {
    final directory = await getApplicationDocumentsDirectory();
    return directory.path;
  }

  static Future<File> _getLocalFile(String filename) async {
    final path = await _localPath;
    return File('$path/$filename');
  }

  /// Writes string content to a file.
  /// Overwrites if exists.
  /// Returns the file.
  static Future<File> write(String filename, String content) async {
    final file = await _getLocalFile(filename);
    return file.writeAsString(content);
  }

  /// Reads string content from a file.
  /// Returns null if file does not exist.
  static Future<String?> read(String filename) async {
    try {
      final file = await _getLocalFile(filename);
      if (await file.exists()) {
        return await file.readAsString();
      }
      return null;
    } catch (e) {
      print("FileStorage Read Error ($filename): $e");
      return null;
    }
  }

  /// Deletes a file.
  static Future<void> delete(String filename) async {
    try {
      final file = await _getLocalFile(filename);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      print("FileStorage Delete Error ($filename): $e");
    }
  }
}
