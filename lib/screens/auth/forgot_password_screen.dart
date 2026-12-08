import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/constants.dart';
import '../../providers/auth_provider.dart';
import '../../routes/app_routes.dart';
import '../../services/student_account_service.dart';

/// Students type their username: a reset code goes to their email on
/// record, and after the code they choose a new password. Staff type
/// their email and get a reset link as before.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

enum _Step { ask, code, linkSent }

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  static const Color _brandGreen = Color(0xFF006633);
  static const Color _brandGreenDark = Color(0xFF004D26);

  final _formKey = GlobalKey<FormState>();
  final _idController = TextEditingController();
  final _codeController = TextEditingController();

  _Step _step = _Step.ask;
  bool _busy = false;
  String? _error;
  String _sentTo = '';

  String get _identifier => _idController.text.trim().toLowerCase();

  @override
  void dispose() {
    _idController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _run(
    Future<void> Function() action, {
    bool validate = true,
  }) async {
    if (validate && !_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// [resend]: from the code step, where the form holds the code field.
  Future<void> _sendCode({bool resend = false}) =>
      _run(validate: !resend, () async {
        if (_identifier.contains('@')) {
          final auth = context.read<AuthProvider>();
          await auth.resetPassword(_identifier);
          if (auth.error != null) throw Exception(auth.error);
          setState(() => _step = _Step.linkSent);
          return;
        }
        final sentTo = await StudentAccountService().sendResetCode(_identifier);
        setState(() {
          _sentTo = sentTo;
          _codeController.clear();
          _step = _Step.code;
        });
      });

  Future<void> _verifyCode() => _run(() async {
    try {
      await Supabase.instance.client.auth.verifyOTP(
        type: OtpType.recovery,
        email: AppConstants.studentLoginEmail(_identifier),
        token: _codeController.text.trim(),
      );
    } on AuthException {
      throw Exception(
        'That code is wrong or has expired. Check the email, or send a new '
        'code.',
      );
    }
    if (mounted) context.go(AppRoutes.changePassword);
  });

  InputDecoration _decoration(String label, String hint, IconData icon) =>
      InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, size: 20),
        filled: true,
        fillColor: Colors.grey.shade50,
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
        labelStyle: GoogleFonts.poppins(color: Colors.grey.shade600),
      );

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width > 800;

    final (title, subtitle) = switch (_step) {
      _Step.ask => (
        'Forgot Password?',
        'Type your username. We will send a reset code to your email on '
            'record. Staff: type your email.',
      ),
      _Step.code => (
        'Enter the code',
        'A reset code was sent to $_sentTo. It works once and stops '
            'working after 1 hour.',
      ),
      _Step.linkSent => (
        'Check your inbox',
        'A password reset link was sent to $_identifier. Check your Spam '
            'folder too.',
      ),
    };

    return Scaffold(
      backgroundColor: const Color(0xFFF3F7F5),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: _brandGreen),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => _step == _Step.code
              ? setState(() {
                  _step = _Step.ask;
                  _error = null;
                })
              : context.go(AppRoutes.login),
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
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
                    Center(
                      child: Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _brandGreen.withValues(alpha: 0.1),
                        ),
                        child: Icon(
                          _step == _Step.ask
                              ? Icons.lock_reset_rounded
                              : Icons.mark_email_read_rounded,
                          size: 36,
                          color: _brandGreen,
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      title,
                      style: GoogleFonts.poppins(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: _brandGreenDark,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      subtitle,
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        color: Colors.grey.shade600,
                        height: 1.5,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 28),

                    if (_step == _Step.ask)
                      TextFormField(
                        controller: _idController,
                        autocorrect: false,
                        enableSuggestions: false,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _busy ? null : _sendCode(),
                        style: GoogleFonts.poppins(fontSize: 14),
                        decoration: _decoration(
                          'Username',
                          'e.g. alr20230418',
                          Icons.person_outline_rounded,
                        ),
                        validator: (v) {
                          final value = v?.trim().toLowerCase() ?? '';
                          if (value.isEmpty) return 'Enter your username';
                          if (value.contains('@')) {
                            return RegExp(
                                  r'^[\w.+-]+@([\w-]+\.)+[\w-]{2,}$',
                                ).hasMatch(value)
                                ? null
                                : 'Enter a valid email address';
                          }
                          return AppConstants.usernamePattern.hasMatch(value)
                              ? null
                              : 'Use the username from your email, '
                                    'e.g. alr20230418';
                        },
                      ),

                    if (_step == _Step.code)
                      TextFormField(
                        controller: _codeController,
                        keyboardType: TextInputType.number,
                        maxLength: 8,
                        textAlign: TextAlign.center,
                        onFieldSubmitted: (_) => _busy ? null : _verifyCode(),
                        style: GoogleFonts.poppins(
                          fontSize: 22,
                          letterSpacing: 8,
                          fontWeight: FontWeight.w600,
                        ),
                        decoration: _decoration(
                          'Reset code',
                          '12345678',
                          Icons.pin_outlined,
                        ),
                        validator: (v) =>
                            RegExp(r'^\d{6,8}$').hasMatch(v?.trim() ?? '')
                            ? null
                            : 'Enter the code from the email',
                      ),

                    if (_error != null)
                      Container(
                        margin: const EdgeInsets.only(top: 16),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.red.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.red.shade200),
                        ),
                        child: Text(
                          _error!,
                          style: GoogleFonts.poppins(
                            color: Colors.red.shade800,
                            fontSize: 12,
                          ),
                        ),
                      ),

                    const SizedBox(height: 24),
                    SizedBox(
                      height: 56,
                      child: ElevatedButton(
                        onPressed: _busy
                            ? null
                            : switch (_step) {
                                _Step.ask => () => _sendCode(),
                                _Step.code => _verifyCode,
                                _Step.linkSent => () => context.go(
                                  AppRoutes.login,
                                ),
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _brandGreen,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: _busy
                            ? const SizedBox(
                                height: 22,
                                width: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                switch (_step) {
                                  _Step.ask => 'Send reset code',
                                  _Step.code => 'Continue',
                                  _Step.linkSent => 'Back to Login',
                                },
                                style: GoogleFonts.poppins(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_step == _Step.code)
                      TextButton(
                        onPressed: _busy ? null : () => _sendCode(resend: true),
                        style: TextButton.styleFrom(
                          foregroundColor: _brandGreen,
                        ),
                        child: Text(
                          'Send a new code',
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    else if (_step == _Step.ask)
                      TextButton(
                        onPressed: () => context.go(AppRoutes.login),
                        style: TextButton.styleFrom(
                          foregroundColor: _brandGreen,
                        ),
                        child: Text(
                          'Back to Login',
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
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
}
