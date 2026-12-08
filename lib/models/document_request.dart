class DocumentRequest {
  final String id;
  final String requestNumber;
  final String? studentId;
  final String studentName;
  final String? studentEmail;
  final String? documentTypeId;
  final String documentName;
  final int quantity;
  final double unitPrice;
  final double totalAmount;
  final String? purpose;
  final String status;
  final String paymentStatus;
  final String? paymentReference;

  // Payment receipt information
  final String? paymentMethod;
  final String? paymentReceiptPath;
  final String? paymentReceiptName;
  final DateTime? paymentSubmittedAt;

  final String? processedBy;
  final DateTime? processedAt;
  final DateTime? releasedAt;
  final String? verificationCode;
  final String? qrCode;
  final String? notes;
  final String? releasedFilePath;
  final String? releasedFileName;
  final int? releasedFileSize;
  final String? releasedNotes;

  final bool requirementsPassed;
  final DateTime? requirementsSubmittedAt;
  final List<String> requirementFiles;

  final DateTime createdAt;
  final DateTime updatedAt;

  /// The student's type when the request was filed: 'Student' (current),
  /// 'Inactive', 'Alumni' or 'Former'. Set by the database.
  final String? studentCategory;

  DocumentRequest({
    required this.id,
    required this.requestNumber,
    this.studentId,
    this.studentCategory,
    required this.studentName,
    this.studentEmail,
    this.documentTypeId,
    required this.documentName,
    required this.quantity,
    required this.unitPrice,
    required this.totalAmount,
    this.purpose,
    required this.status,
    required this.paymentStatus,
    this.paymentReference,
    this.paymentMethod,
    this.paymentReceiptPath,
    this.paymentReceiptName,
    this.paymentSubmittedAt,
    this.processedBy,
    this.processedAt,
    this.releasedAt,
    this.verificationCode,
    this.qrCode,
    this.notes,
    this.releasedFilePath,
    this.releasedFileName,
    this.releasedFileSize,
    this.releasedNotes,
    this.requirementsPassed = false,
    this.requirementsSubmittedAt,
    this.requirementFiles = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  static DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    return DateTime.tryParse(value.toString());
  }

  static List<String> _parseRequirementFiles(dynamic value) {
    if (value == null || value is! List) {
      return [];
    }

    return value
        .where((item) => item != null)
        .map((item) => item.toString())
        .toList();
  }

  factory DocumentRequest.fromJson(Map<String, dynamic> json) {
    return DocumentRequest(
      id: json['id']?.toString() ?? '',
      requestNumber: json['request_number']?.toString() ?? '',
      studentId: json['student_id']?.toString(),
      studentCategory: json['student_category']?.toString(),
      studentName: json['student_name']?.toString() ?? '',
      studentEmail: json['student_email']?.toString(),
      documentTypeId: json['document_type_id']?.toString(),
      documentName: json['document_name']?.toString() ?? '',
      quantity: (json['quantity'] as num?)?.toInt() ?? 1,
      unitPrice: (json['unit_price'] as num?)?.toDouble() ?? 0.0,
      totalAmount: (json['total_amount'] as num?)?.toDouble() ?? 0.0,
      purpose: json['purpose']?.toString(),
      status: json['status']?.toString() ?? 'Pending',
      paymentStatus: json['payment_status']?.toString() ?? 'Unpaid',
      paymentReference: json['payment_reference']?.toString(),

      paymentMethod: json['payment_method']?.toString(),
      paymentReceiptPath: json['payment_receipt_path']?.toString(),
      paymentReceiptName: json['payment_receipt_name']?.toString(),
      paymentSubmittedAt: _parseDate(json['payment_submitted_at']),

      processedBy: json['processed_by']?.toString(),
      processedAt: _parseDate(json['processed_at']),
      releasedAt: _parseDate(json['released_at']),
      verificationCode: json['verification_code']?.toString(),
      qrCode: json['qr_code']?.toString(),
      notes: json['notes']?.toString(),
      releasedFilePath: json['released_file_path']?.toString(),
      releasedFileName: json['released_file_name']?.toString(),
      releasedFileSize: (json['released_file_size'] as num?)?.toInt(),
      releasedNotes: json['released_notes']?.toString(),

      requirementsPassed: json['requirements_passed'] as bool? ?? false,
      requirementsSubmittedAt: _parseDate(json['requirements_submitted_at']),
      requirementFiles: _parseRequirementFiles(json['requirement_files']),

      createdAt: _parseDate(json['created_at']) ?? DateTime.now(),
      updatedAt: _parseDate(json['updated_at']) ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'request_number': requestNumber,
      'student_id': studentId,
      'student_name': studentName,
      'student_email': studentEmail,
      'document_type_id': documentTypeId,
      'document_name': documentName,
      'quantity': quantity,
      'unit_price': unitPrice,
      'total_amount': totalAmount,
      'purpose': purpose,
      'status': status,
      'payment_status': paymentStatus,
      'payment_reference': paymentReference,

      'payment_method': paymentMethod,
      'payment_receipt_path': paymentReceiptPath,
      'payment_receipt_name': paymentReceiptName,
      'payment_submitted_at': paymentSubmittedAt?.toIso8601String(),

      'requirements_passed': requirementsPassed,
      'requirements_submitted_at': requirementsSubmittedAt?.toIso8601String(),
      'requirement_files': requirementFiles,
      'updated_at': DateTime.now().toIso8601String(),
    };
  }

  bool get isPaid => paymentStatus.toLowerCase() == 'paid';

  bool get isCompleted => status.toLowerCase() == 'completed';

  bool get isPending => status.toLowerCase() == 'pending';

  bool get isProcessing => status.toLowerCase() == 'processing';

  bool get hasReleasedFile =>
      releasedFilePath != null && releasedFilePath!.isNotEmpty;

  bool get hasRequirements => requirementFiles.isNotEmpty;

  bool get hasPaymentReceipt =>
      paymentReceiptPath != null && paymentReceiptPath!.isNotEmpty;

  bool get isPaymentPending =>
      paymentStatus.toLowerCase() == 'pending verification';

  int get requirementCount => requirementFiles.length;
}
