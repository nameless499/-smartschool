import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/document_request.dart';
import '../models/document_type.dart';
import 'requirement_repository.dart';

class DocumentRequestRepository {
  final SupabaseClient _client = Supabase.instance.client;

  static const String paymentBucket = 'payment_receipts';

  // ============================================================
  // STUDENT METHODS
  // ============================================================

  Future<List<DocumentType>> getDocumentTypes() async {
    final response = await _client
        .from('document_types')
        .select()
        .eq('is_active', true)
        .order('category', ascending: true)
        .order('name', ascending: true);

    return response
        .map<DocumentType>((json) => DocumentType.fromJson(json))
        .toList();
  }

  Future<List<DocumentRequest>> getStudentRequests(String studentEmail) async {
    final response = await _client
        .from('document_requests')
        .select()
        .eq('student_email', studentEmail)
        .order('created_at', ascending: false);

    return response
        .map<DocumentRequest>((json) => DocumentRequest.fromJson(json))
        .toList();
  }

  // ============================================================
  // REQUEST TRACKING (SHOPEE-STYLE)
  // ============================================================

  /// Retrieves the actual tracking history for one document request.
  Future<List<Map<String, dynamic>>> getRequestTracking(
    String requestId,
  ) async {
    final response = await _client
        .from('document_request_tracking')
        .select()
        .eq('request_id', requestId)
        .order('created_at', ascending: true);

    return List<Map<String, dynamic>>.from(response);
  }

  /// Listens for new tracking records through Supabase Realtime.
  /// Updates automatically when a new tracking event is inserted.
  Stream<List<Map<String, dynamic>>> streamRequestTracking(String requestId) {
    return _client
        .from('document_request_tracking')
        .stream(primaryKey: ['id'])
        .eq('request_id', requestId)
        .order('created_at', ascending: true);
  }

  Future<List<DocumentRequest>> getStudentReleasedDocuments(
    String studentEmail,
  ) async {
    final response = await _client
        .from('document_requests')
        .select()
        .eq('student_email', studentEmail)
        .not('released_file_path', 'is', null)
        .order('released_at', ascending: false);

    return response
        .map<DocumentRequest>((json) => DocumentRequest.fromJson(json))
        .toList();
  }

  Future<DocumentRequest> createRequest(DocumentRequest request) async {
    final response = await _client
        .from('document_requests')
        .insert(request.toJson())
        .select()
        .single();

    final newRequest = DocumentRequest.fromJson(response);

    if (newRequest.documentTypeId != null) {
      final reqRepo = RequirementRepository();

      await reqRepo.createRequirementsForRequest(
        requestId: newRequest.id,
        documentTypeId: newRequest.documentTypeId!,
      );
    }

    return newRequest;
  }

  // ============================================================
  // PAYMENT RECEIPT UPLOAD
  // ============================================================

  /// Uploads a receipt to the private payment_receipts bucket.
  /// Returns the storage path, not a public URL.
  Future<String> uploadPaymentReceipt({
    required String requestId,
    required XFile receiptFile,
  }) async {
    final originalName = receiptFile.name;

    final safeName = originalName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');

    final timestamp = DateTime.now().microsecondsSinceEpoch;

    final storagePath = '$requestId/${timestamp}_$safeName';

    final bytes = await receiptFile.readAsBytes();

    if (bytes.isEmpty) {
      throw Exception('The selected receipt file is empty.');
    }

    final extension = safeName.split('.').last.toLowerCase();

    const allowedExtensions = ['jpg', 'jpeg', 'png', 'webp', 'pdf'];

    if (!allowedExtensions.contains(extension)) {
      throw Exception(
        'Unsupported receipt format. Upload JPG, PNG, WEBP, or PDF.',
      );
    }

    // Limit receipt size to 5 MB.
    if (bytes.length > 5 * 1024 * 1024) {
      throw Exception('Receipt file must not exceed 5 MB.');
    }

    final contentType = switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'pdf' => 'application/pdf',
      _ => 'application/octet-stream',
    };

    await _client.storage
        .from(paymentBucket)
        .uploadBinary(
          storagePath,
          bytes,
          fileOptions: FileOptions(contentType: contentType, upsert: false),
        );

