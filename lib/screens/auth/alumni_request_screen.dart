import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../routes/app_routes.dart';
import '../../widgets/privacy_consent_field.dart';

/// For graduates who are not in the student records yet (e.g. older
/// batches). They send their details and a photo of their diploma or TOR;
/// the Registrar checks it against the school archive and, if approved,
/// adds the graduate record. The alumnus is emailed the result and can then
/// sign up as Alumni.
class AlumniRequestScreen extends StatefulWidget {
  const AlumniRequestScreen({super.key});

  @override
  State<AlumniRequestScreen> createState() => _AlumniRequestScreenState();
}

class _AlumniRequestScreenState extends State<AlumniRequestScreen> {
  final _formKey = GlobalKey<FormState>();

  final _firstNameController = TextEditingController();
  final _middleNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _studentIdController = TextEditingController();
  final _yearController = TextEditingController();
  final _contactController = TextEditingController();
  final _emailController = TextEditingController();

  String? _course;
  List<String> _courses = [];
  bool _coursesLoading = false;

  Uint8List? _proofBytes;
  String? _proofMimeType;

  bool _isSubmitting = false;
  bool _privacyConsent = false;

  static const Color _brandGreen = Color(0xFF006633);
  static const Color _brandGreenDark = Color(0xFF004D26);
  static const int _maxProofBytes = 5 * 1024 * 1024;

  @override
  void initState() {
    super.initState();
    _loadCourses();
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _middleNameController.dispose();
    _lastNameController.dispose();
    _studentIdController.dispose();
    _yearController.dispose();
    _contactController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _loadCourses() async {
    setState(() => _coursesLoading = true);

    try {
      final data = await Supabase.instance.client.rpc(
        'get_registration_courses',
      );

      final courses = <String>[
        for (final item in (data as List))
          (item is Map ? item.values.first : item).toString(),
      ]..sort();

      if (mounted) setState(() => _courses = courses);
    } catch (e) {
      debugPrint('LOAD COURSES ERROR: $e');
    } finally {
      if (mounted) setState(() => _coursesLoading = false);
    }
  }

  String _normalizeContact(String value) {
    var digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('63')) digits = '0${digits.substring(2)}';
    return digits;
  }

