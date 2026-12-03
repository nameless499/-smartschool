import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/enrollment_parser_service.dart';
import '../../models/parsed_student_data.dart';
import '../../widgets/app_drawer.dart';
import '../../routes/app_routes.dart';

class ExtractedDataScreen extends StatefulWidget {
  final Map<String, dynamic>? data;

  const ExtractedDataScreen({super.key, this.data});

  @override
  State<ExtractedDataScreen> createState() => _ExtractedDataScreenState();
}

class _ExtractedDataScreenState extends State<ExtractedDataScreen> {
  late ParsedStudentData _parsedData;
  late File _imageFile;

  bool _isLoading = true;
  bool _isSaving = false;
  String? _saveError;

  final TextEditingController _studentIdController = TextEditingController();
  final TextEditingController _firstNameController = TextEditingController();
  final TextEditingController _lastNameController = TextEditingController();
  final TextEditingController _fullNameController = TextEditingController();
  final TextEditingController _personalEmailController =
      TextEditingController();
  final TextEditingController _courseController = TextEditingController();
  final TextEditingController _yearLevelController = TextEditingController();
  final TextEditingController _semesterController = TextEditingController();
  final TextEditingController _schoolYearController = TextEditingController();

  static const _brandGreen = Color(0xFF2E7D32);

  @override
  void initState() {
    super.initState();
    _initializeData();
  }

  void _initializeData() {
    final imageFile = widget.data?['imageFile'] as File?;
    final rawText = widget.data?['extractedText'] as String? ?? '';

    _imageFile = imageFile ?? File('');

    if (rawText.isEmpty) {
      _parsedData = const ParsedStudentData(
        studentId: '',
        fullName: '',
        course: '',
        yearLevel: '',
        semester: '',
        schoolYear: '',
      );
    } else {
      _parsedData = EnrollmentParserService.parse(rawText);
    }

    _studentIdController.text = _parsedData.studentId;
    _firstNameController.text = _parsedData.firstName;
    _lastNameController.text = _parsedData.lastName;
    _fullNameController.text = _parsedData.fullName;
    _personalEmailController.text = _parsedData.email;
    _courseController.text = _parsedData.course;
    _yearLevelController.text = _parsedData.yearLevel;
    _semesterController.text = _parsedData.semester;
    _schoolYearController.text = _parsedData.schoolYear;

    setState(() => _isLoading = false);
  }

  @override
  void dispose() {
    _studentIdController.dispose();
    _firstNameController.dispose();
    _lastNameController.dispose();
    _fullNameController.dispose();
    _personalEmailController.dispose();
    _courseController.dispose();
    _yearLevelController.dispose();
    _semesterController.dispose();
    _schoolYearController.dispose();
    super.dispose();
  }