    return storagePath;
  }

  /// Saves receipt details and marks payment as Pending Verification.
  /// Receipt submission does NOT automatically mark payment as Paid.
  Future<void> submitPaymentReceipt({
    required String requestId,
    required String paymentMethod,
    required String receiptPath,
    required String receiptName,
    String? paymentReference,
  }) async {
    final normalizedMethod = paymentMethod.trim().toLowerCase();

    if (!['gcash', 'maya'].contains(normalizedMethod)) {
      throw Exception('Please select GCash or Maya.');
    }

    final now = DateTime.now().toIso8601String();

    final updates = <String, dynamic>{
      'payment_method': normalizedMethod == 'gcash' ? 'GCash' : 'Maya',
      'payment_receipt_path': receiptPath,
      'payment_receipt_name': receiptName,
      'payment_submitted_at': now,
      'payment_status': 'Pending Verification',
      'updated_at': now,
    };

    if (paymentReference != null && paymentReference.trim().isNotEmpty) {
      updates['payment_reference'] = paymentReference.trim();
    }

    final response = await _client
        .from('document_requests')
        .update(updates)
        .eq('id', requestId)
        .select();

    if (response.isEmpty) {
      throw Exception(
        'Unable to submit receipt. Check your request permissions.',
      );
    }
  }

  /// Uploads receipt and saves payment details.
  /// Removes the uploaded file if the database update fails.
  Future<void> uploadAndSubmitPayment({
    required String requestId,
    required String paymentMethod,
    required XFile receiptFile,
    String? paymentReference,
  }) async {
    String? uploadedPath;

    try {
      uploadedPath = await uploadPaymentReceipt(
        requestId: requestId,
        receiptFile: receiptFile,
      );

      await submitPaymentReceipt(
        requestId: requestId,
        paymentMethod: paymentMethod,
        receiptPath: uploadedPath,
        receiptName: receiptFile.name,
        paymentReference: paymentReference,
      );
    } catch (e) {
      if (uploadedPath != null) {
        try {
          await _client.storage.from(paymentBucket).remove([uploadedPath]);
        } catch (_) {
          // Preserve the original error.
        }
      }

      rethrow;
    }
  }

  /// Creates a temporary signed URL for an authorized receipt viewer.
  Future<String> getPaymentReceiptUrl(String receiptPath) async {
    return await _client.storage
        .from(paymentBucket)
        .createSignedUrl(receiptPath, 300);
  }

  // ============================================================
  // REGISTRAR METHODS
  // ============================================================

  Future<List<DocumentRequest>> getAllRequests({String? status}) async {
    var query = _client.from('document_requests').select();

    if (status != null && status != 'All') {
      query = query.eq('status', status);
    }

    final response = await query.order('created_at', ascending: false);

    return response
        .map<DocumentRequest>((json) => DocumentRequest.fromJson(json))
        .toList();
  }

  Future<DocumentRequest?> getRequestById(String requestId) async {
    final response = await _client
        .from('document_requests')
        .select()
        .eq('id', requestId)
        .maybeSingle();

    if (response == null) return null;

    return DocumentRequest.fromJson(response);
  }

  Future<void> updateRequestStatus(String requestId, String status) async {
    final now = DateTime.now().toIso8601String();

    final updates = <String, dynamic>{'status': status, 'updated_at': now};

    if (status == 'Processing') {
      updates['processed_at'] = now;
    }

    if (status == 'Completed') {
      updates['released_at'] = now;
    }

    final response = await _client
        .from('document_requests')
        .update(updates)
        .eq('id', requestId)
        .select();

    if (response.isEmpty) {
      throw Exception('Update blocked by Supabase. Please check RLS policies.');
    }
  }

  // ============================================================
  // PAYMENT VERIFICATION
  // ============================================================

  /// Existing method retained for compatibility with older screens.
  Future<void> verifyPayment(
    String requestId, {
    required bool paid,
    String? reference,
  }) async {
    final updates = <String, dynamic>{
      'payment_status': paid ? 'Paid' : 'Unpaid',
      'updated_at': DateTime.now().toIso8601String(),
    };

    if (reference != null) {
      updates['payment_reference'] = reference;
    }

    final response = await _client
        .from('document_requests')
        .update(updates)
        .eq('id', requestId)
        .select();

    if (response.isEmpty) {
      throw Exception(
        'Payment update blocked by Supabase. Please check RLS policies.',
      );
    }
  }

  /// Registrar approves or rejects a submitted payment.
  Future<void> reviewPayment(
    String requestId, {
    required bool approved,
    String? reference,
  }) async {
    final updates = <String, dynamic>{
      'payment_status': approved ? 'Paid' : 'Rejected',
      'updated_at': DateTime.now().toIso8601String(),
    };

    if (reference != null && reference.trim().isNotEmpty) {
      updates['payment_reference'] = reference.trim();
    }

    final response = await _client
        .from('document_requests')
        .update(updates)
        .eq('id', requestId)
        .select();

    if (response.isEmpty) {
      throw Exception(
        'Payment verification failed. Check registrar permissions and RLS policies.',
      );
    }
  }

  Future<void> updateNotes(String requestId, String notes) async {
    await _client
        .from('document_requests')
        .update({
          'notes': notes,
          'updated_at': DateTime.now().toIso8601String(),
        })
        .eq('id', requestId);
  }

  // ============================================================
  // RELEASED FILE METHODS (E-COPY)
  // ============================================================

  Future<void> attachReleasedFile({
    required String requestId,
    required String filePath,
    required String fileName,
    required int fileSize,
    String? notes,
  }) async {
    await _client
        .from('document_requests')
        .update({
          'released_file_path': filePath,
          'released_file_name': fileName,
          'released_file_size': fileSize,
          'released_notes': notes,
          'status': 'Completed',
          'released_at': DateTime.now().toIso8601String(),
          'updated_at': DateTime.now().toIso8601String(),
        })
        .eq('id', requestId);
  }

  Future<void> removeReleasedFile(String requestId) async {
    await _client
        .from('document_requests')
        .update({
          'released_file_path': null,
          'released_file_name': null,
          'released_file_size': null,
          'released_notes': null,
          'updated_at': DateTime.now().toIso8601String(),
        })
        .eq('id', requestId);
  }

  // ============================================================
  // UTILITY
  // ============================================================

  static String generateRequestNumber() {
    final now = DateTime.now();

    final prefix = 'REQ-${now.year}${now.month.toString().padLeft(2, '0')}';

    final random = DateTime.now().millisecondsSinceEpoch.toString().substring(
      9,
      13,
    );

    return '$prefix-$random';
  }
}
