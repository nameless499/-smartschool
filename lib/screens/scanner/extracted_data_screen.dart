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
  late Map<String, TextEditingController> _controllers;

  bool _isLoading = true;
  bool _isSaving = false;
  String? _saveError;

  static const _brandGreen = Color(0xFF2E7D32);

  static const Map<String, String> _fieldLabels = {
    'student_id': 'Student ID',
    'full_name': 'Full Name',
    'course': 'Course',
    'year_level': 'Year Level',
    'semester': 'Semester',
    'school_year': 'School Year',
    'first_name': 'First Name',
    'middle_name': 'Middle Name',
    'last_name': 'Last Name',
    'date_of_birth': 'Date of Birth',
    'sex': 'Sex',
    'civil_status': 'Civil Status',
    'religion': 'Religion',
    'place_of_birth': 'Place of Birth',
    'contact_number': 'Contact Number',
    'email': 'Personal Email',
    'spouse_name': 'Husband/Wife Name',
    'date_enrolled': 'Date Enrolled',
    'financier_name': 'Person Financing Student',
    'financier_contact': 'Financier Contact Number',
    'elementary_school': 'Elementary School',
    'elementary_address': 'Elementary School Address',
    'elementary_year': 'Elementary Year Graduated',
    'junior_high_school': 'Junior High School',
    'junior_high_address': 'Junior High School Address',
    'junior_high_year': 'Junior High Year Graduated',
    'senior_high_school': 'Senior High School',
    'senior_high_address': 'Senior High School Address',
    'senior_high_year': 'Senior High Year Graduated',
  };

  @override
  void initState() {
    super.initState();
    _initializeData();
  }

  void _initializeData() {
    _imageFile = widget.data?['imageFile'] as File? ?? File('');

    final rawText = widget.data?['extractedText'] as String? ?? '';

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

    _controllers = {
      'student_id': TextEditingController(text: _parsedData.studentId),
      'full_name': TextEditingController(text: _parsedData.fullName),
      'course': TextEditingController(text: _parsedData.course),
      'year_level': TextEditingController(text: _parsedData.yearLevel),
      'semester': TextEditingController(text: _parsedData.semester),
      'school_year': TextEditingController(text: _parsedData.schoolYear),
      'first_name': TextEditingController(text: _parsedData.firstName),
      'middle_name': TextEditingController(text: _parsedData.middleName),
      'last_name': TextEditingController(text: _parsedData.lastName),
      'date_of_birth': TextEditingController(text: _parsedData.dateOfBirth),
      'sex': TextEditingController(text: _parsedData.sex),
      'civil_status': TextEditingController(text: _parsedData.civilStatus),
      'religion': TextEditingController(text: _parsedData.religion),
      'place_of_birth': TextEditingController(text: _parsedData.placeOfBirth),
      'contact_number': TextEditingController(text: _parsedData.contactNumber),
      'email': TextEditingController(text: _parsedData.email),
      'spouse_name': TextEditingController(text: _parsedData.spouseName),
      'date_enrolled': TextEditingController(text: _parsedData.dateEnrolled),
      'financier_name': TextEditingController(text: _parsedData.financierName),
      'financier_contact': TextEditingController(
        text: _parsedData.financierContact,
      ),
      'elementary_school': TextEditingController(
        text: _parsedData.elementarySchool,
      ),
      'elementary_address': TextEditingController(
        text: _parsedData.elementaryAddress,
      ),
      'elementary_year': TextEditingController(
        text: _parsedData.elementaryYear,
      ),
      'junior_high_school': TextEditingController(
        text: _parsedData.juniorHighSchool,
      ),
      'junior_high_address': TextEditingController(
        text: _parsedData.juniorHighAddress,
      ),
      'junior_high_year': TextEditingController(
        text: _parsedData.juniorHighYear,
      ),
      'senior_high_school': TextEditingController(
        text: _parsedData.seniorHighSchool,
      ),
      'senior_high_address': TextEditingController(
        text: _parsedData.seniorHighAddress,
      ),
      'senior_high_year': TextEditingController(
        text: _parsedData.seniorHighYear,
      ),
    };

    _isLoading = false;
  }

  TextEditingController _c(String key) => _controllers[key]!;

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String get _generatedEmailPreview {
    final firstName = _c(
      'first_name',
    ).text.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

    final lastName = _c(
      'last_name',
    ).text.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

    final studentId = _c(
      'student_id',
    ).text.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

    if (firstName.isEmpty || lastName.isEmpty || studentId.isEmpty) {
      return 'Complete first name, last name, and student ID';
    }

    return '$firstName.$lastName$studentId@medina.edu.ph';
  }

  void _updateData() {
    _parsedData = _parsedData.copyWith(
      studentId: _c('student_id').text.trim(),
      fullName: _c('full_name').text.trim(),
      course: _c('course').text.trim(),
      yearLevel: _c('year_level').text.trim(),
      semester: _c('semester').text.trim(),
      schoolYear: _c('school_year').text.trim(),
      firstName: _c('first_name').text.trim(),
      middleName: _c('middle_name').text.trim(),
      lastName: _c('last_name').text.trim(),
      dateOfBirth: _c('date_of_birth').text.trim(),
      sex: _c('sex').text.trim(),
      civilStatus: _c('civil_status').text.trim(),
      religion: _c('religion').text.trim(),
      placeOfBirth: _c('place_of_birth').text.trim(),
      contactNumber: _c('contact_number').text.trim(),
      email: _c('email').text.trim(),
      spouseName: _c('spouse_name').text.trim(),
      dateEnrolled: _c('date_enrolled').text.trim(),
      financierName: _c('financier_name').text.trim(),
      financierContact: _c('financier_contact').text.trim(),
      elementarySchool: _c('elementary_school').text.trim(),
      elementaryAddress: _c('elementary_address').text.trim(),
      elementaryYear: _c('elementary_year').text.trim(),
      juniorHighSchool: _c('junior_high_school').text.trim(),
      juniorHighAddress: _c('junior_high_address').text.trim(),
      juniorHighYear: _c('junior_high_year').text.trim(),
      seniorHighSchool: _c('senior_high_school').text.trim(),
      seniorHighAddress: _c('senior_high_address').text.trim(),
      seniorHighYear: _c('senior_high_year').text.trim(),
    );
  }

  bool _isValidEmail(String email) {
    return RegExp(
      r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$',
    ).hasMatch(email);
  }

  bool _validateRequiredFields() {
    const requiredFields = [
      'student_id',
      'full_name',
      'first_name',
      'last_name',
      'course',
      'year_level',
      'semester',
      'school_year',
      'email',
    ];

    for (final key in requiredFields) {
      if (_c(key).text.trim().isEmpty) {
        return false;
      }
    }

    return _isValidEmail(_c('email').text.trim());
  }

  Future<void> _confirmAndSave() async {
    _updateData();

    if (!_validateRequiredFields()) {
      setState(() {
        _saveError =
            'Complete all required fields and provide a valid personal email.';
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
        builder: (dialogContext) => AlertDialog(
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
          content: SizedBox(
            width: 450,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Review all information before saving.',
                    style: TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 12),
                  ..._fieldLabels.entries.map(
                    (entry) =>
                        _confirmRow(entry.value, _c(entry.key).text.trim()),
                  ),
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
                    'The generated address will be sent to the personal email above after notification is connected.',
                    style: TextStyle(fontSize: 11.5, color: Colors.black54),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: FilledButton.styleFrom(backgroundColor: _brandGreen),
              child: const Text('Confirm'),
            ),
          ],
        ),
      );

      if (confirmed != true) return;

      final response = await Supabase.instance.client.rpc(
        'save_ocr_student',
        params: {
          'p_student_id': _parsedData.studentId.trim(),
          'p_full_name': _parsedData.fullName.trim(),
          'p_course': _parsedData.course.trim(),
          'p_year_level': _parsedData.yearLevel.trim(),
          'p_semester': _parsedData.semester.trim(),
          'p_school_year': _parsedData.schoolYear.trim(),
          'p_first_name': _parsedData.firstName.trim(),
          'p_middle_name': _parsedData.middleName.trim(),
          'p_last_name': _parsedData.lastName.trim(),
          'p_date_of_birth': _parsedData.dateOfBirth.trim(),
          'p_sex': _parsedData.sex.trim(),
          'p_civil_status': _parsedData.civilStatus.trim(),
          'p_religion': _parsedData.religion.trim(),
          'p_place_of_birth': _parsedData.placeOfBirth.trim(),
          'p_contact_number': _parsedData.contactNumber.trim(),
          'p_personal_email': _parsedData.email.trim(),
          'p_spouse_name': _parsedData.spouseName.trim(),
          'p_date_enrolled': _parsedData.dateEnrolled.trim(),
          'p_financier_name': _parsedData.financierName.trim(),
          'p_financier_contact': _parsedData.financierContact.trim(),
          'p_elementary_school': _parsedData.elementarySchool.trim(),
          'p_elementary_address': _parsedData.elementaryAddress.trim(),
          'p_elementary_year': _parsedData.elementaryYear.trim(),
          'p_junior_high_school': _parsedData.juniorHighSchool.trim(),
          'p_junior_high_address': _parsedData.juniorHighAddress.trim(),
          'p_junior_high_year': _parsedData.juniorHighYear.trim(),
          'p_senior_high_school': _parsedData.seniorHighSchool.trim(),
          'p_senior_high_address': _parsedData.seniorHighAddress.trim(),
          'p_senior_high_year': _parsedData.seniorHighYear.trim(),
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

      final generatedEmail = result['generated_email']?.toString() ?? '';
      final profileLinked = result['profile_linked'] == true;

      if (generatedEmail.isEmpty) {
        throw Exception(
          'Student data was saved, but no generated email was returned. Check the student record before retrying.',
        );
      }

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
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
                'Personal email: ${_parsedData.email}',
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
                'Email notification has not been connected yet.',
                style: TextStyle(fontSize: 11.5, color: Colors.black54),
              ),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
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
            width: 145,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 11.5,
                color: Colors.black54,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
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
                      _buildSection(
                        'Student Information',
                        Icons.badge_outlined,
                        [
                          'student_id',
                          'first_name',
                          'middle_name',
                          'last_name',
                          'full_name',
                        ],
                      ),
                      _buildSection(
                        'Personal Information',
                        Icons.person_outline_rounded,
                        [
                          'date_of_birth',
                          'sex',
                          'civil_status',
                          'religion',
                          'place_of_birth',
                          'contact_number',
                          'email',
                          'spouse_name',
                        ],
                      ),
                      _buildGeneratedEmailCard(),
                      _buildSection(
                        'Enrollment Information',
                        Icons.school_outlined,
                        [
                          'date_enrolled',
                          'course',
                          'year_level',
                          'semester',
                          'school_year',
                        ],
                      ),
                      _buildSection(
                        'Financing Information',
                        Icons.account_balance_wallet_outlined,
                        ['financier_name', 'financier_contact'],
                      ),
                      _buildSection(
                        'Educational Background',
                        Icons.history_edu_outlined,
                        [
                          'elementary_school',
                          'elementary_address',
                          'elementary_year',
                          'junior_high_school',
                          'junior_high_address',
                          'junior_high_year',
                          'senior_high_school',
                          'senior_high_address',
                          'senior_high_year',
                        ],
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

  Widget _buildSection(String title, IconData icon, List<String> fields) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: _brandGreen, size: 20),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ...fields.map((key) => _buildEditableField(key)),
        ],
      ),
    );
  }

  Widget _buildGeneratedEmailCard() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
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
            'Generated from the student name and ID. The notification will be sent to the personal email address.',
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
                    errorBuilder: (context, error, stackTrace) =>
                        _imagePlaceholder(colors),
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
                  'Check and correct all information before saving. Fields marked Check need extra attention.',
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

  Widget _buildEditableField(String key) {
    final colors = Theme.of(context).colorScheme;
    final controller = _c(key);
    final isEmpty = controller.text.trim().isEmpty;

    final confident = switch (key) {
      'student_id' => _parsedData.studentIdConfident,
      'full_name' => _parsedData.fullNameConfident,
      'course' => _parsedData.courseConfident,
      'year_level' => _parsedData.yearLevelConfident,
      'semester' => _parsedData.semesterConfident,
      'school_year' => _parsedData.schoolYearConfident,
      _ => false,
    };

    final keyboardType = switch (key) {
      'email' => TextInputType.emailAddress,
      'contact_number' || 'financier_contact' => TextInputType.phone,
      'date_of_birth' || 'date_enrolled' => TextInputType.datetime,
      _ => TextInputType.text,
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isEmpty ? colors.error.withAlpha(90) : colors.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _fieldLabels[key]!,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                  ),
                ),
              ),
              _confidenceChip(confident),
            ],
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: controller,
            keyboardType: keyboardType,
            textCapitalization: key == 'email'
                ? TextCapitalization.none
                : TextCapitalization.words,
            onChanged: (_) {
              setState(() {
                _saveError = null;
              });
            },
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Enter ${_fieldLabels[key]}',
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
