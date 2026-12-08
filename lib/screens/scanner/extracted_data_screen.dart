import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/enrollment_parser_service.dart';
import '../../models/parsed_student_data.dart';
import '../../widgets/app_alerts.dart';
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

  // Collapsible sections: only the ones with something to fix start open.
  final Set<String> _openSections = {};
  bool _showOnlyToCheck = false;
  bool _showAiDetails = false;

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

  // Fields that must be filled before saving. They are marked with * and
  // show "Required" under the box while empty.
  static const Set<String> _requiredFields = {
    'student_id',
    'first_name',
    'last_name',
    'course',
    'year_level',
    'semester',
    'school_year',
    'email',
  };

  // The form, grouped. Full name is built from the name parts, so it is
  // shown as a preview instead of a separate box to fill.
  static const List<(String, IconData, List<String>)> _sections = [
    (
      'Student Information',
      Icons.badge_outlined,
      ['student_id', 'first_name', 'middle_name', 'last_name'],
    ),
    (
      'Personal Information',
      Icons.person_outline_rounded,
      [
        'email',
        'contact_number',
        'date_of_birth',
        'sex',
        'civil_status',
        'religion',
        'place_of_birth',
        'spouse_name',
      ],
    ),
    (
      'Enrollment Information',
      Icons.school_outlined,
      ['date_enrolled', 'course', 'year_level', 'semester', 'school_year'],
    ),
    (
      'Financing Information',
      Icons.account_balance_wallet_outlined,
      ['financier_name', 'financier_contact'],
    ),
    (
      'Father and Mother',
      Icons.family_restroom_rounded,
      ['father_name', 'father_occupation', 'mother_name', 'mother_occupation'],
    ),
    (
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
    (
      'Emergency Contact',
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
    (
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
    (
      'Last School Attended',
      Icons.account_balance_outlined,
      ['last_school_attended', 'last_school_address', 'last_school_year'],
    ),
  ];

  @override
  void initState() {
    super.initState();
    _initializeData();
    _openSectionsThatNeedChecking();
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

    // Apply Gemini values to the matching controllers. When Gemini ran, its
    // answer wins even when it is empty: a blank on the form stays blank
    // instead of keeping text the OCR parser took from a nearby line.
    for (final key in _controllers.keys) {
      final aiKey = _fieldAliases[key] ?? key;

      if (_aiExtractionUsed || _aiFields.containsKey(aiKey)) {
        _controllers[key]!.text = _aiFields[aiKey] ?? '';
      }
    }

    _clearSuspiciousMiddleName();
    _syncFullName();

    _isLoading = false;
  }

  // A middle name that repeats the first or last name, or is a form label,
  // was picked up from the wrong box. Clear it and ask the registrar.
  void _clearSuspiciousMiddleName() {
    final middle = _value('middle_name').toLowerCase();
    if (middle.isEmpty) return;

    final first = _value('first_name').toLowerCase();
    final last = _value('last_name').toLowerCase();

    final looksWrong =
        middle == first ||
        middle == last ||
        middle == '$first $last' ||
        middle.contains('name') ||
        RegExp(r'^(n/?a|none|-+)$').hasMatch(middle);

    if (looksWrong) {
      _c('middle_name').clear();
      _aiUncertainFields.add('middle_name');
    }
  }

  // Full name = Given + Middle + Family, always in step with the parts.
  void _syncFullName() {
    _c('full_name').text = [
      _value('first_name'),
      _value('middle_name'),
      _value('last_name'),
    ].where((part) => part.isNotEmpty).join(' ');
  }

  // ============================================================
  // FIELD CHECKS
  // ============================================================

  String? _fieldError(String key) {
    final value = _value(key);

    if (value.isEmpty) {
      return _requiredFields.contains(key) ? 'Required' : null;
    }

    if (key == 'student_id' && !RegExp(r'^\d{2}-\d{4}$').hasMatch(value)) {
      return 'Use the Medina format YY-NNNN, e.g. 26-0199';
    }

    if (key == 'email' && !_isValidEmail(value)) {
      return 'Enter a valid email address';
    }

    return null;
  }

  bool _needsCheck(String key) =>
      _fieldError(key) != null || _aiUncertainFields.contains(key);

  int _sectionCheckCount(List<String> fields) =>
      fields.where(_needsCheck).length;

  void _openSectionsThatNeedChecking() {
    for (final (title, _, fields) in _sections) {
      if (_sectionCheckCount(fields) > 0) _openSections.add(title);
    }

    if (_openSections.isEmpty) _openSections.add(_sections.first.$1);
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

  // Checks every field at once. Problems are shown under each field, not
  // one at a time at the bottom of the screen.
  bool _validateRequiredFields() {
    final problems = _fieldLabels.keys.where((k) => _fieldError(k) != null);

    if (problems.isEmpty) return true;

    setState(() {
      _showOnlyToCheck = false;
      for (final (title, _, fields) in _sections) {
        if (fields.any(problems.contains)) _openSections.add(title);
      }
    });

    final count = problems.length;
    showQuickToast(
      context,
      '$count field${count == 1 ? '' : 's'} still need'
      '${count == 1 ? 's' : ''} attention. They are marked in red.',
      isError: true,
    );

    return false;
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
    FocusScope.of(context).unfocus();
    _syncFullName();
    _updateData();

    if (!_validateRequiredFields()) return;

    setState(() => _isSaving = true);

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
                    'Check the details before saving. Blank fields are not '
                    'listed.',
                    style: TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 12),
                  ..._fieldLabels.entries
                      .where((entry) => _value(entry.key).isNotEmpty)
                      .map(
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
                  Text(
                    'The student signs up in the app with '
                    '${_value('email')}. The verification code is sent '
                    'to this email.',
                    style: const TextStyle(fontSize: 11.5),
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

      final profileLinked = result['profile_linked'] == true;
      final savedEnrolleeType = result['enrollee_type']?.toString() ?? '';
      final savedStanding = result['academic_standing']?.toString() ?? '';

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
              Text(
                '${_parsedData.fullName} (${_parsedData.studentId})',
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
                'Email for login details: ${_parsedData.email}',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 8),
              Text(
                profileLinked
                    ? 'An existing student account was linked.'
                    : 'The account is ready. Send the login details from '
                          'Student Accounts.',
                style: const TextStyle(fontSize: 12),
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
      // Saving failed: this matters, so it is a pop-up.
      if (mounted) {
        final message = e is PostgrestException
            ? e.message
            : e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');

        await showAppAlert(
          context,
          title: 'Student record not saved',
          message: message,
          kind: AlertKind.error,
        );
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

              _buildFilterBar(),
              const SizedBox(height: 8),

              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Column(
                    children: [
                      for (final (title, icon, fields) in _sections) ...[
                        _buildSection(title, icon, fields),
                        // The enrollee type card belongs with enrollment.
                        if (title == 'Enrollment Information' &&
                            !_showOnlyToCheck)
                          _buildClassificationCard(),
                      ],
                      if (_showOnlyToCheck &&
                          _sections.every(
                            (section) => _sectionCheckCount(section.$3) == 0,
                          ))
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Nothing left to check. Tap Confirm & Save.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 8),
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

  // One short line; the AI notes are behind "Details".
  Widget _buildAiReviewBanner() {
    final flagged = _aiUncertainFields.length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3E0),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFFCC80)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                color: Color(0xFFE65100),
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  flagged == 0
                      ? 'Filled by Gemini AI. Please check before saving.'
                      : 'Filled by Gemini AI. $flagged field'
                            '${flagged == 1 ? ' is' : 's are'} marked "Check".',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF795548),
                  ),
                ),
              ),
              if (_aiNotes.isNotEmpty)
                TextButton(
                  onPressed: () =>
                      setState(() => _showAiDetails = !_showAiDetails),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFE65100),
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(_showAiDetails ? 'Hide' : 'Details'),
                ),
            ],
          ),
          if (_showAiDetails)
            Padding(
              padding: const EdgeInsets.fromLTRB(26, 2, 8, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final note in _aiNotes)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        '• $note',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF795548),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ============================================================
  // FILTER BAR
  // ============================================================

  Widget _buildFilterBar() {
    final toCheck = _fieldLabels.keys.where(_needsCheck).length;

    return Row(
      children: [
        Expanded(
          child: Text(
            toCheck == 0
                ? 'All required fields are filled.'
                : '$toCheck field${toCheck == 1 ? '' : 's'} to check',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: toCheck == 0 ? _brandGreen : const Color(0xFFC62828),
            ),
          ),
        ),
        FilterChip(
          label: const Text('Only fields to check'),
          labelStyle: const TextStyle(fontSize: 11.5),
          selected: _showOnlyToCheck,
          visualDensity: VisualDensity.compact,
          onSelected: (value) => setState(() => _showOnlyToCheck = value),
        ),
        IconButton(
          tooltip: 'Expand or collapse all',
          visualDensity: VisualDensity.compact,
          onPressed: () => setState(() {
            if (_openSections.length == _sections.length) {
              _openSections.clear();
            } else {
              _openSections.addAll(_sections.map((section) => section.$1));
            }
          }),
          icon: Icon(
            _openSections.length == _sections.length
                ? Icons.unfold_less_rounded
                : Icons.unfold_more_rounded,
          ),
        ),
      ],
    );
  }

  // ============================================================
  // SECTION
  // ============================================================

  Widget _buildSection(String title, IconData icon, List<String> fields) {
    final colors = Theme.of(context).colorScheme;
    final toCheck = _sectionCheckCount(fields);

    final visibleFields = _showOnlyToCheck
        ? fields.where(_needsCheck).toList()
        : fields;

    if (visibleFields.isEmpty) return const SizedBox.shrink();

    final isOpen = _showOnlyToCheck || _openSections.contains(title);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: toCheck > 0
              ? colors.error.withAlpha(110)
              : colors.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: _showOnlyToCheck
                ? null
                : () => setState(() {
                    if (!_openSections.remove(title)) _openSections.add(title);
                  }),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
              child: Row(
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
                  if (toCheck > 0)
                    _chip(
                      '$toCheck to check',
                      const Color(0xFFFFEBEE),
                      const Color(0xFFC62828),
                    )
                  else
                    const Icon(
                      Icons.check_circle_rounded,
                      color: _brandGreen,
                      size: 18,
                    ),
                  if (!_showOnlyToCheck)
                    Icon(
                      isOpen
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      color: colors.outline,
                    ),
                ],
              ),
            ),
          ),
          if (isOpen)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ...visibleFields.map(_buildEditableField),
                  if (title == 'Student Information' && !_showOnlyToCheck)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        'Full name: ${_value('full_name').isEmpty ? '—' : _value('full_name')}',
                        style: TextStyle(fontSize: 12, color: colors.outline),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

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
    final error = _fieldError(key);
    final flagged = _aiUncertainFields.contains(key);
    final isRequired = _requiredFields.contains(key);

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

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboardType,
        textCapitalization: isEmail
            ? TextCapitalization.none
            : TextCapitalization.words,
        onChanged: (_) {
          setState(() {
            // Once edited by the registrar, the AI warning is resolved.
            _aiUncertainFields.remove(key);
            if (const {
              'first_name',
              'middle_name',
              'last_name',
            }.contains(key)) {
              _syncFullName();
            }
          });

          if (_classificationKeys.contains(key)) {
            _classifyDebounce?.cancel();
            _classifyDebounce = Timer(const Duration(milliseconds: 700), () {
              if (mounted) _classifyEnrollee();
            });
          }
        },
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        decoration: InputDecoration(
          isDense: true,
          labelText: isRequired ? '${_fieldLabels[key]} *' : _fieldLabels[key],
          helperText: isEmail && error == null
              ? 'The student signs up with this email.'
              : (flagged && error == null
                    ? 'Gemini was unsure. Please compare with the form.'
                    : null),
          helperStyle: TextStyle(
            fontSize: 11,
            color: flagged ? const Color(0xFFE65100) : colors.outline,
          ),
          errorText: error,
          suffixIcon: _statusIcon(key),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 12,
          ),
          filled: true,
          fillColor: flagged ? Colors.orange.shade50 : Colors.grey.shade50,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(
              color: flagged ? Colors.orange.shade300 : colors.outlineVariant,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: _brandGreen, width: 1.5),
          ),
        ),
      ),
    );
  }

  // ============================================================
  // FIELD STATUS
  // ============================================================

  // Small icon inside the box: AI-filled (green) or AI-unsure (orange).
  Widget? _statusIcon(String key) {
    if (_fieldError(key) != null) return null;

    if (_aiUncertainFields.contains(key)) {
      return const Tooltip(
        message: 'Check: Gemini was unsure',
        child: Icon(
          Icons.warning_amber_rounded,
          size: 18,
          color: Color(0xFFE65100),
        ),
      );
    }

    if (_aiExtractionUsed && _value(key).isNotEmpty) {
      return const Tooltip(
        message: 'Filled by Gemini AI',
        child: Icon(
          Icons.auto_awesome_rounded,
          size: 16,
          color: Color(0xFF2E7D32),
        ),
      );
    }

    return null;
  }

  Widget _chip(String label, Color background, Color foreground) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: foreground,
        ),
      ),
    );
  }
}