  /// JPEG / PNG by file signature (the picker does not always report it).
  String? _detectMimeType(Uint8List bytes) {
    if (bytes.length > 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (bytes.length > 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    return null;
  }

  Future<void> _pickProof(ImageSource source) async {
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 2000,
        maxHeight: 2000,
        imageQuality: 75,
      );

      if (file == null) return;

      final bytes = await file.readAsBytes();
      final mimeType = _detectMimeType(bytes);

      if (mimeType == null) {
        _showError('Please choose a JPG or PNG photo.');
        return;
      }

      if (bytes.length > _maxProofBytes) {
        _showError('The photo is too large. The limit is 5 MB.');
        return;
      }

      setState(() {
        _proofBytes = bytes;
        _proofMimeType = mimeType;
      });
    } catch (e) {
      debugPrint('PICK PROOF ERROR: $e');
      _showError('Could not open the photo. Please try again.');
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;

    FocusScope.of(context).unfocus();

    if (!_formKey.currentState!.validate()) return;

    if (_proofBytes == null || _proofMimeType == null) {
      _showError('Attach a photo of your diploma or Transcript of Records.');
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      Map<String, dynamic> result;

      try {
        final response = await Supabase.instance.client.functions.invoke(
          'student-registration',
          body: {
            'action': 'alumni_request',
            'privacyConsent': _privacyConsent,
            'firstName': _firstNameController.text.trim(),
            'middleName': _middleNameController.text.trim(),
            'lastName': _lastNameController.text.trim(),
            'studentId': _studentIdController.text.trim().toUpperCase(),
            'course': _course ?? '',
            'yearGraduated': _yearController.text.trim(),
            'contactNumber': _normalizeContact(_contactController.text),
            'personalEmail': _emailController.text.trim().toLowerCase(),
            'proofMimeType': _proofMimeType,
            'proofBase64': base64Encode(_proofBytes!),
          },
        );

        final data = response.data;
        if (data is! Map) throw Exception('Unexpected response.');
        result = Map<String, dynamic>.from(data);
      } on FunctionException catch (e) {
        final details = e.details;
        if (details is Map && details['message'] != null) {
          result = Map<String, dynamic>.from(details);
        } else {
          debugPrint('ALUMNI REQUEST ERROR: ${e.status} ${e.details}');
          throw Exception(
            'The request could not be sent right now. Please try again later.',
          );
        }
      }

      if (!mounted) return;

      if (result['success'] != true) {
        _showError(result['message']?.toString() ?? 'Request failed.');
        return;
      }

      await _showSentDialog(result['maskedEmail']?.toString() ?? '');
    } catch (e) {
      if (!mounted) return;
      _showError(e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _showSentDialog(String maskedEmail) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            const Icon(Icons.outgoing_mail, color: _brandGreen),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Request Sent',
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          'The Registrar will check your diploma or TOR against the school '
          'archive. We will email $maskedEmail with the result.\n\n'
          'Once approved, open Sign Up, choose "Alumni", and use the Student '
          'ID given in the email.',
          style: GoogleFonts.poppins(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              context.go(AppRoutes.login);
            },
            child: Text(
              'Done',
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.bold,
                color: _brandGreen,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: GoogleFonts.poppins(fontSize: 12)),
        backgroundColor: Colors.redAccent,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        duration: const Duration(seconds: 5),
      ),
    );
  }

  // =========================================================
  // BUILD
  // =========================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3F7F5),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: _brandGreen),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: _isSubmitting
              ? null
              : () => context.canPop()
                    ? context.pop()
                    : context.go(AppRoutes.register),
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(32),
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(
                      Icons.workspace_premium_rounded,
                      size: 48,
                      color: _brandGreen,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Alumni Verification Request',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.poppins(
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                        color: _brandGreenDark,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'For Medina graduates who are not in the system yet. '
                      'The Registrar will check your proof of graduation.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                      ),
                    ),
                    const SizedBox(height: 24),

                    _sectionTitle('Your Name', Icons.person_outline_rounded),
                    const SizedBox(height: 12),
                    _field(
                      controller: _firstNameController,
                      label: 'First Name',
                      icon: Icons.person_outline_rounded,
                      required: 'Enter your first name',
                    ),
                    const SizedBox(height: 12),
                    _field(
                      controller: _middleNameController,
                      label: 'Middle Name',
                      icon: Icons.person_outline_rounded,
                      helper: 'Leave blank if you do not have one.',
                    ),
                    const SizedBox(height: 12),
                    _field(
                      controller: _lastNameController,
                      label: 'Surname',
                      icon: Icons.person_outline_rounded,
                      required: 'Enter your surname',
                      helper: 'As written on your diploma.',
                    ),

                    const SizedBox(height: 22),
                    _sectionTitle('Graduation', Icons.school_outlined),
                    const SizedBox(height: 12),
                    _courseDropdown(),
                    const SizedBox(height: 12),
                    _field(
                      controller: _yearController,
                      label: 'Year Graduated',
                      hint: 'e.g. 2015',
                      icon: Icons.event_available_outlined,
                      keyboardType: TextInputType.number,
                      formatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(4),
                      ],
                      validator: (value) {
                        final year = int.tryParse(value?.trim() ?? '');
                        if (year == null ||
                            year < 1950 ||
                            year > DateTime.now().year) {
                          return 'Enter the year you graduated, e.g. 2015';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    _field(
                      controller: _studentIdController,
                      label: 'Student ID (if you remember it)',
                      hint: 'e.g. 12-0456',
                      icon: Icons.badge_outlined,
                      formatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'[0-9A-Za-z-]'),
                        ),
                        LengthLimitingTextInputFormatter(20),
                      ],
                      helper: 'Optional. It helps the Registrar find your file.',
                    ),

