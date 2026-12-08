import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/student_account_service.dart';

class StudentDetailScreen extends StatefulWidget {
  final Map<String, dynamic> student;
  const StudentDetailScreen({super.key, required this.student});

  @override
  State<StudentDetailScreen> createState() => _StudentDetailScreenState();
}

class _StudentDetailScreenState extends State<StudentDetailScreen> {
  late Map<String, dynamic> _student;

  static const Color _brandGreen = Color(0xFF006633);
  static const Color _brandGreenDark = Color(0xFF004D26);
  static const Color _bgColor = Color(0xFFF3F7F5);

  static final RegExp _emailPattern = RegExp(
    r'^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$',
  );

  bool _savingEmail = false;

  @override
  void initState() {
    super.initState();
    _student = Map.from(widget.student);
  }

  @override
  Widget build(BuildContext context) {
    final name = _student['full_name'] ?? 'Unknown Student';
    final enrollmentStatus =
        _student['enrollment_status'] ?? _student['status'] ?? 'Enrolled';
    final status = switch (enrollmentStatus) {
      'Graduated' => 'Alumni',
      'Transferred Out' || 'Dropped' => 'Former Student ($enrollmentStatus)',
      _ => enrollmentStatus,
    };
    final isDesktop = MediaQuery.of(context).size.width > 800;

    return Scaffold(
      backgroundColor: _bgColor,
      // 👇 Removed extendBodyBehindAppBar to fix layout gaps
      appBar: AppBar(
        title: Text(
          'Student Profile',
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.w600,
            color: _brandGreenDark,
          ),
        ),
        backgroundColor: _bgColor,
        elevation: 0,
        centerTitle: true,
        iconTheme: const IconThemeData(color: _brandGreenDark),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.pop(),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 800),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ==========================================
                  // 1. HEADER CARD (Avatar + Name + Status)
                  // ==========================================
                  Container(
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
                          : [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.03),
                                blurRadius: 15,
                                offset: const Offset(0, 5),
                              ),
                            ],
                    ),
                    child: Column(
                      children: [
                        // Avatar with outer ring
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _brandGreen.withValues(alpha: 0.1),
                          ),
                          child: CircleAvatar(
                            radius: 50,
                            backgroundColor: _brandGreenDark,
                            child: Text(
                              name.isNotEmpty ? name[0].toUpperCase() : '?',
                              style: GoogleFonts.poppins(
                                fontSize: 40,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          name,
                          style: GoogleFonts.poppins(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            color: _brandGreenDark,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Student ID: ${_student['student_id'] ?? 'N/A'}',
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            color: Colors.grey.shade600,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 16),
                        // Status Pill
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: status.toLowerCase() == 'enrolled'
                                ? _brandGreen.withValues(alpha: 0.1)
                                : Colors.orange.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: status.toLowerCase() == 'enrolled'
                                  ? _brandGreen.withValues(alpha: 0.3)
                                  : Colors.orange.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Text(
                            status.toUpperCase(),
                            style: GoogleFonts.poppins(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: status.toLowerCase() == 'enrolled'
                                  ? _brandGreen
                                  : Colors.orange.shade800,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // ==========================================
                  // 2. ACADEMIC INFORMATION
                  // ==========================================
                  _buildSection('Academic Information', Icons.school_rounded, [
                    _buildRow('Course', _student['course']),
                    _buildRow('Year Level', _student['year_level']),
                    _buildRow('Semester', _student['semester']),
                    _buildRow('School Year', _student['school_year']),
                    _buildRow('Date Enrolled', _student['date_enrolled']),
                    _buildRow(
                      'Category',
                      const {
                            'Student': 'Current Student',
                            'Inactive': 'Inactive Student',
                            'Alumni': 'Alumni',
                            'Former': 'Former Student',
                          }[_student['student_category']] ??
                          _student['student_category'],
                    ),
                    _buildRow('Enrollment Status', enrollmentStatus),
                    _buildRow(
                      'Academic Standing',
                      _student['academic_standing'],
                    ),
                    _buildRow('Enrollee Type', _student['enrollee_type']),
                    if (enrollmentStatus == 'Graduated')
                      _buildRow('Year Graduated', _student['year_graduated']),
                  ]),

                  // ==========================================
                  // 3. PERSONAL INFORMATION
                  // ==========================================
                  _buildSection('Personal Information', Icons.person_rounded, [
                    _buildRow('First Name', _student['first_name']),
                    _buildRow('Middle Name', _student['middle_name']),
                    _buildRow('Last Name', _student['last_name']),
                    _buildRow('Date of Birth', _student['date_of_birth']),
                    _buildRow('Sex', _student['sex']),
                    _buildRow('Civil Status', _student['civil_status']),
                    _buildRow('Religion', _student['religion']),
                    _buildRow('Place of Birth', _student['place_of_birth']),
                    _buildRow('Contact No.', _student['contact_number']),
                    ..._buildEmailRows(),
                    _buildRow('Spouse Name', _student['spouse_name']),
                  ]),

                  // ==========================================
                  // 4. FINANCIAL INFORMATION
                  // ==========================================
                  _buildSection(
                    'Financial Information',
                    Icons.payments_rounded,
                    [
                      _buildRow('Financier Name', _student['financier_name']),
                      _buildRow(
                        'Financier Contact',
                        _student['financier_contact'],
                      ),
                    ],
                  ),

                  // ==========================================
                  // 5. EDUCATIONAL BACKGROUND
                  // ==========================================
                  _buildSection(
                    'Educational Background',
                    Icons.history_edu_rounded,
                    [
                      _buildSubHeader('Elementary'),
                      _buildRow('School', _student['elementary_school']),
                      _buildRow('Address', _student['elementary_address']),
                      _buildRow(
                        'Year Graduated',
                        _student['elementary_graduate'] ??
                            _student['elementary_year'],
                      ),

                      _buildSubHeader('Junior High School'),
                      _buildRow('School', _student['junior_high_school']),
                      _buildRow('Address', _student['junior_high_address']),
                      _buildRow(
                        'Year Graduated',
                        _student['junior_high_graduate'] ??
                            _student['junior_high_year'],
                      ),

                      _buildSubHeader('Senior High School'),
                      _buildRow('School', _student['senior_high_school']),
                      _buildRow('Address', _student['senior_high_address']),
                      _buildRow(
                        'Year Graduated',
                        _student['senior_high_graduate'] ??
                            _student['senior_high_year'],
                      ),
                    ],
                  ),

                  const SizedBox(height: 40),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ==========================================
  // Helper Widget for Sections
  // ==========================================
  Widget _buildSection(String title, IconData icon, List<Widget> children) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: _brandGreen.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: _brandGreen, size: 18),
              ),
              const SizedBox(width: 12),
              Text(
                title,
                style: GoogleFonts.poppins(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: _brandGreenDark,
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Divider(height: 1, color: Color(0xFFEEEEEE)),
          ),
          ...children,
        ],
      ),
    );
  }

  // ==========================================
  // Helper Widget for Sub Headers (e.g., Elementary)
  // ==========================================
  Widget _buildSubHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(
        title,
        style: GoogleFonts.poppins(
          fontSize: 13,
          fontWeight: FontWeight.bold,
          color: _brandGreen,
        ),
      ),
    );
  }

  // ==========================================
  // Helper Widget for a Row of Data
  // ==========================================
  /// The email on record (where login details go) and the username.
  /// Addresses the system made from the name and ID are marked: the
  /// student never gave them.
  List<Widget> _buildEmailRows() {
    final onRecord = (_student['personal_email'] ?? '').toString().trim();
    final generated = (_student['generated_email'] ?? '').toString().trim();
    final systemMade =
        onRecord.isNotEmpty &&
        onRecord.toLowerCase() == generated.toLowerCase();

    return [
      _buildRow('Email on record', onRecord.isEmpty ? 'None yet' : onRecord),
      if (systemMade)
        Padding(
          padding: const EdgeInsets.only(left: 130, bottom: 6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF6E0),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFF2C46B)),
            ),
            child: Text(
              'System-made from the name and Student ID, not given by the '
              'student. Login details sent here may not reach them. '
              'Scanning a form with their own email replaces it.',
              style: GoogleFonts.poppins(
                fontSize: 11.5,
                height: 1.4,
                color: const Color(0xFF6B4600),
              ),
            ),
          ),
        ),
      if (onRecord.isEmpty)
        Padding(
          padding: const EdgeInsets.only(left: 130, bottom: 6),
          child: Text(
            "Login details can't be sent until the student's email is on "
            'record (scan their enrollment form).',
            style: GoogleFonts.poppins(
              fontSize: 11.5,
              color: Colors.grey.shade600,
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(left: 122, bottom: 4),
        child: Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _savingEmail
                ? null
                : () => _editEmail(systemMade ? '' : onRecord),
            icon: _savingEmail
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.edit_outlined, size: 18),
            label: Text(onRecord.isEmpty ? 'Add email' : 'Edit email'),
            style: TextButton.styleFrom(foregroundColor: _brandGreen),
          ),
        ),
      ),
      _buildRow('Username (login)', _student['username']),
    ];
  }

  /// The Registrar types the student's own email (e.g. at the counter),
  /// and can send the login details to it straight away.
  Future<void> _editEmail(String current) async {
    final controller = TextEditingController(text: current);
    final formKey = GlobalKey<FormState>();
    var sendNow = true;

    final result = await showDialog<(String, bool)>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            'Email on record',
            style: GoogleFonts.poppins(fontWeight: FontWeight.bold),
          ),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Login details and password reset codes go here. Use the "
                  "student's own email; a shared family email is OK.",
                  style: GoogleFonts.poppins(
                    fontSize: 12.5,
                    color: Colors.grey.shade700,
                  ),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: controller,
                  autofocus: true,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: 'Email',
                    hintText: 'name@gmail.com',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  validator: (v) =>
                      _emailPattern.hasMatch(v?.trim().toLowerCase() ?? '')
                      ? null
                      : 'Enter a valid email',
                ),
                const SizedBox(height: 6),
                CheckboxListTile(
                  value: sendNow,
                  onChanged: (v) => setDialogState(() => sendNow = v ?? false),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: _brandGreen,
                  title: Text(
                    'Send the login details to this email now',
                    style: GoogleFonts.poppins(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _brandGreen),
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                Navigator.pop(dialogContext, (
                  controller.text.trim().toLowerCase(),
                  sendNow,
                ));
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (result == null || !mounted) return;
    final (email, send) = result;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _savingEmail = true);

    try {
      final saved = await Supabase.instance.client
          .from('students')
          .update({
            'personal_email': email,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', _student['id'])
          .select('id');
      if ((saved as List).isEmpty) {
        throw Exception('Only the Registrar can change this record.');
      }
      if (mounted) setState(() => _student['personal_email'] = email);

      var message = 'Email on record saved.';
      if (send) {
        try {
          final results = await StudentAccountService().sendDetails([
            _student['id'].toString(),
          ]);
          final r = results.isEmpty ? null : results.first;
          message = switch (r?.status) {
            'sent' => 'Saved. Login details sent to $email.',
            'skipped' => 'Saved. Login details not sent: ${r?.reason}.',
            _ =>
              'Saved, but the login details could not be sent'
                  '${r?.reason == null ? '' : ': ${r!.reason}'}.',
          };
        } catch (e) {
          message =
              'Saved, but the login details could not be sent: '
              '${e.toString().replaceFirst('Exception: ', '')}';
        }
      }
      messenger.showSnackBar(SnackBar(content: Text(message)));
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Could not save: ${e.toString().replaceFirst('Exception: ', '')}',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingEmail = false);
    }
  }

  Widget _buildRow(String label, dynamic value) {
    final displayValue = (value == null || value.toString().trim().isEmpty)
        ? 'Not provided'
        : value.toString();

    final isMissing = displayValue == 'Not provided';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130, // Slightly wider for labels
            child: Text(
              label,
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w500,
                color: Colors.grey.shade600,
                fontSize: 13,
              ),
            ),
          ),
          Expanded(
            child: Text(
              displayValue,
              style: GoogleFonts.poppins(
                fontSize: 14,
                fontStyle: isMissing ? FontStyle.italic : FontStyle.normal,
                color: isMissing ? Colors.grey.shade400 : Colors.black87,
                fontWeight: isMissing ? FontWeight.normal : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
