import 'package:flutter/material.dart';

/// The four student types, keyed by students.student_category.
///
/// Current  = enrolled, with a form for this term ('Student')
/// Inactive = was enrolled, no form for this term yet
/// Alumni   = graduated
/// Former   = dropped or transferred out
class StudentTypes {
  StudentTypes._();

  /// Filter order on staff pages.
  static const List<String> categories = [
    'Student',
    'Inactive',
    'Alumni',
    'Former',
  ];

  /// Short name: 'Current', 'Inactive', 'Alumni', 'Former'.
  static String label(String? category) => switch (category) {
    'Inactive' => 'Inactive',
    'Alumni' => 'Alumni',
    'Former' => 'Former',
    _ => 'Current',
  };

  /// Why a student is in this group.
  static String reason(String? category) => switch (category) {
    'Inactive' =>
      'Was enrolled before, but no enrollment form for this semester is on '
          'file yet.',
    'Alumni' => 'Marked Graduated on the Graduates page.',
    'Former' => 'Marked Dropped or Transferred Out by the Registrar.',
    _ => 'Enrolled, with an enrollment form for this semester on file.',
  };

  /// Chip background and text colours.
  static (Color, Color) colors(String? category) => switch (category) {
    'Inactive' => (const Color(0xFFE6EEF6), const Color(0xFF2E4A66)),
    'Alumni' => (const Color(0xFFFCEBC4), const Color(0xFF6B4600)),
    'Former' => (const Color(0xFFE3E8EC), const Color(0xFF36424B)),
    _ => (const Color(0xFFDCEFE4), const Color(0xFF004D26)),
  };
}

/// A small coloured type label; hold it to see why the student is in
/// that group.
class StudentTypeChip extends StatelessWidget {
  const StudentTypeChip(this.category, {super.key});

  final String? category;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = StudentTypes.colors(category);
    return Tooltip(
      message: StudentTypes.reason(category),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          StudentTypes.label(category),
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: fg,
          ),
        ),
      ),
    );
  }
}