                    const SizedBox(height: 22),
                    _sectionTitle('Contact', Icons.contact_mail_outlined),
                    const SizedBox(height: 12),
                    _field(
                      controller: _contactController,
                      label: 'Contact Number',
                      hint: '09XXXXXXXXX',
                      icon: Icons.phone_outlined,
                      keyboardType: TextInputType.phone,
                      formatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9+]')),
                        LengthLimitingTextInputFormatter(13),
                      ],
                      validator: (value) {
                        if (!RegExp(
                          r'^09[0-9]{9}$',
                        ).hasMatch(_normalizeContact(value ?? ''))) {
                          return 'Enter a valid number, e.g. 09171234567';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    _field(
                      controller: _emailController,
                      label: 'Gmail',
                      hint: 'yourname@gmail.com',
                      icon: Icons.email_outlined,
                      keyboardType: TextInputType.emailAddress,
                      capitalize: false,
                      helper:
                          'The result is sent here. Use this same Gmail '
                          'when you sign up.',
                      validator: (value) {
                        final email = value?.trim().toLowerCase() ?? '';
                        if (!RegExp(
                          r'^[a-z0-9._%+-]+@gmail\.com$',
                        ).hasMatch(email)) {
                          return 'Enter a valid Gmail address (@gmail.com)';
                        }
                        return null;
                      },
                    ),

                    const SizedBox(height: 22),
                    _sectionTitle(
                      'Proof of Graduation',
                      Icons.verified_outlined,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'A clear photo of your diploma or Transcript of Records '
                      '(TOR) showing your name.',
                      style: GoogleFonts.poppins(
                        fontSize: 11.5,
                        color: Colors.grey.shade700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _proofPicker(),

                    const SizedBox(height: 18),
                    PrivacyConsentField(
                      value: _privacyConsent,
                      enabled: !_isSubmitting,
                      onChanged: (v) => setState(() => _privacyConsent = v),
                    ),

                    const SizedBox(height: 18),
                    SizedBox(
                      height: 54,
                      child: ElevatedButton(
                        onPressed: _isSubmitting ? null : _submit,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _brandGreen,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: _isSubmitting
                            ? const SizedBox(
                                height: 22,
                                width: 22,
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(
                                'Send Request to Registrar',
                                style: GoogleFonts.poppins(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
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

  Widget _proofPicker() {
    final bytes = _proofBytes;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (bytes != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(bytes, height: 180, fit: BoxFit.contain),
            ),
            const SizedBox(height: 10),
          ],
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _isSubmitting
                    ? null
                    : () => _pickProof(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: Text(
                  bytes == null ? 'Take Photo' : 'Retake',
                  style: GoogleFonts.poppins(fontSize: 12),
                ),
                style: OutlinedButton.styleFrom(foregroundColor: _brandGreen),
              ),
              OutlinedButton.icon(
                onPressed: _isSubmitting
                    ? null
                    : () => _pickProof(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: Text(
                  'Choose from Gallery',
                  style: GoogleFonts.poppins(fontSize: 12),
                ),
                style: OutlinedButton.styleFrom(foregroundColor: _brandGreen),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _courseDropdown() {
    return DropdownButtonFormField<String>(
      initialValue: _course,
      isExpanded: true,
      style: GoogleFonts.poppins(fontSize: 13, color: Colors.black87),
      decoration: _decoration(
        label: 'Course Graduated',
        icon: Icons.menu_book_outlined,
        helper: _coursesLoading
            ? 'Loading courses...'
            : (_courses.isEmpty
                  ? 'Could not load the courses. Check your connection.'
                  : null),
        suffix: !_coursesLoading && _courses.isEmpty
            ? IconButton(
                icon: const Icon(Icons.refresh_rounded),
                onPressed: _loadCourses,
              )
            : null,
      ),
      items: [
        for (final course in _courses)
          DropdownMenuItem(value: course, child: Text(course)),
      ],
      onChanged: _isSubmitting
          ? null
          : (value) => setState(() => _course = value),
      validator: (value) => value == null || value.isEmpty
          ? 'Choose the course you graduated from'
          : null,
    );
  }

  Widget _sectionTitle(String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 19, color: _brandGreen),
        const SizedBox(width: 8),
        Text(
          title,
          style: GoogleFonts.poppins(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: _brandGreenDark,
          ),
        ),
      ],
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    String? hint,
    String? helper,
    String? required,
    TextInputType? keyboardType,
    List<TextInputFormatter>? formatters,
    bool capitalize = true,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      readOnly: _isSubmitting,
      keyboardType: keyboardType,
      inputFormatters: formatters,
      textCapitalization: capitalize
          ? TextCapitalization.words
          : TextCapitalization.none,
      style: GoogleFonts.poppins(fontSize: 13),
      validator:
          validator ??
          (required == null
              ? null
              : (value) =>
                    value == null || value.trim().isEmpty ? required : null),
      decoration: _decoration(
        label: label,
        icon: icon,
        hint: hint,
        helper: helper,
      ),
    );
  }

  InputDecoration _decoration({
    required String label,
    required IconData icon,
    String? hint,
    String? helper,
    Widget? suffix,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: helper,
      helperMaxLines: 3,
      helperStyle: GoogleFonts.poppins(
        fontSize: 10.5,
        color: Colors.grey.shade600,
      ),
      prefixIcon: Icon(icon, size: 20),
      suffixIcon: suffix,
      filled: true,
      fillColor: Colors.grey.shade50,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: Colors.grey.shade200),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: _brandGreen, width: 1.5),
      ),
      labelStyle: GoogleFonts.poppins(color: Colors.grey.shade600),
    );
  }
}
