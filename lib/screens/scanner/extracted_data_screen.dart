import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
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
  late List<Map<String, dynamic>> _ocrRegions;

  bool _isLoading = true;
  bool _isSaving = false;
  String? _saveError;

  bool _aiExtractionUsed = false;
  Map<String, String> _aiFields = {};
  final Set<String> _aiUncertainFields = {};
  List<String> _aiNotes = [];

  // Enrollment classification (New / Old / Transferee / Returnee).
  static const _enrolleeTypes = ['New', 'Old', 'Transferee', 'Returnee'];
  static const _classificationKeys = {
    'student_id',
    'year_level',
    'semester',
    'school_year',
    'last_school_attended',
  };
  String? _autoEnrolleeType;
  String? _enrolleeReason;
  String? _enrolleeOverride;
  bool _isClassifying = false;
  Timer? _classifyDebounce;
  String _academicStanding = 'Regular';

  static const _brandGreen = Color(0xFF2E7D32);

  // Every editable field and its display label.
  static const Map<String, String> _fieldLabels = {
    // Student information
    'student_id': 'Student ID',
    'full_name': 'Full Name',
    'first_name': 'First Name',
    'middle_name': 'Middle Name',
    'last_name': 'Last Name',

    // Personal information
    'date_of_birth': 'Date of Birth',
    'sex': 'Sex',
    'civil_status': 'Civil Status',
    'religion': 'Religion',
    'place_of_birth': 'Place of Birth',
    'contact_number': 'Contact Number',
    'email': 'Personal Email',
    'spouse_name': 'Husband/Wife Name',

    // Enrollment information
    'date_enrolled': 'Date Enrolled',
    'course': 'Course to Take',
    'year_level': 'Year Level',
    'semester': 'Semester',
    'school_year': 'School Year',

    // Financing information
    'financier_name': 'Person Financing Student',
    'financier_contact': 'Financier Contact Number',

    // Father and mother
    'father_name': 'Father Name',
    'father_occupation': 'Father Occupation',
    'mother_name': 'Mother Name',
    'mother_occupation': 'Mother Occupation',

    // Parents' permanent address
    'parents_street': 'Parents Street / House No.',
    'parents_purok': 'Parents Purok',
    'parents_barangay': 'Parents Barangay',
    'parents_town': 'Parents Town / Municipality',
    'parents_province': 'Parents Province',
    'parents_contact_number': 'Parents Contact Number',

    // Emergency contact
    'emergency_contact_name': 'Emergency Contact Name',
    'emergency_relationship': 'Relationship to Student',
    'emergency_street': 'Emergency Contact Street / House No.',
    'emergency_purok': 'Emergency Contact Purok',
    'emergency_barangay': 'Emergency Contact Barangay',
    'emergency_town': 'Emergency Contact Town / Municipality',
    'emergency_province': 'Emergency Contact Province',
    'emergency_contact_number': 'Emergency Contact Number',

    // Elementary
    'elementary_school': 'Elementary School',
    'elementary_address': 'Elementary School Address',
    'elementary_year': 'Elementary Year Graduated',

    // Junior high
    'junior_high_school': 'Junior High School',
    'junior_high_address': 'Junior High School Address',
    'junior_high_year': 'Junior High Year Graduated',

    // Senior high
    'senior_high_school': 'Senior High School',
    'senior_high_address': 'Senior High School Address',
    'senior_high_year': 'Senior High Year Graduated',

    // Last school attended
    'last_school_attended': 'Last School Attended',
    'last_school_address': 'Last School Address',
    'last_school_year': 'Last School Year',
  };

  // Maps the Flutter controller keys to the field names returned by Gemini.
  static const Map<String, String> _fieldAliases = {
    'email': 'personal_email',
    'elementary_year': 'elementary_graduation_year',
    'junior_high_year': 'junior_high_graduation_year',
    'senior_high_year': 'senior_high_graduation_year',
  };

  @override
  void initState() {
    super.initState();
    _initializeData();
    WidgetsBinding.instance.addPostFrameCallback((_) => _classifyEnrollee());
  }

  // ============================================================
  // ENROLLEE CLASSIFICATION
  // ============================================================
  // The database decides by looking up the Student ID:
  //   not on record + 1st year, no previous college -> New (freshman)
  //   not on record + previous college / above 1st  -> Transferee
  //   on record + enrolled last semester            -> Old (continuing)
  //   on record + skipped a semester / graduated    -> Returnee

  String get _enrolleeType => _enrolleeOverride ?? _autoEnrolleeType ?? '';

  Future<void> _classifyEnrollee() async {
    final studentId = _value('student_id');

    if (!RegExp(r'^\d{2}-\d{4}$').hasMatch(studentId) ||
        _value('school_year').isEmpty ||
        _value('semester').isEmpty) {
      setState(() {
        _autoEnrolleeType = null;
        _enrolleeReason =
            'Enter a valid Student ID, school year and semester to detect '
            'the enrollee type.';
      });
      return;
    }

    setState(() => _isClassifying = true);

    try {
      final response = await Supabase.instance.client.rpc(
        'classify_enrollee',
        params: {
          'p_student_id': studentId,
          'p_school_year': _value('school_year'),
          'p_semester': _value('semester'),
          'p_year_level': _value('year_level'),
          'p_last_school_attended': _value('last_school_attended'),
        },
      );

      if (!mounted) return;

      if (response is Map) {
        setState(() {
          _autoEnrolleeType = response['enrollee_type']?.toString();
          _enrolleeReason = response['reason']?.toString();
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _autoEnrolleeType = null;
        _enrolleeReason = 'Could not detect the enrollee type: $e';
      });
    } finally {
      if (mounted) setState(() => _isClassifying = false);
    }
  }

  // ============================================================
  // INITIALIZE DATA
  // ============================================================

  void _initializeData() {
    final image = widget.data?['imageFile'];

    if (image is XFile) {
      _imageFile = File(image.path);
    } else if (image is File) {
      _imageFile = image;
    } else {
      _imageFile = File('');
    }

    final rawText = widget.data?['extractedText'] as String? ?? '';

    final receivedRegions = widget.data?['ocrRegions'];

    _ocrRegions = receivedRegions is List
        ? receivedRegions
              .whereType<Map>()
              .map((region) => Map<String, dynamic>.from(region))
              .toList()
        : <Map<String, dynamic>>[];

    if (rawText.trim().isEmpty) {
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

    // Receive Gemini extraction results.
    final receivedAiFields = widget.data?['aiFields'];

    if (receivedAiFields is Map) {
      _aiFields = receivedAiFields.map(
        (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
      );
    }

    _aiExtractionUsed = widget.data?['aiExtractionUsed'] == true;

    // Receive uncertain fields.
    final receivedUncertain = widget.data?['uncertainFields'];

    if (receivedUncertain is List) {
      for (final field in receivedUncertain) {
        if (field is! String) continue;
        _aiUncertainFields.add(_toFlutterFieldKey(field));
      }
    }

    // Receive AI notes.
    final receivedNotes = widget.data?['aiNotes'];

    if (receivedNotes is List) {
      _aiNotes = receivedNotes.whereType<String>().toList();
    }

    // Initialize all editable fields.
    _controllers = {
      // Student information
      'student_id': _controller(_parsedData.studentId),
      'full_name': _controller(_parsedData.fullName),
      'first_name': _controller(_parsedData.firstName),
      'middle_name': _controller(_parsedData.middleName),
      'last_name': _controller(_parsedData.lastName),

      // Personal information
      'date_of_birth': _controller(_parsedData.dateOfBirth),
      'sex': _controller(_parsedData.sex),
      'civil_status': _controller(_parsedData.civilStatus),
      'religion': _controller(_parsedData.religion),
      'place_of_birth': _controller(_parsedData.placeOfBirth),
      'contact_number': _controller(_parsedData.contactNumber),
      'email': _controller(_parsedData.email),
      'spouse_name': _controller(_parsedData.spouseName),

      // Enrollment information
      'date_enrolled': _controller(_parsedData.dateEnrolled),
      'course': _controller(_parsedData.course),
      'year_level': _controller(_parsedData.yearLevel),
      'semester': _controller(_parsedData.semester),
      'school_year': _controller(_parsedData.schoolYear),

      // Financing information
      'financier_name': _controller(_parsedData.financierName),
      'financier_contact': _controller(_parsedData.financierContact),

      // Father and mother
      'father_name': _controller(_parsedData.fatherName),
      'father_occupation': _controller(_parsedData.fatherOccupation),
      'mother_name': _controller(_parsedData.motherName),
      'mother_occupation': _controller(_parsedData.motherOccupation),

      // Parents' permanent address
      'parents_street': _controller(_parsedData.parentsStreet),
      'parents_purok': _controller(_parsedData.parentsPurok),
      'parents_barangay': _controller(_parsedData.parentsBarangay),
      'parents_town': _controller(_parsedData.parentsTown),
      'parents_province': _controller(_parsedData.parentsProvince),
      'parents_contact_number': _controller(_parsedData.parentsContactNumber),

      // Emergency contact
      'emergency_contact_name': _controller(_parsedData.emergencyContactName),
      'emergency_relationship': _controller(_parsedData.emergencyRelationship),
      'emergency_street': _controller(_parsedData.emergencyStreet),
      'emergency_purok': _controller(_parsedData.emergencyPurok),
      'emergency_barangay': _controller(_parsedData.emergencyBarangay),
      'emergency_town': _controller(_parsedData.emergencyTown),
      'emergency_province': _controller(_parsedData.emergencyProvince),
      'emergency_contact_number': _controller(
        _parsedData.emergencyContactNumber,
      ),

      // Elementary
      'elementary_school': _controller(_parsedData.elementarySchool),
      'elementary_address': _controller(_parsedData.elementaryAddress),
      'elementary_year': _controller(_parsedData.elementaryYear),

      // Junior high
      'junior_high_school': _controller(_parsedData.juniorHighSchool),
      'junior_high_address': _controller(_parsedData.juniorHighAddress),
      'junior_high_year': _controller(_parsedData.juniorHighYear),

      // Senior high
      'senior_high_school': _controller(_parsedData.seniorHighSchool),
      'senior_high_address': _controller(_parsedData.seniorHighAddress),
      'senior_high_year': _controller(_parsedData.seniorHighYear),

      // Last school attended
      'last_school_attended': _controller(_parsedData.lastSchoolAttended),
      'last_school_address': _controller(_parsedData.lastSchoolAddress),
      'last_school_year': _controller(_parsedData.lastSchoolYear),
    };

    // Apply Gemini values to the matching controllers.
    for (final key in _controllers.keys) {
      final aiKey = _fieldAliases[key] ?? key;

      if (_aiFields.containsKey(aiKey)) {
        _controllers[key]!.text = _aiFields[aiKey] ?? '';
      }
    }

    _isLoading = false;
  }

  TextEditingController _controller(String value) {
    return TextEditingController(text: value);
  }

  String _toFlutterFieldKey(String field) {
    for (final entry in _fieldAliases.entries) {
      if (entry.value == field) {
        return entry.key;
      }
    }

    return field;
  }

  TextEditingController _c(String key) => _controllers[key]!;

  String _value(String key) => _c(key).text.trim();

  @override
  void dispose() {
    _classifyDebounce?.cancel();

    for (final controller in _controllers.values) {
      controller.dispose();
    }

    super.dispose();
  }

  // ============================================================
  // GENERATED EMAIL PREVIEW
  // ============================================================

  String get _generatedEmailPreview {
    final firstName = _value(
      'first_name',
    ).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

    final lastName = _value(
      'last_name',
    ).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

    final studentId = _value(
      'student_id',
    ).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

    if (firstName.isEmpty || lastName.isEmpty || studentId.isEmpty) {
      return 'Complete first name, last name, and student ID';
    }

    return '$firstName.$lastName$studentId@medina.edu.ph';
  }

  // ============================================================
  // UPDATE PARSED DATA
  // ============================================================

  void _updateData() {
    _parsedData = _parsedData.copyWith(
      // Student information
      studentId: _value('student_id'),
      fullName: _value('full_name'),
      firstName: _value('first_name'),
      middleName: _value('middle_name'),
      lastName: _value('last_name'),

      // Personal information
      dateOfBirth: _value('date_of_birth'),
      sex: _value('sex'),
      civilStatus: _value('civil_status'),
      religion: _value('religion'),
      placeOfBirth: _value('place_of_birth'),
      contactNumber: _value('contact_number'),
      email: _value('email'),
      spouseName: _value('spouse_name'),

      // Enrollment information
      dateEnrolled: _value('date_enrolled'),
      course: _value('course'),
      yearLevel: _value('year_level'),
      semester: _value('semester'),
      schoolYear: _value('school_year'),

      // Financing information
      financierName: _value('financier_name'),
      financierContact: _value('financier_contact'),

      // Father and mother
      fatherName: _value('father_name'),
      fatherOccupation: _value('father_occupation'),
      motherName: _value('mother_name'),
      motherOccupation: _value('mother_occupation'),

      // Parents' permanent address
      parentsStreet: _value('parents_street'),
      parentsPurok: _value('parents_purok'),
      parentsBarangay: _value('parents_barangay'),
      parentsTown: _value('parents_town'),
      parentsProvince: _value('parents_province'),
      parentsContactNumber: _value('parents_contact_number'),

      // Emergency contact
      emergencyContactName: _value('emergency_contact_name'),
      emergencyRelationship: _value('emergency_relationship'),
      emergencyStreet: _value('emergency_street'),
      emergencyPurok: _value('emergency_purok'),
      emergencyBarangay: _value('emergency_barangay'),
      emergencyTown: _value('emergency_town'),
      emergencyProvince: _value('emergency_province'),
      emergencyContactNumber: _value('emergency_contact_number'),

      // Educational background
      elementarySchool: _value('elementary_school'),
      elementaryAddress: _value('elementary_address'),
      elementaryYear: _value('elementary_year'),

      juniorHighSchool: _value('junior_high_school'),
      juniorHighAddress: _value('junior_high_address'),
      juniorHighYear: _value('junior_high_year'),

      seniorHighSchool: _value('senior_high_school'),
      seniorHighAddress: _value('senior_high_address'),
      seniorHighYear: _value('senior_high_year'),

      // Last school attended
      lastSchoolAttended: _value('last_school_attended'),
      lastSchoolAddress: _value('last_school_address'),
      lastSchoolYear: _value('last_school_year'),
    );
  }

  bool _isValidEmail(String email) {
    return RegExp(
      r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$',
    ).hasMatch(email);
  }

  // ============================================================
  // VALIDATION
  // ============================================================

  bool _validateRequiredFields() {
    final studentId = _value('student_id');

    if (!RegExp(r'^\d{2}-\d{4}$').hasMatch(studentId)) {
      _saveError =
          'Invalid Student ID. Use Medina format: YY-NNNN '
          '(example: 26-0199).';
      return false;
    }

    const requiredFields = [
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
      if (_value(key).isEmpty) {
        _saveError = '${_fieldLabels[key]} is required.';
        return false;
      }
    }

    if (!_isValidEmail(_value('email'))) {
      _saveError = 'Please enter a valid personal email address.';
      return false;
    }

    return true;
  }

  // ============================================================
  // ADDITIONAL FORM DATA FOR THE 30-PARAMETER RPC
  // ============================================================

  Map<String, dynamic> _buildFormData() {
    return {
      'father_name': _value('father_name'),
      'father_occupation': _value('father_occupation'),
      'mother_name': _value('mother_name'),
      'mother_occupation': _value('mother_occupation'),

      'parents_street': _value('parents_street'),
      'parents_purok': _value('parents_purok'),
      'parents_barangay': _value('parents_barangay'),
      'parents_town': _value('parents_town'),
      'parents_province': _value('parents_province'),
      'parents_contact_number': _value('parents_contact_number'),

      'emergency_contact_name': _value('emergency_contact_name'),
      'emergency_relationship': _value('emergency_relationship'),
      'emergency_street': _value('emergency_street'),
      'emergency_purok': _value('emergency_purok'),
      'emergency_barangay': _value('emergency_barangay'),
      'emergency_town': _value('emergency_town'),
      'emergency_province': _value('emergency_province'),
      'emergency_contact_number': _value('emergency_contact_number'),

      'last_school_attended': _value('last_school_attended'),
      'last_school_address': _value('last_school_address'),
      'last_school_year': _value('last_school_year'),

      'academic_standing': _academicStanding,

      // Only sent when the registrar overrides the detected type;
      // otherwise the database classifies the enrollee while saving.
      if (_enrolleeOverride != null) 'enrollee_type': _enrolleeOverride,
    };
  }

  // ============================================================
  // CONFIRM AND SAVE
  // ============================================================

  Future<void> _confirmAndSave() async {
    _updateData();

    if (!_validateRequiredFields()) {
      setState(() {});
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
                    (entry) => _confirmRow(entry.value, _value(entry.key)),
                  ),
                  _confirmRow(
                    'Enrollee Type',
                    _enrolleeType.isEmpty
                        ? 'Detected when saving'
                        : _enrolleeType,
                  ),
                  _confirmRow('Academic Standing', _academicStanding),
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
                    'This is an email-address preview. Actual mailbox '
                    'creation and email notification require a configured '
                    'email service.',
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

      if (!mounted || confirmed != true) return;

      // save_ocr_student has a single version; p_form_data carries the extra
      // fields plus academic_standing and an optional enrollee_type override.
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

          // The additional 21 fields are saved through this JSON argument.
          'p_form_data': _buildFormData(),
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
      final savedEnrolleeType = result['enrollee_type']?.toString() ?? '';
      final savedStanding = result['academic_standing']?.toString() ?? '';

      if (generatedEmail.isEmpty) {
        throw Exception(
          'Student data was saved, but no generated email was returned. '
          'Check the student record before retrying.',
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
                'Enrollee type: $savedEnrolleeType '
                '(${_enrolleeTypeLabel(savedEnrolleeType)})',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Academic standing: $savedStanding',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 8),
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
                'Email notification and actual mailbox creation '
                'have not been connected yet.',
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

  // ============================================================
  // NAVIGATION AND HELPERS
  // ============================================================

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
            width: 155,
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

  // ============================================================
  // BUILD
  // ============================================================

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
              const SizedBox(height: 12),

              if (_aiExtractionUsed) ...[
                _buildAiReviewBanner(),
                const SizedBox(height: 12),
              ],

              Expanded(
                child:
                    SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: 4),
                      child:
                          Column(
                            children:
                                [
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
                                  _buildClassificationCard(),
                                  _buildSection(
                                    'Financing Information',
                                    Icons.account_balance_wallet_outlined,
                                    ['financier_name', 'financier_contact'],
                                  ),
                                  _buildSection(
                                    'Father and Mother Information',
                                    Icons.family_restroom_rounded,
                                    [
                                      'father_name',
                                      'father_occupation',
                                      'mother_name',
                                      'mother_occupation',
                                    ],
                                  ),
                                  _buildSection(
                                    'Parents’ Permanent Address',
                                    Icons.home_outlined,
                                    [
                                      'parents_street',
                                      'parents_purok',
                                      'parents_barangay',
                                      'parents_town',
                                      'parents_province',
                                      'parents_contact_number',
                                    ],
                                  ),
                                  _buildSection(
                                    'Emergency Contact Information',
                                    Icons.contact_emergency_outlined,
                                    [
                                      'emergency_contact_name',
                                      'emergency_relationship',
                                      'emergency_street',
                                      'emergency_purok',
                                      'emergency_barangay',
                                      'emergency_town',
                                      'emergency_province',
                                      'emergency_contact_number',
                                    ],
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
                                  _buildSection(
                                    'Last School Attended',
                                    Icons.account_balance_outlined,
                                    [
                                      'last_school_attended',
                                      'last_school_address',
                                      'last_school_year',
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

  // ============================================================
  // GEMINI AI REVIEW BANNER
  // ============================================================

  Widget _buildAiReviewBanner() {
    final hasUncertainFields = _aiUncertainFields.isNotEmpty;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3E0),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFFCC80)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.auto_awesome_rounded,
                color: Color(0xFFE65100),
                size: 20,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Gemini AI Extraction',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: Color(0xFFE65100),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            hasUncertainFields
                ? '${_aiUncertainFields.length} field(s) need additional checking.'
                : 'AI extraction completed. Please review every field.',
            style: const TextStyle(fontSize: 12, color: Color(0xFF795548)),
          ),
          if (_aiUncertainFields.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text(
              'Fields flagged by Gemini:',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11.5),
            ),
            const SizedBox(height: 4),
            Text(
              _aiUncertainFields
                  .map((key) => _fieldLabels[key] ?? key)
                  .join(', '),
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF795548)),
            ),
          ],
          if (_aiNotes.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text(
              'AI Notes:',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11.5),
            ),
            const SizedBox(height: 4),
            ..._aiNotes.map(
              (note) => Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '• $note',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF795548),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          const Text(
            'AI results are suggestions, not verified student records. '
            'The registrar must check all information before saving.',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: Color(0xFF795548),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // SECTION
  // ============================================================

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
          ...fields.map(_buildEditableField),
        ],
      ),
    );
  }

  // ============================================================
  // GENERATED EMAIL CARD
  // ============================================================

  // ============================================================
  // ENROLLMENT CLASSIFICATION CARD
  // ============================================================

  static String _enrolleeTypeLabel(String type) => switch (type) {
    'New' => 'freshman / first-time enrollee',
    'Old' => 'continuing student',
    'Transferee' => 'from another school',
    'Returnee' => 'returning after a break',
    _ => 'not yet detected',
  };

  Widget _buildClassificationCard() {
    final colors = Theme.of(context).colorScheme;
    final isOverridden =
        _enrolleeOverride != null && _enrolleeOverride != _autoEnrolleeType;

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
              const Icon(
                Icons.how_to_reg_outlined,
                color: _brandGreen,
                size: 20,
              ),
              const SizedBox(width: 9),
              const Expanded(
                child: Text(
                  'Enrollment Classification',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
              ),
              IconButton(
                tooltip: 'Detect again',
                onPressed: _isClassifying || _isSaving
                    ? null
                    : _classifyEnrollee,
                icon: _isClassifying
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFE8F5E9),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _autoEnrolleeType == null
                      ? 'Detected: —'
                      : 'Detected: $_autoEnrolleeType '
                            '(${_enrolleeTypeLabel(_autoEnrolleeType!)})',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: Color(0xFF1B5E20),
                  ),
                ),
                if (_enrolleeReason != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    _enrolleeReason!,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Colors.black54,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: ValueKey('enrollee-$_enrolleeType'),
            initialValue: _enrolleeType.isEmpty ? null : _enrolleeType,
            decoration: InputDecoration(
              labelText: 'Enrollee Type',
              helperText: isOverridden
                  ? 'Changed by registrar (detected: $_autoEnrolleeType)'
                  : 'Change only if the detection is wrong.',
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            items: _enrolleeTypes
                .map(
                  (type) => DropdownMenuItem(
                    value: type,
                    child: Text('$type — ${_enrolleeTypeLabel(type)}'),
                  ),
                )
                .toList(),
            onChanged: _isSaving
                ? null
                : (value) => setState(() {
                    _enrolleeOverride = value == _autoEnrolleeType
                        ? null
                        : value;
                  }),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _academicStanding,
            decoration: InputDecoration(
              labelText: 'Academic Standing',
              helperText:
                  'Irregular: has back subjects or a non-standard load.',
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            items: const [
              DropdownMenuItem(value: 'Regular', child: Text('Regular')),
              DropdownMenuItem(value: 'Irregular', child: Text('Irregular')),
            ],
            onChanged: _isSaving
                ? null
                : (value) =>
                      setState(() => _academicStanding = value ?? 'Regular'),
          ),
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
            'Generated from the student name and ID. '
            'Actual mailbox creation requires a configured email service.',
            style: TextStyle(fontSize: 11, color: Colors.black54),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // HEADER CARD
  // ============================================================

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
                  'Check and correct all information before saving. '
                  'Recognized text lines: ${_ocrRegions.length}. '
                  'Please verify every field.',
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

  // ============================================================
  // ERROR BANNER
  // ============================================================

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

  // ============================================================
  // ACTION BUTTONS
  // ============================================================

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

  // ============================================================
  // EDITABLE FIELD
  // ============================================================

  Widget _buildEditableField(String key) {
    final colors = Theme.of(context).colorScheme;
    final controller = _c(key);
    final isEmpty = controller.text.trim().isEmpty;

    final needsReview =
        !_aiExtractionUsed || _aiUncertainFields.contains(key) || isEmpty;

    final keyboardType = switch (key) {
      'email' => TextInputType.emailAddress,
      'contact_number' ||
      'financier_contact' ||
      'parents_contact_number' ||
      'emergency_contact_number' => TextInputType.phone,
      'date_of_birth' || 'date_enrolled' => TextInputType.datetime,
      _ => TextInputType.text,
    };

    final isEmail = key == 'email';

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
              _reviewStatusChip(key),
            ],
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: controller,
            keyboardType: keyboardType,
            textCapitalization: isEmail
                ? TextCapitalization.none
                : TextCapitalization.words,
            onChanged: (_) {
              setState(() {
                _saveError = null;
              });

              if (_classificationKeys.contains(key)) {
                _classifyDebounce?.cancel();
                _classifyDebounce = Timer(
                  const Duration(milliseconds: 700),
                  () {
                    if (mounted) _classifyEnrollee();
                  },
                );
              }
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
              fillColor: needsReview
                  ? Colors.orange.shade50
                  : Colors.grey.shade50,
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

  // ============================================================
  // FIELD REVIEW STATUS
  // ============================================================

  Widget _reviewStatusChip(String key) {
    final isEmpty = _c(key).text.trim().isEmpty;

    final needsReview =
        !_aiExtractionUsed || _aiUncertainFields.contains(key) || isEmpty;

    final label = !_aiExtractionUsed
        ? 'Manual check'
        : needsReview
        ? 'Needs review'
        : 'AI extracted';

    final background = needsReview
        ? const Color(0xFFFFF3E0)
        : const Color(0xFFE8F5E9);

    final foreground = needsReview
        ? const Color(0xFFE65100)
        : const Color(0xFF2E7D32);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            needsReview
                ? Icons.warning_amber_rounded
                : Icons.auto_awesome_rounded,
            size: 11,
            color: foreground,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }
}
