import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';

class StorageService {
  final SupabaseClient _client = Supabase.instance.client;

  // ============================================================
  // REQUIREMENTS
  // ============================================================
  Future<String> uploadRequirement({
    required String requestId,
    required String requirementId,
    required String fileName,
    required List<int> bytes,
  }) async {
    final safeName = fileName.replaceAll(RegExp(r'[^\w\.\-]'), '_');
    final path = '$requestId/$requirementId-$safeName';

    final Uint8List data = bytes is Uint8List
        ? bytes
        : Uint8List.fromList(bytes);

    await _client.storage
        .from('requirements')
        .uploadBinary(path, data, fileOptions: const FileOptions(upsert: true));
    return path;
  }

  Future<List<int>> downloadRequirement(String path) async {
    return await _client.storage.from('requirements').download(path);
  }

  Future<String> getRequirementSignedUrl(String path) async {
    return _client.storage.from('requirements').createSignedUrl(path, 3600);
  }

  // ============================================================
  // RELEASED DOCUMENTS (E-COPY)
  // ============================================================
  /// Uploads the Registrar's original (a PDF or a photo) for the
  /// release-document function, which stamps it and releases the result.
  /// Returns the path to pass to it.
  Future<String> uploadReleaseOriginal({
    required String requestId,
    required String fileName,
    required Uint8List bytes,
    required String contentType,
  }) async {
    final safeName = fileName.replaceAll(RegExp(r'[^\w\.\-]'), '_');
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final path = 'incoming/$requestId/$timestamp-$safeName';
    await _client.storage
        .from('released_documents')
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: contentType, upsert: true),
        );
    return path;
  }

  Future<List<int>> downloadReleasedDocument(String path) async {
    return await _client.storage.from('released_documents').download(path);
  }

  /// Returns a signed URL for the released document, valid for an hour.
  /// Opened in a browser, it downloads the file under its original name
  /// (the upload timestamp prefix is dropped).
  Future<String> getReleasedDocumentSignedUrl(String path) async {
    final fileName = path.split('/').last.replaceFirst(RegExp(r'^\d+-'), '');
    return _client.storage
        .from('released_documents')
        .createSignedUrl(
          path,
          3600,
          download: DownloadBehavior.named(fileName),
        );
  }

  Future<void> deleteReleasedDocument(String path) async {
    await _client.storage.from('released_documents').remove([path]);
  }
}
