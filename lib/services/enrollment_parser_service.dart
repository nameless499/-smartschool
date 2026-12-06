import '../models/parsed_student_data.dart';

class EnrollmentParserService {
  static ParsedStudentData parse(String rawText) {
    final text = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();

    final lines = text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    // ------------------------------------------------------------
    // HELPERS
    // ------------------------------------------------------------

    String cleanValue(String value) {
      return value
          .replaceAll(RegExp(r'^[\s:;,\-–—|]+'), '')
          .replaceAll(RegExp(r'[\s:;,\-–—|]+$'), '')
          .trim();
    }

    String normalize(String value) {
      return value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    }

    const knownLabels = [
      'student id',
      'student i.d.',
      'date enrolled',
      'course to take',
      'family name',
      'given name',
      'middle name',
      'date of birth',
      'sex',
      'gender',
      'civil status',
      'religion',
      'place of birth',
      'contact no',
      'contact number',
      'email add',
      'email address',
      'name of husband',
      'name of wife',
      'person responsible',
      'elementary school',
      'junior high school',
      'senior high school',
      'last school attended',
      'father',
      'mother',
      'occupation',
      'relationship',
      'permanent address',
      'emergency',
      'street',
      'purok',
      'barangay',
      'province',
      'town',
      'year graduated',
      'address',
    ];

    bool looksLikeLabel(String value) {
      final normalized = normalize(value);

      return knownLabels.any((label) {
        return normalized.startsWith(normalize(label));
      });
    }

    String extractAfter(String pattern) {
      final regex = RegExp(pattern, caseSensitive: false);

      for (int i = 0; i < lines.length; i++) {
        final match = regex.firstMatch(lines[i]);

        if (match == null) continue;

        final sameLine = cleanValue(lines[i].substring(match.end));

        if (sameLine.isNotEmpty && !looksLikeLabel(sameLine)) {
          return sameLine;
        }

        if (i + 1 < lines.length) {
          final next = cleanValue(lines[i + 1]);

          if (next.isNotEmpty && !looksLikeLabel(next)) {
            return next;
          }
        }
      }

      return '';
    }

    String extractBefore(String pattern) {
      final regex = RegExp(pattern, caseSensitive: false);

      for (int i = 0; i < lines.length; i++) {
        final match = regex.firstMatch(lines[i]);

        if (match == null) continue;

        final sameLine = cleanValue(lines[i].substring(0, match.start));

        if (sameLine.isNotEmpty && !looksLikeLabel(sameLine)) {
          return sameLine;
        }

        if (i > 0) {
          final previous = cleanValue(lines[i - 1]);

          if (previous.isNotEmpty && !looksLikeLabel(previous)) {
            return previous;
          }
        }
      }

      return '';
    }

    String extractField(String pattern) {
      final after = extractAfter(pattern);

      if (after.isNotEmpty) return after;

      return extractBefore(pattern);
    }

    List<String> extractAllAfter(String pattern) {
      final regex = RegExp(pattern, caseSensitive: false);
      final results = <String>[];

      for (int i = 0; i < lines.length; i++) {
        final match = regex.firstMatch(lines[i]);

        if (match == null) continue;

        final sameLine = cleanValue(lines[i].substring(match.end));

        if (sameLine.isNotEmpty && !looksLikeLabel(sameLine)) {
          results.add(sameLine);
          continue;
        }

        if (i + 1 < lines.length) {
          final next = cleanValue(lines[i + 1]);

          if (next.isNotEmpty && !looksLikeLabel(next)) {
            results.add(next);
          }
        }
      }

      return results;
    }

    // ------------------------------------------------------------
    // STUDENT ID
    // ------------------------------------------------------------

    String normalizeStudentId(String value) {
      final cleaned = cleanValue(value);

      // Preserve different institutional ID formats.
      // Examples:
      // 22-1001
      // 25-0085
      // 20240087
      // 202304521

      final match = RegExp(
        r'(?<![A-Za-z0-9])(\d{2}\s*[-–—]\s*\d{4}|\d{8,9})(?!\d)',
      ).firstMatch(cleaned);

      if (match == null) return '';

      return match
          .group(1)!
          .replaceAll(RegExp(r'\s+'), '')
          .replaceAll(RegExp(r'[–—]'), '-');
    }

    final studentIdValue = extractField(
      r'Student\s*I\.?\s*D\.?\s*(?:No\.?|Number|#)?',
    );

    final studentId = normalizeStudentId(studentIdValue);

    // ------------------------------------------------------------
    // ENROLLMENT INFORMATION
    // ------------------------------------------------------------

    final dateEnrolled = extractField(r'Date\s*Enrolled');

    final course = extractField(r'Course\s*to\s*Take|Course\s*Applied\s*For');

    // These fields are not printed on the supplied Reg. F-03 form.
    // Do not infer them from unrelated text.
    const yearLevel = '';
    const semester = '';
    const schoolYear = '';

    // ------------------------------------------------------------
    // STUDENT NAME
    // ------------------------------------------------------------

    String lastName = extractBefore(r'Family\s*Name|Last\s*Name');

    String firstName = extractBefore(r'Given\s*Name|First\s*Name');

    String middleName = extractBefore(r'Middle\s*Name');

    if (lastName.isEmpty) {
      lastName = extractAfter(r'Family\s*Name|Last\s*Name');
    }

    if (firstName.isEmpty) {
      firstName = extractAfter(r'Given\s*Name|First\s*Name');
    }

    if (middleName.isEmpty) {
      middleName = extractAfter(r'Middle\s*Name');
    }

    lastName = cleanValue(lastName);
    firstName = cleanValue(firstName);
    middleName = cleanValue(middleName);

    // A blank Middle Name box makes the helpers take the neighbouring
    // line, which holds the other names. Such a value is not a middle name.
    final nameLabelsShareLine = lines.any(
      (line) =>
          RegExp(r'Middle\s*Name', caseSensitive: false).hasMatch(line) &&
          RegExp(
            r'Given\s*Name|First\s*Name|Family\s*Name|Last\s*Name',
            caseSensitive: false,
          ).hasMatch(line),
    );

    final middleLower = middleName.toLowerCase();
    if (middleName.isNotEmpty &&
        (nameLabelsShareLine ||
            middleLower == firstName.toLowerCase() ||
            middleLower == lastName.toLowerCase() ||
            middleLower.contains(firstName.toLowerCase()) &&
                firstName.isNotEmpty ||
            middleLower.contains(lastName.toLowerCase()) &&
                lastName.isNotEmpty)) {
      middleName = '';
    }

    final fullName = [
      firstName,
      middleName,
      lastName,
    ].where((value) => value.isNotEmpty).join(' ');

    // ------------------------------------------------------------
    // PERSONAL INFORMATION
    // ------------------------------------------------------------

    final dob = extractField(r'Date\s*of\s*Birth|Birth\s*Date');

    final sex = extractField(r'\bSex\b|Gender');

    final civilStatus = extractField(r'Civil\s*Status');

    final religion = extractField(r'Religion');

    final placeOfBirth = extractField(r'Place\s*of\s*Birth|Birth\s*Place');

    final email = extractField(r'Email\s*(?:Address|Add\.?)?');

    final spouseName = extractField(
      r'Name\s*of\s*(?:Husband|Wife|Husband\s*/\s*Wife)',
    );

    final contactNumbers = extractAllAfter(r'Contact\s*(?:No\.?|Number)');

    final contactNumber = contactNumbers.isNotEmpty ? contactNumbers.first : '';

    // ------------------------------------------------------------
    // FINANCIAL INFORMATION
    // ------------------------------------------------------------

    final financierName = extractField(
      r'Person\s*Responsible\s*(?:to|for)\s*Finance(?:\s*your\s*Education)?',
    );

    final financierContact = contactNumbers.length > 1 ? contactNumbers[1] : '';

    // ------------------------------------------------------------
    // PRELIMINARY EDUCATION
    // ------------------------------------------------------------

    final elemSchool = extractBefore(r'Elementary\s*School');

    final elemAddress = extractAfter(r'Elementary\s*School\s*Address');

    final elemYear = extractAfter(r'Elementary\s*School.*?Year\s*Graduated');

    final jhsSchool = extractBefore(r'Junior\s*High\s*School');

    final jhsAddress = extractAfter(r'Junior\s*High\s*School\s*Address');

    final jhsYear = extractAfter(r'Junior\s*High\s*School.*?Year\s*Graduated');

    final shsSchool = extractBefore(r'Senior\s*High\s*School');

    final shsAddress = extractAfter(r'Senior\s*High\s*School\s*Address');

    final shsYear = extractAfter(r'Senior\s*High\s*School.*?Year\s*Graduated');

    // ------------------------------------------------------------
    // CONFIDENCE CHECKS
    // ------------------------------------------------------------

    final bool idConfident = RegExp(
      r'^(?:\d{2}-\d{4}|\d{8,9})$',
    ).hasMatch(studentId);

    final bool nameConfident = firstName.isNotEmpty && lastName.isNotEmpty;

    final bool courseConfident = course.isNotEmpty;

    // These values are not available on the supplied enrollment form.
    const bool yearLevelConfident = false;
    const bool semesterConfident = false;
    const bool schoolYearConfident = false;

    // ------------------------------------------------------------
    // RETURN PARSED DATA
    // ------------------------------------------------------------

    return ParsedStudentData(
      studentId: studentId,
      fullName: fullName,
      course: course,

      yearLevel: yearLevel,
      semester: semester,
      schoolYear: schoolYear,

      firstName: firstName,
      middleName: middleName,
      lastName: lastName,

      dateOfBirth: dob,
      sex: sex,
      civilStatus: civilStatus,
      religion: religion,
      placeOfBirth: placeOfBirth,
      contactNumber: contactNumber,
      email: email,
      spouseName: spouseName,

      dateEnrolled: dateEnrolled,

      financierName: financierName,
      financierContact: financierContact,

      elementarySchool: elemSchool,
      elementaryAddress: elemAddress,
      elementaryYear: elemYear,

      juniorHighSchool: jhsSchool,
      juniorHighAddress: jhsAddress,
      juniorHighYear: jhsYear,

      seniorHighSchool: shsSchool,
      seniorHighAddress: shsAddress,
      seniorHighYear: shsYear,

      studentIdConfident: idConfident,
      fullNameConfident: nameConfident,
      courseConfident: courseConfident,
      yearLevelConfident: yearLevelConfident,
      semesterConfident: semesterConfident,
      schoolYearConfident: schoolYearConfident,
    );
  }
}
