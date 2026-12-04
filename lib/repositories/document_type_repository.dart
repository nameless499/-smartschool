import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/document_type.dart';

class DocumentTypeRepository {
  final SupabaseClient _supabase = Supabase.instance.client;

  static const String _table = 'document_types';

  // GET ALL DOCUMENT TYPES
  Future<List<DocumentType>> getAllDocumentTypes({bool? activeOnly}) async {
    try {
      var query = _supabase.from(_table).select();

      if (activeOnly == true) {
        query = query.eq('is_active', true);
      }

      final response = await query.order('name', ascending: true);

      return (response as List)
          .map((item) => DocumentType.fromJson(Map<String, dynamic>.from(item)))
          .toList();
    } catch (e) {
      throw Exception('Failed to load document types: $e');
    }
  }

  // GET DOCUMENT TYPE BY ID
  Future<DocumentType?> getDocumentTypeById(String id) async {
    try {
      final response = await _supabase
          .from(_table)
          .select()
          .eq('id', id)
          .maybeSingle();

      if (response == null) {
        return null;
      }

      return DocumentType.fromJson(response);
    } catch (e) {
      throw Exception('Failed to get document type: $e');
    }
  }

  // ADD NEW DOCUMENT TYPE
  Future<DocumentType> addDocumentType(DocumentType documentType) async {
    try {
      final data = documentType.toJson();

      // Let Supabase generate these values.
      data.remove('updated_at');

      final response = await _supabase
          .from(_table)
          .insert(data)
          .select()
          .single();

      return DocumentType.fromJson(response);
    } catch (e) {
      throw Exception('Failed to add document type: $e');
    }
  }

  // UPDATE EXISTING DOCUMENT TYPE
  Future<DocumentType> updateDocumentType(DocumentType documentType) async {
    try {
      final response = await _supabase
          .from(_table)
          .update(documentType.toJson())
          .eq('id', documentType.id)
          .select()
          .single();

      return DocumentType.fromJson(response);
    } catch (e) {
      throw Exception('Failed to update document type: $e');
    }
  }

  // ACTIVATE OR DEACTIVATE DOCUMENT TYPE
  Future<void> toggleDocumentStatus(String id, bool isActive) async {
    try {
      await _supabase
          .from(_table)
          .update({
            'is_active': isActive,
            'updated_at': DateTime.now().toIso8601String(),
          })
          .eq('id', id);
    } catch (e) {
      throw Exception('Failed to update document status: $e');
    }
  }

  // DELETE DOCUMENT TYPE
  // Use only when no existing requests depend on this document.
  Future<void> deleteDocumentType(String id) async {
    try {
      await _supabase.from(_table).delete().eq('id', id);
    } catch (e) {
      throw Exception('Failed to delete document type: $e');
    }
  }
}
