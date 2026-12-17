import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../providers/auth_provider.dart';
import '../../repositories/document_request_repository.dart';
import '../../models/document_request.dart';
import '../../models/document_type.dart';
import '../../routes/app_routes.dart';
import '../../widgets/app_alerts.dart';
import '../../widgets/qr_viewer.dart';

/// How the payment window was closed.
enum _PaymentOutcome { cancelled, payLater, paid }

class DocumentRequestScreen extends StatefulWidget {
  const DocumentRequestScreen({super.key});

  @override
  State<DocumentRequestScreen> createState() => _DocumentRequestScreenState();
}

class _DocumentRequestScreenState extends State<DocumentRequestScreen> {
  final DocumentRequestRepository _repository = DocumentRequestRepository();

  final ImagePicker _imagePicker = ImagePicker();

  List<DocumentType> _documentTypes = [];

  bool _isLoading = true;
  String? _error;

  DocumentType? _selectedType;

  // 'Student' or 'Alumni'; null when no student record is linked.
  String? _studentCategory;

  final TextEditingController _quantityController = TextEditingController(
    text: '1',
  );

  final TextEditingController _purposeController = TextEditingController();

  static const Color _brandGreen = Color(0xFF006633);
  static const Color _brandGreenDark = Color(0xFF004D26);
  static const Color _background = Color(0xFFF3F7F5);

  // ============================================================
  // INITIALIZATION
  // ============================================================

  @override
  void initState() {
    super.initState();
    _loadDocumentTypes();
  }

  @override
  void dispose() {
    _quantityController.dispose();
    _purposeController.dispose();
    super.dispose();
  }

  Future<void> _loadDocumentTypes() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final authProvider = context.read<AuthProvider>();

      // Make sure we know whether this is a current student or alumni.
      if (authProvider.studentStatus == null) {
        await authProvider.refreshStudentStatus();
      }

      final allTypes = await _repository.getDocumentTypes();

      if (!mounted) return;

      // Alumni-only documents are hidden from current students and
      // student-only documents from alumni. The database enforces this too.
      final category = authProvider.studentCategory;
      final types = allTypes
          .where((type) => type.isAvailableFor(category))
          .toList();