  String get _generatedEmailPreview {
    final firstName = _firstNameController.text.trim().toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]'),
      '',
    );

    final lastName = _lastNameController.text.trim().toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]'),
      '',
    );

    final studentId = _studentIdController.text.trim().toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]'),
      '',
    );

    if (firstName.isEmpty || lastName.isEmpty || studentId.isEmpty) {
      return 'Complete first name, last name, and student ID';
    }

    return '$firstName.$lastName$studentId@medina.edu.ph';
  }

  void _updateData() {
    _parsedData = _parsedData.copyWith(
      studentId: _studentIdController.text.trim(),
      firstName: _firstNameController.text.trim(),
      lastName: _lastNameController.text.trim(),
      fullName: _fullNameController.text.trim(),
      email: _personalEmailController.text.trim(),
      course: _courseController.text.trim(),
      yearLevel: _yearLevelController.text.trim(),
      semester: _semesterController.text.trim(),
      schoolYear: _schoolYearController.text.trim(),
    );
  }

  bool _isValidEmail(String email) {
    return RegExp(
      r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$',
    ).hasMatch(email);
  }

  Future<void> _confirmAndSave() async {
    _updateData();

    final personalEmail = _parsedData.email.trim();

    if (_parsedData.studentId.isEmpty ||
        _parsedData.firstName.isEmpty ||
        _parsedData.lastName.isEmpty ||
        _parsedData.fullName.isEmpty ||
        _parsedData.course.isEmpty ||
        _parsedData.yearLevel.isEmpty ||
        _parsedData.semester.isEmpty ||
        _parsedData.schoolYear.isEmpty) {
      setState(() {
        _saveError = 'Please complete all required student fields.';
      });
      return;
    }

    if (!_isValidEmail(personalEmail)) {
      setState(() {
        _saveError = 'Please enter a valid student personal email address.';
      });
      return;
    }

    setState(() {
      _saveError = null;
      _isSaving = true;
    });

    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          title: const Row(
            children: [
              Icon(Icons.assignment_turned_in_rounded, color: _brandGreen),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Confirm Student Data',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Review the information before saving.',
                  style: TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 12),
                _confirmRow('Student ID', _parsedData.studentId),
                _confirmRow('First Name', _parsedData.firstName),
                _confirmRow('Last Name', _parsedData.lastName),
                _confirmRow('Full Name', _parsedData.fullName),
                _confirmRow('Personal Email', personalEmail),
                _confirmRow('Course', _parsedData.course),
                _confirmRow('Year', _parsedData.yearLevel),
                _confirmRow('Semester', _parsedData.semester),
                _confirmRow('School Year', _parsedData.schoolYear),
                const Divider(height: 22),
                const Text(
                  'Generated Medina Email',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.black54,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 5),
                SelectableText(
                  _generatedEmailPreview,
                  style: const TextStyle(
                    fontSize: 13,
                    color: _brandGreen,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'The generated address will be sent to the personal email above.',
                  style: TextStyle(fontSize: 11.5, color: Colors.black54),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(backgroundColor: _brandGreen),
              child: const Text('Confirm'),
            ),
          ],
        ),
      );

      if (confirmed != true) return;

      final supabase = Supabase.instance.client;

      final response = await supabase.rpc(
        'save_ocr_student',
        params: {
          'p_student_id': _parsedData.studentId.trim(),
          'p_full_name': _parsedData.fullName.trim(),
          'p_course': _parsedData.course.trim(),
          'p_year_level': _parsedData.yearLevel.trim(),
          'p_semester': _parsedData.semester.trim(),
          'p_school_year': _parsedData.schoolYear.trim(),
          'p_first_name': _parsedData.firstName.trim(),
          'p_last_name': _parsedData.lastName.trim(),
          'p_personal_email': personalEmail,
        },
      );

      if (response is! Map) {
        throw Exception('Invalid response from the student database.');
      }

      final result = Map<String, dynamic>.from(response);

      if (result['success'] != true) {
        throw Exception(
          result['message']?.toString() ?? 'Unable to save student data.',
        );
      }

      final profileLinked = result['profile_linked'] == true;
      final generatedEmail = result['generated_email']?.toString() ?? '';

      if (generatedEmail.isEmpty) {
        throw Exception(
          'Student data was saved, but the database did not return a generated email. Please check the student record before trying again.',
        );
      }

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Row(
            children: [
              Icon(Icons.check_circle_rounded, color: _brandGreen),
              SizedBox(width: 8),
              Expanded(child: Text('Student Record Saved')),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Generated Medina registration email:',
                style: TextStyle(fontSize: 12.5),
              ),
              const SizedBox(height: 8),
              SelectableText(
                generatedEmail,
                style: const TextStyle(
                  color: _brandGreen,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Personal email: $personalEmail',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 8),
              Text(
                profileLinked
                    ? 'An existing student account was linked.'
                    : 'No existing student account was linked.',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 8),
              const Text(
                'The email notification will be connected in the next step.',
                style: TextStyle(fontSize: 11.5, color: Colors.black54),
              ),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              style: FilledButton.styleFrom(backgroundColor: _brandGreen),
              child: const Text('Continue'),
            ),
          ],
        ),
      );

      if (!mounted) return;

      context.go(AppRoutes.registrarDashboard);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saveError = 'Error saving student data: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  void _scanAnother() {
    context.go(AppRoutes.scanner);
  }

  Widget _confirmRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: Colors.black54,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(
          centerTitle: true,
          title: const Text('Extracted Data'),
          flexibleSpace: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF1B5E20), _brandGreen],
              ),
            ),
          ),
          foregroundColor: Colors.white,
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        elevation: 0,
        centerTitle: true,
        title: const Text(
          'Review & Edit',
          style: TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0.2),
        ),
        foregroundColor: Colors.white,
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF1B5E20), _brandGreen],
            ),
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.go(AppRoutes.scannerPreview),
        ),
      ),
      drawer: const AppDrawer(),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeaderCard(colors),
              const SizedBox(height: 14),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Column(
                    children: [
                      _buildEditableField(
                        label: 'Student ID',
                        icon: Icons.badge_outlined,
                        controller: _studentIdController,
                        confident: _parsedData.studentIdConfident,
                      ),
                      _buildEditableField(
                        label: 'First Name',
                        icon: Icons.person_outline_rounded,
                        controller: _firstNameController,
                        confident: false,
                      ),
                      _buildEditableField(
                        label: 'Last Name',
                        icon: Icons.person_outline_rounded,
                        controller: _lastNameController,
                        confident: false,
                      ),
                      _buildEditableField(
                        label: 'Full Name',
                        icon: Icons.person_rounded,
                        controller: _fullNameController,
                        confident: _parsedData.fullNameConfident,
                      ),
                      _buildEditableField(
                        label: 'Personal Email',
                        icon: Icons.email_outlined,
                        controller: _personalEmailController,
                        confident: false,
                        keyboardType: TextInputType.emailAddress,
                      ),
                      _buildGeneratedEmailCard(colors),
                      _buildEditableField(
                        label: 'Course',
                        icon: Icons.school_outlined,
                        controller: _courseController,
                        confident: _parsedData.courseConfident,
                      ),
                      _buildEditableField(
                        label: 'Year Level',
                        icon: Icons.layers_outlined,
                        controller: _yearLevelController,
                        confident: _parsedData.yearLevelConfident,
                      ),
                      _buildEditableField(
                        label: 'Semester',
                        icon: Icons.calendar_month_outlined,
                        controller: _semesterController,
                        confident: _parsedData.semesterConfident,
                      ),
                      _buildEditableField(
                        label: 'School Year',
                        icon: Icons.event_outlined,
                        controller: _schoolYearController,
                        confident: _parsedData.schoolYearConfident,
                      ),
                    ],
                  ),
                ),
              ),
              _buildErrorBanner(colors),
              const SizedBox(height: 4),
              _buildActions(colors),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGeneratedEmailCard(ColorScheme colors) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFE8F5E9),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFA5D6A7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.alternate_email_rounded, color: _brandGreen, size: 19),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Generated Medina Email Preview',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _brandGreen,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(
            _generatedEmailPreview,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Color(0xFF1B5E20),
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'This address is generated from the student name and ID. '
            'The actual notification will be sent to the personal email.',
            style: TextStyle(fontSize: 11, color: Colors.black54),
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderCard(ColorScheme colors) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: _imageFile.path.isNotEmpty
                ? Image.file(
                    _imageFile,
                    width: 72,
                    height: 72,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _imagePlaceholder(colors),
                  )
                : _imagePlaceholder(colors),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Review the extracted data.',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                ),
                const SizedBox(height: 4),
                Text(
                  'Check and correct the extracted information before saving. '
                  'Fields marked ⚠️ need extra attention.',
                  style: TextStyle(color: colors.outline, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _imagePlaceholder(ColorScheme colors) {
    return Container(
      width: 72,
      height: 72,
      color: colors.surfaceContainerHighest,
      child: Icon(Icons.image_not_supported_outlined, color: colors.outline),
    );
  }

  Widget _buildErrorBanner(ColorScheme colors) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: _saveError == null
          ? const SizedBox.shrink()
          : Container(
              key: const ValueKey('save-error'),
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: colors.errorContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 18,
                    color: colors.onErrorContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _saveError!,
                      style: TextStyle(
                        color: colors.onErrorContainer,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildActions(ColorScheme colors) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );

    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _isSaving ? null : _scanAnother,
            icon: const Icon(Icons.camera_alt_rounded, size: 18),
            label: const Text('Scan Another'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              shape: shape,
              side: BorderSide(color: colors.outlineVariant),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton.icon(
            onPressed: _isSaving ? null : _confirmAndSave,
            icon: _isSaving
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.save_rounded, size: 18),
            label: const Text('Confirm & Save'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              backgroundColor: _brandGreen,
              shape: shape,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEditableField({
    required String label,
    required IconData icon,
    required TextEditingController controller,
    required bool confident,
    TextInputType keyboardType = TextInputType.text,
  }) {
    final colors = Theme.of(context).colorScheme;
    final isEmpty = controller.text.trim().isEmpty;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isEmpty ? colors.error.withAlpha(90) : colors.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 15, color: colors.onPrimaryContainer),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
              if (confident) _confidenceChip(true),
              if (!confident) _confidenceChip(false),
            ],
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: controller,
            keyboardType: keyboardType,
            onChanged: (_) {
              setState(() {
                _saveError = null;
              });
            },
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Enter $label',
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              filled: true,
              fillColor: confident
                  ? Colors.grey.shade50
                  : Colors.orange.shade50,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: isEmpty
                      ? colors.error.withAlpha(120)
                      : colors.outlineVariant,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: _brandGreen, width: 1.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _confidenceChip(bool confident) {
    final bg = confident ? const Color(0xFFE8F5E9) : const Color(0xFFFFF3E0);
    final fg = confident ? const Color(0xFF2E7D32) : const Color(0xFFE65100);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            confident ? Icons.verified_rounded : Icons.warning_amber_rounded,
            size: 11,
            color: fg,
          ),
          const SizedBox(width: 4),
          Text(
            confident ? 'Verified' : 'Check',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}
