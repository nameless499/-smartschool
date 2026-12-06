import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../routes/app_routes.dart';
import '../../widgets/privacy_consent_field.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();

  final _firstNameController = TextEditingController();
  final _middleNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _contactController = TextEditingController();
  final _studentIdController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _codeController = TextEditingController();
  final _yearGraduatedController = TextEditingController();

  // 'student', 'alumni' or 'former'. The server checks this against the
  // record, so e.g. a graduate cannot sign up as a current student.
  String _registrantType = 'student';
  String? _course;
  List<String> _courses = [];
  bool _coursesLoading = false;

  bool get _isAlumni => _registrantType == 'alumni';
  bool get _isFormer => _registrantType == 'former';
  bool _privacyConsent = false;

  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _isVerifying = false;

  // Step 2: a code has been emailed to the student's Gmail.
  bool _codeSent = false;
  String _maskedEmail = '';
  int _resendSeconds = 0;
  Timer? _resendTimer;

  static const String _registrationFunction = 'student-registration';

  static const Color _brandGreen = Color(0xFF006633);
  static const Color _brandGreenDark = Color(0xFF004D26);

  @override
  void initState() {
    super.initState();
    _loadCourses();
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

  @override
  void dispose() {
    _resendTimer?.cancel();
    _yearGraduatedController.dispose();
    _codeController.dispose();
    _firstNameController.dispose();
    _middleNameController.dispose();
    _lastNameController.dispose();
    _contactController.dispose();
    _studentIdController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  // =========================================================
  // VALIDATION HELPERS
  // =========================================================

  String _normalizeContact(String value) {
    String digits = value.replaceAll(RegExp(r'[^0-9]'), '');

    if (digits.startsWith('63')) {
      digits = '0${digits.substring(2)}';
    }

    return digits;
  }

  bool _isValidEmail(String value) {
    return RegExp(
      r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$',
    ).hasMatch(value.trim());
  }

  bool _isValidPhilippineNumber(String value) {
    final normalized = _normalizeContact(value);
    return RegExp(r'^09[0-9]{9}$').hasMatch(normalized);
  }

  // =========================================================
  // STUDENT REGISTRATION (auto-approved, Gmail-verified)
  // =========================================================
  // Step 1: the details are matched against the registrar's student
  //         records on the server, then a 6-digit code is emailed to the
  //         student's Gmail. No registrar approval is needed.
  // Step 2: the student enters the code; the server creates the account
  //         with the verified Gmail as the login.

  Map<String, dynamic> _detailsPayload() {
    return {
      'studentId': _studentIdController.text.trim().toUpperCase(),
      'firstName': _firstNameController.text.trim(),
      'middleName': _middleNameController.text.trim(),
      'lastName': _lastNameController.text.trim(),
      'contactNumber': _normalizeContact(_contactController.text),
      'personalEmail': _emailController.text.trim().toLowerCase(),
      'registrantType': _registrantType,
      'privacyConsent': _privacyConsent,
      if (_isAlumni) 'course': _course ?? '',
      if (_isAlumni) 'yearGraduated': _yearGraduatedController.text.trim(),
    };
  }

  Future<Map<String, dynamic>> _callRegistration(
    Map<String, dynamic> body,
  ) async {
    try {
      final response = await Supabase.instance.client.functions.invoke(
        _registrationFunction,
        body: body,
      );

      final data = response.data;

      if (data is Map) return Map<String, dynamic>.from(data);

      throw Exception('Unexpected response from the registration service.');
    } on FunctionException catch (e) {
      // Non-2xx responses still carry { success, message } in details.
      final details = e.details;

      if (details is Map && details['message'] != null) {
        return Map<String, dynamic>.from(details);
      }

      debugPrint('REGISTRATION FUNCTION ERROR: ${e.status} ${e.details}');

      throw Exception(
        'Registration is unavailable right now. Please try again later.',
      );
    }
  }

  Future<void> _sendCode() async {
    if (_isVerifying) return;

    FocusScope.of(context).unfocus();

    if (!_formKey.currentState!.validate()) return;

    setState(() => _isVerifying = true);

    try {
      final result = await _callRegistration({
        'action': 'send_code',
        ..._detailsPayload(),
      });

      if (!mounted) return;

      if (result['success'] != true) {
        final wait = result['retryAfterSeconds'];
        if (wait is int && wait > 0 && _codeSent) _startResendTimer(wait);

        _showError(result['message']?.toString() ?? 'Verification failed.');
        return;
      }

      setState(() {
        _codeSent = true;
        _maskedEmail = result['maskedEmail']?.toString() ?? '';
        _codeController.clear();
      });

      final resendAfter = result['resendAfterSeconds'];
      _startResendTimer(resendAfter is int ? resendAfter : 60);

      _showInfo('Details verified. A 6-digit code was sent to $_maskedEmail.');
    } catch (e) {
      if (!mounted) return;
      _showError(e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''));
    } finally {
      if (mounted) setState(() => _isVerifying = false);
    }
  }

  Future<void> _verifyAndCreate() async {
    if (_isVerifying) return;

    FocusScope.of(context).unfocus();

    if (!_formKey.currentState!.validate()) return;

    setState(() => _isVerifying = true);

    try {
      final result = await _callRegistration({
        'action': 'verify_and_create',
        ..._detailsPayload(),
        'code': _codeController.text.trim(),
        'password': _passwordController.text,
      });

      if (!mounted) return;

      if (result['success'] != true) {
        _showError(result['message']?.toString() ?? 'Verification failed.');
        return;
      }

      final loginEmail = result['loginEmail']?.toString() ??
          _emailController.text.trim().toLowerCase();

      _resendTimer?.cancel();

      await _showRegistrationSuccess(loginEmail);
    } catch (e) {
      if (!mounted) return;
      _showError(e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''));
    } finally {
      if (mounted) setState(() => _isVerifying = false);
    }
  }

  void _startResendTimer(int seconds) {
    _resendTimer?.cancel();
    setState(() => _resendSeconds = seconds);

    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      setState(() => _resendSeconds--);

      if (_resendSeconds <= 0) timer.cancel();
    });
  }

  void _editDetails() {
    _resendTimer?.cancel();

    setState(() {
      _codeSent = false;
      _resendSeconds = 0;
      _codeController.clear();
    });
  }

  // =========================================================
  // SUCCESS DIALOG
  // =========================================================

  Future<void> _showRegistrationSuccess(String email) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            const Icon(Icons.mark_email_read_rounded, color: _brandGreen),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Registration Successful',
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Your details matched the Medina records and your '
              'email was verified. Your account is approved and ready.',
              style: GoogleFonts.poppins(fontSize: 13),
            ),
            const SizedBox(height: 14),
            Text(
              'Your login email:',
              style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade700,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFEAF5EE),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _brandGreen.withValues(alpha: 0.2)),
              ),
              child: SelectableText(
                email,
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: _brandGreenDark,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Sign in with this Gmail and the password you just created. '
              'Password reset emails will also be sent to this Gmail.',
              style: GoogleFonts.poppins(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              context.go(AppRoutes.login);
            },
            child: Text(
              'Continue to Login',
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

  // =========================================================
  // MESSAGES
  // =========================================================

  void _showInfo(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: GoogleFonts.poppins(fontSize: 12)),
        backgroundColor: _brandGreen,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        duration: const Duration(seconds: 5),
      ),
    );
  }

  void _showError(String message) {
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
    final isDesktop = MediaQuery.of(context).size.width > 800;

    return Scaffold(
      backgroundColor: const Color(0xFFF3F7F5),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: _brandGreen),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: _isVerifying ? null : () => context.go(AppRoutes.login),
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 80, 24, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Container(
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
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // LOGO
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white,
                            boxShadow: [
                              BoxShadow(
                                color: _brandGreen.withValues(alpha: 0.1),
                                blurRadius: 20,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Image.asset(
                            'assets/image/medinalogo.jpeg',
                            height: 60,
                            width: 60,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),

                      const SizedBox(height: 20),

                      Text(
                        _isAlumni
                            ? 'Create Alumni Account'
                            : _isFormer
                            ? 'Create Former Student Account'
                            : 'Create Student Account',
                        style: GoogleFonts.poppins(
                          fontSize: 23,
                          fontWeight: FontWeight.bold,
                          color: _brandGreenDark,
                        ),
                        textAlign: TextAlign.center,
                      ),

                      const SizedBox(height: 6),

                      Text(
                        _isAlumni
                            ? 'Register using the details on your Medina graduate record.'
                            : _isFormer
                            ? 'For students who left Medina without graduating (transferred or stopped).'
                            : 'Register using your official Medina student information.',
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
                        textAlign: TextAlign.center,
                      ),

                      const SizedBox(height: 24),

                      _buildSectionTitle(
                        'I am a...',
                        Icons.how_to_reg_outlined,
                      ),

                      const SizedBox(height: 12),

                      _buildRegistrantTypePicker(),

                      const SizedBox(height: 24),

                      _buildSectionTitle(
                        'Personal Information',
                        Icons.person_outline_rounded,
                      ),

                      const SizedBox(height: 14),

                      // FIRST NAME
                      _buildTextField(
                        controller: _firstNameController,
                        readOnly: _codeSent,
                        label: 'First Name',
                        hint: 'Enter your first name',
                        icon: Icons.person_outline_rounded,
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Enter your first name';
                          }
                          return null;
                        },
                      ),

                      const SizedBox(height: 14),

                      // MIDDLE NAME
                      _buildTextField(
                        controller: _middleNameController,
                        readOnly: _codeSent,
                        label: 'Middle Name',
                        hint: 'Enter your middle name',
                        icon: Icons.person_outline_rounded,
                        helperText: 'Leave blank if you do not have one.',
                      ),

                      const SizedBox(height: 14),

                      // SURNAME
                      _buildTextField(
                        controller: _lastNameController,
                        readOnly: _codeSent,
                        label: 'Surname',
                        hint: 'Enter your surname',
                        icon: Icons.person_outline_rounded,
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Enter your surname';
                          }
                          return null;
                        },
                      ),

                      const SizedBox(height: 14),

                      // CONTACT NUMBER
                      _buildTextField(
                        controller: _contactController,
                        readOnly: _codeSent,
                        label: 'Contact Number',
                        hint: '09XXXXXXXXX',
                        icon: Icons.phone_outlined,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9+]')),
                          LengthLimitingTextInputFormatter(13),
                        ],
                        helperText: 'Use your Philippine mobile number.',
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Enter your contact number';
                          }

                          if (!_isValidPhilippineNumber(value)) {
                            return 'Enter a valid number, e.g. 09171234567';
                          }

                          return null;
                        },
                      ),

                      const SizedBox(height: 24),

                      _buildSectionTitle(
                        _isAlumni
                            ? 'Graduate Verification'
                            : 'Student Verification',
                        Icons.verified_user_outlined,
                      ),

                      const SizedBox(height: 14),

                      // STUDENT ID
                      _buildTextField(
                        controller: _studentIdController,
                        readOnly: _codeSent,
                        label: 'School ID / Student ID',
                        hint: 'e.g. 26-0199',
                        icon: Icons.badge_outlined,
                        // Most IDs are YY-NNNN, but some existing
                        // records use other formats, so the exact
                        // check is done against the registrar record.
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9-]')),
                          LengthLimitingTextInputFormatter(12),
                        ],
                        helperText: _isAlumni || _isFormer
                            ? 'The Student ID you had while studying at Medina.'
                            : 'Enter it exactly as shown on your school ID.',
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Enter your Student ID';
                          }

                          if (!RegExp(
                            r'^\d[\d-]{3,11}$',
                          ).hasMatch(value.trim())) {
                            return 'Enter a valid Student ID (e.g. 26-0199)';
                          }

                          return null;
                        },
                      ),

                      if (_isAlumni) ...[
                        const SizedBox(height: 14),
                        _buildCourseDropdown(),
                        const SizedBox(height: 14),
                        _buildTextField(
                          controller: _yearGraduatedController,
                          readOnly: _codeSent,
                          label: 'Year Graduated',
                          hint: 'e.g. 2019',
                          icon: Icons.event_available_outlined,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(4),
                          ],
                          validator: (value) {
                            final year = int.tryParse(value?.trim() ?? '');
                            if (year == null ||
                                year < 1950 ||
                                year > DateTime.now().year) {
                              return 'Enter the year you graduated, e.g. 2019';
                            }
                            return null;
                          },
                        ),
                      ],

                      const SizedBox(height: 14),

                      // GMAIL / PERSONAL EMAIL
                      _buildTextField(
                        controller: _emailController,
                        readOnly: _codeSent,
                        label: 'Gmail (your login email)',
                        hint: 'student@gmail.com',
                        icon: Icons.email_outlined,
                        keyboardType: TextInputType.emailAddress,
                        helperText:
                            'A 6-digit code will be sent here. After '
                            'verification you will sign in with this Gmail.',
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Enter your Gmail address';
                          }

                          if (!_isValidEmail(value) ||
                              !value.trim().toLowerCase().endsWith(
                                '@gmail.com',
                              )) {
                            return 'Enter a valid Gmail address (@gmail.com)';
                          }

                          return null;
                        },
                      ),

                      const SizedBox(height: 24),

                      _buildSectionTitle(
                        'Account Security',
                        Icons.lock_outline_rounded,
                      ),

                      const SizedBox(height: 14),

                      // PASSWORD
                      _buildTextField(
                        controller: _passwordController,
                        label: 'Password',
                        icon: Icons.lock_outline_rounded,
                        obscureText: _obscurePassword,
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_off_rounded
                                : Icons.visibility_rounded,
                            size: 20,
                            color: Colors.grey.shade500,
                          ),
                          onPressed: () {
                            setState(() {
                              _obscurePassword = !_obscurePassword;
                            });
                          },
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'Enter a password';
                          }

                          if (value.length < 8) {
                            return 'Minimum 8 characters';
                          }

                          return null;
                        },
                      ),

                      const SizedBox(height: 14),

                      // CONFIRM PASSWORD
                      _buildTextField(
                        controller: _confirmPasswordController,
                        label: 'Confirm Password',
                        icon: Icons.lock_outline_rounded,
                        obscureText: _obscureConfirm,
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscureConfirm
                                ? Icons.visibility_off_rounded
                                : Icons.visibility_rounded,
                            size: 20,
                            color: Colors.grey.shade500,
                          ),
                          onPressed: () {
                            setState(() {
                              _obscureConfirm = !_obscureConfirm;
                            });
                          },
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'Confirm your password';
                          }

                          if (value != _passwordController.text) {
                            return 'Passwords do not match';
                          }

                          return null;
                        },
                      ),

                      if (_codeSent) ...[
                        const SizedBox(height: 24),
                        _buildSectionTitle(
                          'Email Verification',
                          Icons.mark_email_unread_outlined,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Enter the 6-digit code sent to $_maskedEmail. '
                          'Check your spam folder if you do not see it.',
                          style: GoogleFonts.poppins(
                            fontSize: 11.5,
                            color: Colors.grey.shade700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _buildTextField(
                          controller: _codeController,
                          label: 'Verification Code',
                          hint: '6-digit code',
                          icon: Icons.pin_outlined,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(6),
                          ],
                          validator: (value) {
                            if (!_codeSent) return null;
                            if (value == null ||
                                !RegExp(r'^\d{6}$').hasMatch(value.trim())) {
                              return 'Enter the 6-digit code';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            TextButton(
                              onPressed: _isVerifying ? null : _editDetails,
                              style: TextButton.styleFrom(
                                foregroundColor: _brandGreen,
                              ),
                              child: Text(
                                'Edit details',
                                style: GoogleFonts.poppins(fontSize: 12),
                              ),
                            ),
                            TextButton(
                              onPressed: _isVerifying || _resendSeconds > 0
                                  ? null
                                  : _sendCode,
                              style: TextButton.styleFrom(
                                foregroundColor: _brandGreen,
                              ),
                              child: Text(
                                _resendSeconds > 0
                                    ? 'Resend code in ${_resendSeconds}s'
                                    : 'Resend code',
                                style: GoogleFonts.poppins(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ],

                      const SizedBox(height: 16),

                      PrivacyConsentField(
                        value: _privacyConsent,
                        enabled: !_codeSent && !_isVerifying,
                        onChanged: (v) => setState(() => _privacyConsent = v),
                      ),

                      const SizedBox(height: 16),

                      // SIGN UP BUTTON
                      SizedBox(
                        height: 56,
                        child: ElevatedButton(
                          onPressed: _isVerifying
                              ? null
                              : (_codeSent ? _verifyAndCreate : _sendCode),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _brandGreen,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: _isVerifying
                              ? const SizedBox(
                                  height: 22,
                                  width: 22,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(
                                  _codeSent
                                      ? 'Verify Code & Create Account'
                                      : 'Verify Details & Send Code',
                                  style: GoogleFonts.poppins(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                        ),
                      ),

                      if (_isAlumni && !_codeSent) ...[
                        const SizedBox(height: 16),
                        _buildAlumniRequestLink(),
                      ],

                      const SizedBox(height: 24),

                      // FOOTER
                      Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 4,
                        children: [
                          Text(
                            'Already have an account?',
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              color: Colors.grey.shade600,
                            ),
                          ),
                          TextButton(
                            onPressed: _isVerifying
                                ? null
                                : () => context.go(AppRoutes.login),
                            style: TextButton.styleFrom(
                              foregroundColor: _brandGreen,
                              padding: EdgeInsets.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              'Sign In',
                              style: GoogleFonts.poppins(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // =========================================================
  // STUDENT / ALUMNI CHOICE
  // =========================================================

  static const _typeDescriptions = {
    'student': 'I am currently studying at Medina (enrolled or on a break).',
    'alumni': 'I graduated from Medina.',
    'former': 'I studied at Medina but did not graduate (transferred to '
        'another school or stopped studying).',
  };

  Widget _buildRegistrantTypePicker() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildRegistrantTypeButtons(),
        const SizedBox(height: 8),
        Text(
          _typeDescriptions[_registrantType]!,
          style: GoogleFonts.poppins(
            fontSize: 11,
            color: Colors.grey.shade700,
          ),
        ),
      ],
    );
  }

  Widget _buildRegistrantTypeButtons() {
    return SegmentedButton<String>(
      segments: [
        ButtonSegment(
          value: 'student',
          label: Text('Student', style: GoogleFonts.poppins(fontSize: 12)),
        ),
        ButtonSegment(
          value: 'alumni',
          label: Text('Alumni', style: GoogleFonts.poppins(fontSize: 12)),
        ),
        ButtonSegment(
          value: 'former',
          label: Text('Former', style: GoogleFonts.poppins(fontSize: 12)),
        ),
      ],
      selected: {_registrantType},
      showSelectedIcon: false,
      onSelectionChanged: _codeSent || _isVerifying
          ? null
          : (selection) => setState(() => _registrantType = selection.first),
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: _brandGreen,
        selectedForegroundColor: Colors.white,
        foregroundColor: _brandGreenDark,
      ),
    );
  }

  Widget _buildCourseDropdown() {
    return DropdownButtonFormField<String>(
      initialValue: _course,
      isExpanded: true,
      style: GoogleFonts.poppins(fontSize: 13, color: Colors.black87),
      decoration: InputDecoration(
        labelText: 'Course Graduated',
        helperText: _coursesLoading
            ? 'Loading courses...'
            : (_courses.isEmpty
                  ? 'Could not load the courses. Check your connection.'
                  : null),
        prefixIcon: const Icon(Icons.menu_book_outlined, size: 20),
        suffixIcon: !_coursesLoading && _courses.isEmpty
            ? IconButton(
                icon: const Icon(Icons.refresh_rounded),
                onPressed: _loadCourses,
              )
            : null,
        filled: true,
        fillColor: _codeSent ? Colors.grey.shade200 : Colors.grey.shade50,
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
      ),
      items: [
        for (final course in _courses)
          DropdownMenuItem(value: course, child: Text(course)),
      ],
      onChanged: _codeSent ? null : (value) => setState(() => _course = value),
      validator: (value) =>
          _isAlumni && (value == null || value.isEmpty)
              ? 'Choose the course you graduated from'
              : null,
    );
  }

  Widget _buildAlumniRequestLink() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8E1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFFE082)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Graduated but not in our records?',
            style: GoogleFonts.poppins(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: Colors.brown.shade800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Older graduates may not be in the system yet. Send a photo of '
            'your diploma or TOR and the Registrar will verify you.',
            style: GoogleFonts.poppins(
              fontSize: 11.5,
              color: Colors.brown.shade700,
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _isVerifying
                  ? null
                  : () => context.push(AppRoutes.alumniRequest),
              icon: const Icon(Icons.upload_file_rounded, size: 18),
              label: Text(
                'Request alumni verification',
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              style: TextButton.styleFrom(foregroundColor: _brandGreen),
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================
  // SECTION TITLE
  // =========================================================

  Widget _buildSectionTitle(String title, IconData icon) {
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

  // =========================================================
  // REUSABLE TEXT FIELD
  // =========================================================

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    String? hint,
    String? helperText,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
    bool obscureText = false,
    bool readOnly = false,
    Widget? suffixIcon,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      readOnly: readOnly,
      obscureText: obscureText,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      textCapitalization: obscureText
          ? TextCapitalization.none
          : TextCapitalization.words,
      autocorrect: !obscureText,
      enableSuggestions: !obscureText,
      style: GoogleFonts.poppins(fontSize: 13),
      validator: validator,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helperText,
        helperMaxLines: 3,
        helperStyle: GoogleFonts.poppins(
          fontSize: 10.5,
          color: Colors.grey.shade600,
        ),
        prefixIcon: Icon(icon, size: 20),
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: readOnly ? Colors.grey.shade200 : Colors.grey.shade50,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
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
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Colors.redAccent),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Colors.redAccent, width: 1.5),
        ),
        labelStyle: GoogleFonts.poppins(color: Colors.grey.shade600),
      ),
    );
  }
}
