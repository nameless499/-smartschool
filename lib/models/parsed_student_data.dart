class ParsedStudentData {
  // ============================================================
  // CORE INFORMATION
  // ============================================================

  final String studentId;
  final String fullName;
  final String course;
  final String yearLevel;
  final String semester;
  final String schoolYear;

  // ============================================================
  // PERSONAL INFORMATION
  // ============================================================

  final String firstName;
  final String middleName;
  final String lastName;
  final String dateOfBirth;
  final String sex;
  final String civilStatus;
  final String religion;
  final String placeOfBirth;
  final String contactNumber;
  final String email;
  final String spouseName;

  // ============================================================
  // ENROLLMENT
  // ============================================================

  final String dateEnrolled;

  // ============================================================
  // FINANCIAL INFORMATION
  // ============================================================

  final String financierName;
  final String financierContact;

  // ============================================================
  // FATHER INFORMATION
  // ============================================================

  final String fatherName;
  final String fatherOccupation;

  // ============================================================
  // MOTHER INFORMATION
  // ============================================================

  final String motherName;
  final String motherOccupation;

  // ============================================================
  // PARENTS' PERMANENT ADDRESS
  // ============================================================

  final String parentsStreet;
  final String parentsPurok;
  final String parentsBarangay;
  final String parentsTown;
  final String parentsProvince;
  final String parentsContactNumber;

  // ============================================================
  // EMERGENCY CONTACT
  // ============================================================

  final String emergencyContactName;
  final String emergencyRelationship;
  final String emergencyStreet;
  final String emergencyPurok;
  final String emergencyBarangay;
  final String emergencyTown;
  final String emergencyProvince;
  final String emergencyContactNumber;

  // ============================================================
  // PRELIMINARY EDUCATION
  // ============================================================

  final String elementarySchool;
  final String elementaryAddress;
  final String elementaryYear;

  final String juniorHighSchool;
  final String juniorHighAddress;
  final String juniorHighYear;

  final String seniorHighSchool;
  final String seniorHighAddress;
  final String seniorHighYear;

  // ============================================================
  // TRANSFER STUDENT
  // ============================================================

  final String lastSchoolAttended;
  final String lastSchoolAddress;
  final String lastSchoolYear;

  // ============================================================
  // CONFIDENCE FLAGS
  // ============================================================

  final bool studentIdConfident;
  final bool fullNameConfident;
  final bool courseConfident;
  final bool yearLevelConfident;
  final bool semesterConfident;
  final bool schoolYearConfident;

  const ParsedStudentData({
    // Core
    required this.studentId,
    required this.fullName,
    required this.course,
    required this.yearLevel,
    required this.semester,
    required this.schoolYear,

    // Personal
    this.firstName = '',
    this.middleName = '',
    this.lastName = '',
    this.dateOfBirth = '',
    this.sex = '',
    this.civilStatus = '',
    this.religion = '',
    this.placeOfBirth = '',
    this.contactNumber = '',
    this.email = '',
    this.spouseName = '',

    // Enrollment
    this.dateEnrolled = '',

    // Financial
    this.financierName = '',
    this.financierContact = '',

    // Father
    this.fatherName = '',
    this.fatherOccupation = '',

    // Mother
    this.motherName = '',
    this.motherOccupation = '',

    // Parents' address
    this.parentsStreet = '',
    this.parentsPurok = '',
    this.parentsBarangay = '',
    this.parentsTown = '',
    this.parentsProvince = '',
    this.parentsContactNumber = '',

    // Emergency contact
    this.emergencyContactName = '',
    this.emergencyRelationship = '',
    this.emergencyStreet = '',
    this.emergencyPurok = '',
    this.emergencyBarangay = '',
    this.emergencyTown = '',
    this.emergencyProvince = '',
    this.emergencyContactNumber = '',

    // Education
    this.elementarySchool = '',
    this.elementaryAddress = '',
    this.elementaryYear = '',
    this.juniorHighSchool = '',
    this.juniorHighAddress = '',
    this.juniorHighYear = '',
    this.seniorHighSchool = '',
    this.seniorHighAddress = '',
    this.seniorHighYear = '',

    // Transfer student
    this.lastSchoolAttended = '',
    this.lastSchoolAddress = '',
    this.lastSchoolYear = '',

    // Confidence
    this.studentIdConfident = false,
    this.fullNameConfident = false,
    this.courseConfident = false,
    this.yearLevelConfident = false,
    this.semesterConfident = false,
    this.schoolYearConfident = false,
  });

  // ============================================================
  // COPY WITH
  // ============================================================

  ParsedStudentData copyWith({
    String? studentId,
    String? fullName,
    String? course,
    String? yearLevel,
    String? semester,
    String? schoolYear,

    String? firstName,
    String? middleName,
    String? lastName,
    String? dateOfBirth,
    String? sex,
    String? civilStatus,
    String? religion,
    String? placeOfBirth,
    String? contactNumber,
    String? email,
    String? spouseName,

    String? dateEnrolled,

    String? financierName,
    String? financierContact,

    String? fatherName,
    String? fatherOccupation,
    String? motherName,
    String? motherOccupation,

    String? parentsStreet,
    String? parentsPurok,
    String? parentsBarangay,
    String? parentsTown,
    String? parentsProvince,
    String? parentsContactNumber,

    String? emergencyContactName,
    String? emergencyRelationship,
    String? emergencyStreet,
    String? emergencyPurok,
    String? emergencyBarangay,
    String? emergencyTown,
    String? emergencyProvince,
    String? emergencyContactNumber,

    String? elementarySchool,
    String? elementaryAddress,
    String? elementaryYear,

    String? juniorHighSchool,
    String? juniorHighAddress,
    String? juniorHighYear,

    String? seniorHighSchool,
    String? seniorHighAddress,
    String? seniorHighYear,

    String? lastSchoolAttended,
    String? lastSchoolAddress,
    String? lastSchoolYear,

    bool? studentIdConfident,
    bool? fullNameConfident,
    bool? courseConfident,
    bool? yearLevelConfident,
    bool? semesterConfident,
    bool? schoolYearConfident,
  }) {
    return ParsedStudentData(
      studentId: studentId ?? this.studentId,
      fullName: fullName ?? this.fullName,
      course: course ?? this.course,
      yearLevel: yearLevel ?? this.yearLevel,
      semester: semester ?? this.semester,
      schoolYear: schoolYear ?? this.schoolYear,

      firstName: firstName ?? this.firstName,
      middleName: middleName ?? this.middleName,
      lastName: lastName ?? this.lastName,
      dateOfBirth: dateOfBirth ?? this.dateOfBirth,
      sex: sex ?? this.sex,
      civilStatus: civilStatus ?? this.civilStatus,
      religion: religion ?? this.religion,
      placeOfBirth: placeOfBirth ?? this.placeOfBirth,
      contactNumber: contactNumber ?? this.contactNumber,
      email: email ?? this.email,
      spouseName: spouseName ?? this.spouseName,

      dateEnrolled: dateEnrolled ?? this.dateEnrolled,

      financierName: financierName ?? this.financierName,
      financierContact: financierContact ?? this.financierContact,

      fatherName: fatherName ?? this.fatherName,
      fatherOccupation: fatherOccupation ?? this.fatherOccupation,
      motherName: motherName ?? this.motherName,
      motherOccupation: motherOccupation ?? this.motherOccupation,

      parentsStreet: parentsStreet ?? this.parentsStreet,
      parentsPurok: parentsPurok ?? this.parentsPurok,
      parentsBarangay: parentsBarangay ?? this.parentsBarangay,
      parentsTown: parentsTown ?? this.parentsTown,
      parentsProvince: parentsProvince ?? this.parentsProvince,
      parentsContactNumber: parentsContactNumber ?? this.parentsContactNumber,

      emergencyContactName: emergencyContactName ?? this.emergencyContactName,
      emergencyRelationship:
          emergencyRelationship ?? this.emergencyRelationship,
      emergencyStreet: emergencyStreet ?? this.emergencyStreet,
      emergencyPurok: emergencyPurok ?? this.emergencyPurok,
      emergencyBarangay: emergencyBarangay ?? this.emergencyBarangay,
      emergencyTown: emergencyTown ?? this.emergencyTown,
      emergencyProvince: emergencyProvince ?? this.emergencyProvince,
      emergencyContactNumber:
          emergencyContactNumber ?? this.emergencyContactNumber,

      elementarySchool: elementarySchool ?? this.elementarySchool,
      elementaryAddress: elementaryAddress ?? this.elementaryAddress,
      elementaryYear: elementaryYear ?? this.elementaryYear,

      juniorHighSchool: juniorHighSchool ?? this.juniorHighSchool,
      juniorHighAddress: juniorHighAddress ?? this.juniorHighAddress,
      juniorHighYear: juniorHighYear ?? this.juniorHighYear,

      seniorHighSchool: seniorHighSchool ?? this.seniorHighSchool,
      seniorHighAddress: seniorHighAddress ?? this.seniorHighAddress,
      seniorHighYear: seniorHighYear ?? this.seniorHighYear,

      lastSchoolAttended: lastSchoolAttended ?? this.lastSchoolAttended,
      lastSchoolAddress: lastSchoolAddress ?? this.lastSchoolAddress,
      lastSchoolYear: lastSchoolYear ?? this.lastSchoolYear,

      studentIdConfident: studentIdConfident ?? this.studentIdConfident,
      fullNameConfident: fullNameConfident ?? this.fullNameConfident,
      courseConfident: courseConfident ?? this.courseConfident,
      yearLevelConfident: yearLevelConfident ?? this.yearLevelConfident,
      semesterConfident: semesterConfident ?? this.semesterConfident,
      schoolYearConfident: schoolYearConfident ?? this.schoolYearConfident,
    );
  }

  // ============================================================
  // COMPLETENESS
  // ============================================================

  /// Required fields visible on the supplied enrollment form.
  bool get isComplete =>
      studentIdConfident && fullNameConfident && courseConfident;

  /// Academic-period information is tracked separately because
  /// these fields are not visible on the supplied enrollment form.
  bool get hasAcademicPeriodInformation =>
      yearLevel.isNotEmpty && semester.isNotEmpty && schoolYear.isNotEmpty;

  // ============================================================
  // JSON
  // ============================================================

  Map<String, dynamic> toJson() => {
    'student_id': studentId,
    'full_name': fullName,
    'course': course,
    'year_level': yearLevel,
    'semester': semester,
    'school_year': schoolYear,

    'first_name': firstName,
    'middle_name': middleName,
    'last_name': lastName,
    'date_of_birth': dateOfBirth,
    'sex': sex,
    'civil_status': civilStatus,
    'religion': religion,
    'place_of_birth': placeOfBirth,
    'contact_number': contactNumber,
    'email': email.isEmpty ? null : email,
    'spouse_name': spouseName,

    'date_enrolled': dateEnrolled,

    'financier_name': financierName,
    'financier_contact': financierContact,

    'father_name': fatherName,
    'father_occupation': fatherOccupation,
    'mother_name': motherName,
    'mother_occupation': motherOccupation,

    'parents_street': parentsStreet,
    'parents_purok': parentsPurok,
    'parents_barangay': parentsBarangay,
    'parents_town': parentsTown,
    'parents_province': parentsProvince,
    'parents_contact_number': parentsContactNumber,

    'emergency_contact_name': emergencyContactName,
    'emergency_relationship': emergencyRelationship,
    'emergency_street': emergencyStreet,
    'emergency_purok': emergencyPurok,
    'emergency_barangay': emergencyBarangay,
    'emergency_town': emergencyTown,
    'emergency_province': emergencyProvince,
    'emergency_contact_number': emergencyContactNumber,

    'elementary_school': elementarySchool,
    'elementary_address': elementaryAddress,
    'elementary_year': elementaryYear,

    'junior_high_school': juniorHighSchool,
    'junior_high_address': juniorHighAddress,
    'junior_high_year': juniorHighYear,

    'senior_high_school': seniorHighSchool,
    'senior_high_address': seniorHighAddress,
    'senior_high_year': seniorHighYear,

    'last_school_attended': lastSchoolAttended,
    'last_school_address': lastSchoolAddress,
    'last_school_year': lastSchoolYear,
  };
}