      setState(() {
        _studentCategory = category;
        _documentTypes = types;
        _isLoading = false;

        if (types.isNotEmpty && _selectedType == null) {
          _selectedType = DocumentType.grouped(types).first.value.first;
        }
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _error = 'Failed to load document types: $e';
        _isLoading = false;
      });
    }
  }

  // ============================================================
  // SUBMIT REQUEST
  // ============================================================

  Future<void> _submitRequest() async {
    final profile = context.read<AuthProvider>().profile;

    if (profile == null) {
      _showMessage('Please log in again.', isError: true);
      return;
    }

    if (_selectedType == null) {
      _showMessage('Please select a document type.', isError: true);
      return;
    }

    final quantity = int.tryParse(_quantityController.text);

    if (quantity == null || quantity < 1) {
      _showMessage('Please enter a valid quantity.', isError: true);
      return;
    }

    // Validate required purpose.
    final purpose = _purposeController.text.trim();

    if (purpose.isEmpty) {
      _showMessage(
        'Purpose is required. Please enter a valid purpose.',
        isError: true,
      );
      return;
    }

    if (purpose.length < 5 || !RegExp(r'[a-zA-Z]').hasMatch(purpose)) {
      _showMessage(
        'Please enter a meaningful purpose with at least 5 characters.',
        isError: true,
      );
      return;
    }

    if (purpose.length > 200) {
      _showMessage('Purpose must not exceed 200 characters.', isError: true);
      return;
    }

    final totalAmount = _selectedType!.priceFor(quantity);

    final requestNumber = DocumentRequestRepository.generateRequestNumber();

    final request = DocumentRequest(
      id: '',
      requestNumber: requestNumber,
      studentId: profile.studentId,
      studentName: profile.fullName,
      studentEmail: profile.email,
      documentTypeId: _selectedType!.id,
      documentName: _selectedType!.name,
      quantity: quantity,
      unitPrice: _selectedType!.basePrice,
      totalAmount: totalAmount,
      purpose: purpose,
      status: 'Pending',
      paymentStatus: 'Unpaid',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    // Nothing is saved yet. The request is created only when the student
    // taps Pay Later or submits a receipt; closing the payment window (X)
    // leaves no request behind and returns to this form.
    final outcome = await _showPaymentDialog(request: request);

    if (!mounted) return;

    switch (outcome) {
      case _PaymentOutcome.paid:
        await showAppAlert(
          context,
          title: 'Request submitted',
          message:
              'Your payment receipt was submitted. The Registrar will '
              'verify it.',
          kind: AlertKind.success,
        );
      case _PaymentOutcome.payLater:
        await showAppAlert(
          context,
          title: 'Request saved',
          message:
              'Your request is saved as Pending. You can pay later from '
              'My Requests.',
          kind: AlertKind.success,
        );
      case _PaymentOutcome.cancelled || null:
        showQuickToast(context, 'Request not submitted.');
        return;
    }

    if (mounted) context.go(AppRoutes.requestStatus);
  }

  String _saveErrorText(Object e) {
    // The database refuses documents that are not for this student's
    // category (current student vs alumni) with a readable message.
    return e is PostgrestException
        ? e.message
        : 'Could not save your request. Please try again.';
  }

  // ============================================================
  // PAYMENT DIALOG
  // ============================================================

  Future<_PaymentOutcome?> _showPaymentDialog({
    required DocumentRequest request,
  }) async {
    String selectedMethod = 'GCash';
    XFile? receiptFile;
    String paymentReference = '';
    bool uploading = false;
    String? errorText;

    // Set once the request is in the database (Pay Later or Submit).
    DocumentRequest? saved;

    Future<DocumentRequest> ensureSaved() async {
      return saved ??= await _repository.createRequest(request);
    }

    return showDialog<_PaymentOutcome>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return Dialog(
              backgroundColor: Colors.white,
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 24,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 440,
                  maxHeight: 720,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: _brandGreen.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(
                              Icons.account_balance_wallet_rounded,
                              color: _brandGreen,
                              size: 25,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Complete Payment',
                                  style: GoogleFonts.poppins(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18,
                                    color: _brandGreenDark,
                                  ),
                                ),
                                Text(
                                  'SmartSchool Payment',
                                  style: GoogleFonts.poppins(
                                    color: Colors.grey.shade600,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Close',
                            // Closing does not save the request, unless it
                            // was already saved by a failed receipt upload.
                            onPressed: uploading
                                ? null
                                : () => Navigator.pop(
                                    dialogContext,
                                    saved == null
                                        ? _PaymentOutcome.cancelled
                                        : _PaymentOutcome.payLater,
                                  ),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),

                      const SizedBox(height: 20),

                      // Amount
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: _brandGreen,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(
                          children: [
                            Text(
                              'TOTAL AMOUNT',
                              style: GoogleFonts.poppins(
                                color: Colors.white70,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '₱${request.totalAmount.toStringAsFixed(2)}',
                              style: GoogleFonts.poppins(
                                color: Colors.white,
                                fontSize: 30,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '${request.documentName} × ${request.quantity}',
                              style: GoogleFonts.poppins(
                                color: Colors.white70,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 22),

                      Text(
                        'Choose Payment Method',
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: _brandGreenDark,
                        ),
                      ),

                      const SizedBox(height: 12),

                      Row(
                        children: [
                          Expanded(
                            child: _paymentMethodButton(
                              label: 'GCash',
                              icon: Icons.account_balance_wallet,
                              selected: selectedMethod == 'GCash',
                              onTap: () {
                                setDialogState(() {
                                  selectedMethod = 'GCash';
                                  receiptFile = null;
                                });
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _paymentMethodButton(
                              label: 'Maya',
                              icon: Icons.payment_rounded,
                              selected: selectedMethod == 'Maya',
                              onTap: () {
                                setDialogState(() {
                                  selectedMethod = 'Maya';
                                  receiptFile = null;
                                });
                              },
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 20),

                      Center(
                        child: Text(
                          '$selectedMethod School QR Code',
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                      ),

                      const SizedBox(height: 12),

                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade50,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: Colors.grey.shade200),
                        ),
                        child: Column(
                          children: [
                            TappableQr(
                              assetPath: selectedMethod == 'GCash'
                                  ? 'assets/payment/gcash_qr.png'
                                  : 'assets/payment/maya_qr.png',
                              title: '$selectedMethod School QR Code',
                            ),

                            const SizedBox(height: 12),

                            Text(
                              'Scan this QR code using your $selectedMethod app.',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.poppins(
                                fontSize: 11,
                                color: Colors.grey.shade700,
                              ),
                            ),

                            const SizedBox(height: 5),

                            Text(
                              'Make sure the amount matches the total above.',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.poppins(
                                fontSize: 10,
                                color: Colors.grey.shade500,
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 20),

                      Text(
                        'Payment Reference Number (Optional)',
                        style: GoogleFonts.poppins(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),

                      const SizedBox(height: 8),

                      TextFormField(
                        initialValue: paymentReference,
                        onChanged: (value) {
                          paymentReference = value;
                        },
                        decoration: InputDecoration(
                          hintText: 'Enter transaction reference',
                          prefixIcon: const Icon(Icons.receipt_long_rounded),
                          filled: true,
                          fillColor: Colors.grey.shade50,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: Colors.grey.shade200),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: Colors.grey.shade200),
                          ),
                        ),
                      ),

                      const SizedBox(height: 20),

                      Text(
                        'Upload Payment Receipt',
                        style: GoogleFonts.poppins(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),

                      const SizedBox(height: 8),

                      InkWell(
                        onTap: uploading
                            ? null
                            : () async {
                                final file = await _imagePicker.pickImage(
                                  source: ImageSource.gallery,
                                  imageQuality: 85,
                                );

                                if (file != null) {
                                  setDialogState(() {
                                    receiptFile = file;
                                  });
                                }
                              },
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade50,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: receiptFile != null
                                  ? _brandGreen
                                  : Colors.grey.shade300,
                              width: 1.2,
                            ),
                          ),
                          child: Column(
                            children: [
                              Icon(
                                receiptFile != null
                                    ? Icons.check_circle_rounded
                                    : Icons.cloud_upload_outlined,
                                size: 34,
                                color: receiptFile != null
                                    ? _brandGreen
                                    : Colors.grey.shade500,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                receiptFile != null
                                    ? receiptFile!.name
                                    : 'Choose Receipt Image',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.poppins(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                  color: receiptFile != null
                                      ? _brandGreen
                                      : Colors.grey.shade700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'JPG, PNG or WEBP • Maximum 5 MB',
                                style: GoogleFonts.poppins(
                                  fontSize: 10,
                                  color: Colors.grey.shade500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      if (receiptFile != null) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: uploading
                                ? null
                                : () {
                                    setDialogState(() {
                                      receiptFile = null;
                                    });
                                  },
                            icon: const Icon(Icons.delete_outline, size: 17),
                            label: const Text('Remove receipt'),
                          ),
                        ),
                      ],

                      if (errorText != null) ...[
                        const SizedBox(height: 16),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.red.shade50,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.red.shade200),
                          ),
                          child: Text(
                            errorText!,
                            style: GoogleFonts.poppins(
                              fontSize: 12,
                              color: Colors.red.shade800,
                            ),
                          ),
                        ),
                      ],

                      const SizedBox(height: 20),

                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton(
                          onPressed: uploading || receiptFile == null
                              ? null
                              : () async {
                                  setDialogState(() {
                                    uploading = true;
                                  });

                                  setDialogState(() => errorText = null);

                                  try {
                                    final savedRequest = await ensureSaved();

                                    await _repository.uploadAndSubmitPayment(
                                      requestId: savedRequest.id,
                                      paymentMethod: selectedMethod,
                                      receiptFile: receiptFile!,
                                      paymentReference:
                                          paymentReference.trim().isEmpty
                                          ? null
                                          : paymentReference.trim(),
                                    );

                                    if (!dialogContext.mounted) return;

                                    Navigator.pop(
                                      dialogContext,
                                      _PaymentOutcome.paid,
                                    );
                                  } catch (e) {
                                    if (!dialogContext.mounted) return;

                                    setDialogState(() {
                                      uploading = false;
                                      errorText = saved == null
                                          ? _saveErrorText(e)
                                          : 'Your request was saved, but the '
                                                'receipt could not be '
                                                'uploaded. Try again, or tap '
                                                'Pay Later.';
                                    });
                                  }
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _brandGreen,
                            foregroundColor: Colors.white,
                            disabledBackgroundColor: Colors.grey.shade300,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(15),
                            ),
                          ),
                          child: uploading
                              ? const SizedBox(
                                  height: 22,
                                  width: 22,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(
                                  'Submit Payment Receipt',
                                  style: GoogleFonts.poppins(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                        ),
                      ),

                      const SizedBox(height: 12),

                      Center(
                        child: Text(
                          'Your payment will be reviewed by the registrar.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.poppins(
                            fontSize: 10,
                            color: Colors.grey.shade500,
                          ),
                        ),
                      ),

                      const SizedBox(height: 4),

                      Center(
                        child: TextButton(
                          // Pay Later is the only way to save the request
                          // without a receipt.
                          onPressed: uploading
                              ? null
                              : () async {
                                  setDialogState(() {
                                    uploading = true;
                                    errorText = null;
                                  });

                                  try {
                                    await ensureSaved();

                                    if (!dialogContext.mounted) return;

                                    Navigator.pop(
                                      dialogContext,
                                      _PaymentOutcome.payLater,
                                    );
                                  } catch (e) {
                                    if (!dialogContext.mounted) return;

                                    setDialogState(() {
                                      uploading = false;
                                      errorText = _saveErrorText(e);
                                    });
                                  }
                                },
                          child: Text(
                            'Pay Later',
                            style: GoogleFonts.poppins(
                              fontWeight: FontWeight.w600,
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ============================================================
  // PAYMENT METHOD BUTTON
  // ============================================================

  Widget _paymentMethodButton({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: selected ? _brandGreen.withValues(alpha: 0.08) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? _brandGreen : Colors.grey.shade300,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Column(
          children: [
            Icon(
              icon,
              size: 27,
              color: selected ? _brandGreen : Colors.grey.shade600,
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: selected ? _brandGreen : Colors.grey.shade700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // MESSAGE
  // ============================================================

  void _showMessage(String message, {bool isError = false}) {
    showQuickToast(context, message, isError: isError);
  }

  // ============================================================
  // QUANTITY BUTTON
  // ============================================================

  String _docLabel(DocumentType type) => type.availableTo == 'All'
      ? '${type.name} - ₱${type.basePrice.toStringAsFixed(2)}'
      : '${type.name} (${type.audienceLabel}) - ₱${type.basePrice.toStringAsFixed(2)}';

  /// The document choice in two groups: Transcript of Records, and Other
  /// Certificates. A group with one document is picked directly; a group
  /// with several opens a list of them.
  Widget _buildDocumentPicker() {
    final groups = DocumentType.grouped(_documentTypes);
    final selectedGroup = _selectedType?.group;

    return Column(
      children: [
        for (final g in groups) ...[
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => setState(() {
              if (selectedGroup != g.key) _selectedType = g.value.first;
            }),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                color: selectedGroup == g.key
                    ? _brandGreen.withValues(alpha: 0.06)
                    : Colors.grey.shade50,
                border: Border.all(
                  color: selectedGroup == g.key
                      ? _brandGreen
                      : Colors.grey.shade200,
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        selectedGroup == g.key
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        color: _brandGreen,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          g.value.length == 1
                              ? _docLabel(g.value.first)
                              : g.key,
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (selectedGroup == g.key && g.value.length > 1) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border.all(color: Colors.grey.shade200),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<DocumentType>(
                          isExpanded: true,
                          icon: const Icon(
                            Icons.keyboard_arrow_down,
                            color: _brandGreen,
                          ),
                          value: _selectedType,
                          items: [
                            for (final type in g.value)
                              DropdownMenuItem(
                                value: type,
                                child: Text(
                                  _docLabel(type),
                                  style: GoogleFonts.poppins(fontSize: 14),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (value) =>
                              setState(() => _selectedType = value),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _buildCategoryBanner() {
    final isAlumni = _studentCategory == 'Alumni';
    final isFormer = _studentCategory == 'Former';
    final isInactive = _studentCategory == 'Inactive';
    final isUnknown = _studentCategory == null;

    final title = isUnknown
        ? 'Student record not linked'
        : isAlumni
        ? 'You are requesting as an Alumnus/Alumna'
        : isFormer
        ? 'You are requesting as a Former Student'
        : isInactive
        ? 'You are requesting as an Inactive Student'
        : 'You are requesting as a Current Student';

    final message = isUnknown
        ? 'Only documents open to everyone are shown. Contact the '
              'Registrar to link your student record.'
        : isAlumni
        ? 'Documents for graduates are available to you. Documents for '
              'current students only are hidden.'
        : isFormer
        ? 'Documents open to former students (e.g. Good Moral) are '
              'available to you. Documents for current students or '
              'graduates only are hidden. Sealed documents such as '
              'Honorable Dismissal are requested at the Registrar\'s Office.'
        : isInactive
        ? 'No enrollment form for this semester is on file yet, so '
              'documents for enrolled students (e.g. Certificate of '
              'Enrollment) are hidden. When your form is scanned, you become '
              'a Current Student again.'
        : 'Documents for alumni (graduates) only are hidden until the '
              'Registrar records your graduation.';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isUnknown ? Colors.orange.shade50 : const Color(0xFFEAF5EE),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isUnknown
              ? Colors.orange.shade200
              : _brandGreen.withValues(alpha: 0.2),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isAlumni ? Icons.workspace_premium_rounded : Icons.school_rounded,
            color: isUnknown ? Colors.orange.shade800 : _brandGreen,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isUnknown ? Colors.orange.shade900 : _brandGreenDark,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  message,
                  style: GoogleFonts.poppins(
                    fontSize: 11.5,
                    color: Colors.grey.shade700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQtyButton(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: _brandGreen.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: _brandGreen),
      ),
    );
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width > 800;

    final quantity = int.tryParse(_quantityController.text) ?? 1;

    final totalAmount = _selectedType?.priceFor(quantity) ?? 0;

    return Scaffold(
      backgroundColor: _background,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(
          'Request Document',
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.w600,
            color: _brandGreenDark,
          ),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: _brandGreenDark),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            context.go(AppRoutes.studentDashboard);
          },
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: _isLoading
                  ? const Padding(
                      padding: EdgeInsets.only(top: 40),
                      child: Center(
                        child: CircularProgressIndicator(color: _brandGreen),
                      ),
                    )
                  : _error != null
                  ? Center(
                      child: Text(
                        _error!,
                        style: GoogleFonts.poppins(color: Colors.red),
                      ),
                    )
                  : Container(
                      padding: const EdgeInsets.all(32),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(32),
                        boxShadow: isDesktop
                            ? [
                                BoxShadow(
                                  color: _brandGreen.withValues(alpha: 0.08),
                                  blurRadius: 40,
                                  spreadRadius: 10,
                                  offset: const Offset(0, 20),
                                ),
                              ]
                            : [],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Center(
                            child: Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: _brandGreen.withValues(alpha: 0.1),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.post_add_rounded,
                                size: 40,
                                color: _brandGreen,
                              ),
                            ),
                          ),

                          const SizedBox(height: 16),

                          Center(
                            child: Text(
                              'New Request',
                              style: GoogleFonts.poppins(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                                color: _brandGreenDark,
                              ),
                            ),
                          ),

                          Center(
                            child: Text(
                              'Select the document you need.',
                              style: GoogleFonts.poppins(
                                fontSize: 14,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ),

                          const SizedBox(height: 20),

                          _buildCategoryBanner(),

                          const SizedBox(height: 20),

                          // Document type
                          Text(
                            'Document Type',
                            style: GoogleFonts.poppins(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),

                          const SizedBox(height: 8),

                          _buildDocumentPicker(),

                          const SizedBox(height: 20),

                          // Quantity
                          Text(
                            'Quantity',
                            style: GoogleFonts.poppins(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),

                          const SizedBox(height: 8),

                          Row(
                            children: [
                              _buildQtyButton(Icons.remove, () {
                                final current =
                                    int.tryParse(_quantityController.text) ?? 1;

                                if (current > 1) {
                                  setState(() {
                                    _quantityController.text = (current - 1)
                                        .toString();
                                  });
                                }
                              }),

                              const SizedBox(width: 12),

                              SizedBox(
                                width: 70,
                                child: TextField(
                                  controller: _quantityController,
                                  textAlign: TextAlign.center,
                                  keyboardType: TextInputType.number,
                                  style: GoogleFonts.poppins(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18,
                                  ),
                                  decoration: InputDecoration(
                                    filled: true,
                                    fillColor: Colors.grey.shade50,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: BorderSide(
                                        color: Colors.grey.shade200,
                                      ),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: BorderSide(
                                        color: Colors.grey.shade200,
                                      ),
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(
                                      vertical: 14,
                                    ),
                                  ),
                                  onChanged: (_) {
                                    setState(() {});
                                  },
                                ),
                              ),

                              const SizedBox(width: 12),

                              _buildQtyButton(Icons.add, () {
                                final current =
                                    int.tryParse(_quantityController.text) ?? 1;

                                setState(() {
                                  _quantityController.text = (current + 1)
                                      .toString();
                                });
                              }),
                            ],
                          ),

                          const SizedBox(height: 24),

                          // Total amount
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: _brandGreen,
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: _brandGreen.withValues(alpha: 0.3),
                                  blurRadius: 10,
                                  offset: const Offset(0, 5),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Total Amount',
                                  style: GoogleFonts.poppins(
                                    color: Colors.white70,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                Text(
                                  '₱${totalAmount.toStringAsFixed(2)}',
                                  style: GoogleFonts.poppins(
                                    color: Colors.white,
                                    fontSize: 24,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 24),

                          // Required Purpose
                          Text(
                            'Purpose *',
                            style: GoogleFonts.poppins(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),

                          const SizedBox(height: 8),

                          TextField(
                            controller: _purposeController,
                            style: GoogleFonts.poppins(),
                            textCapitalization: TextCapitalization.sentences,
                            maxLength: 200,
                            maxLines: 2,
                            decoration: InputDecoration(
                              hintText:
                                  'e.g., For employment, board examination, further studies',
                              hintStyle: GoogleFonts.poppins(
                                color: Colors.grey.shade500,
                                fontSize: 12,
                              ),
                              helperText:
                                  'Please state why you need this document.',
                              filled: true,
                              fillColor: Colors.grey.shade50,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16),
                                borderSide: BorderSide(
                                  color: Colors.grey.shade200,
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16),
                                borderSide: BorderSide(
                                  color: Colors.grey.shade200,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16),
                                borderSide: const BorderSide(
                                  color: _brandGreen,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),

                          const SizedBox(height: 32),

                          // Submit button
                          SizedBox(
                            width: double.infinity,
                            height: 56,
                            child: ElevatedButton(
                              onPressed: _isLoading ? null : _submitRequest,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _brandGreen,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              child: Text(
                                'Proceed to Payment',
                                style: GoogleFonts.poppins(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
