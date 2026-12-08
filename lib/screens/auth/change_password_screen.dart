import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../providers/auth_provider.dart';
import '../../routes/app_routes.dart';
import '../../services/student_account_service.dart';

/// Sets a new password.
///
/// From Profile ([fromProfile]): asks for the current password (or the
/// temporary one from the Registrar's email) and keeps the user signed in.
/// After a reset code: asks only for the new password, then signs out so
/// the user logs in with it.
class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key, this.fromProfile = false});

  final bool fromProfile;

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  static const Color _green = Color(0xFF1B5E20);

  final _formKey = GlobalKey<FormState>();
  final _currentController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _isLoading = false;
  bool _obscure = true;
  String? _errorMessage;

  @override
  void dispose() {
    _currentController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _changePassword() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await StudentAccountService().changePassword(
        // Spaces before or after are dropped, as on the login screen.
        password: _newPasswordController.text.trim(),
        current: widget.fromProfile ? _currentController.text.trim() : null,
      );
      if (!mounted) return;

      if (widget.fromProfile) {
        context.read<AuthProvider>().passwordChanged();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Password changed. Use it next time you log in.'),
          ),
        );
        if (context.canPop()) {
          context.pop();
        } else {
          context.go(AppRoutes.profile);
        }
        return;
      }

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: [
              const Icon(Icons.check_circle, color: Colors.green, size: 28),
              const SizedBox(width: 8),
              Text(
                'Password changed',
                style: GoogleFonts.poppins(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          content: const Text('Log in again with your new password.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Go to Login'),
            ),
          ],
        ),
      );
      await Supabase.instance.client.auth.signOut();
      if (mounted) context.go(AppRoutes.login);
    } catch (e) {
      setState(
        () => _errorMessage = e.toString().replaceFirst('Exception: ', ''),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  InputDecoration _decoration(String label, {String? hint}) => InputDecoration(
    labelText: label,
    hintText: hint,
    prefixIcon: const Icon(Icons.lock_outline),
    suffixIcon: IconButton(
      icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
      onPressed: () => setState(() => _obscure = !_obscure),
    ),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
  );

  @override
  Widget build(BuildContext context) {
    final usesTemporary =
        widget.fromProfile &&
        context.watch<AuthProvider>().usesTemporaryPassword;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.fromProfile ? 'Change Password' : 'Set New Password',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
        ),
        backgroundColor: _green,
        foregroundColor: Colors.white,
        automaticallyImplyLeading: widget.fromProfile,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: Card(
                elevation: 8,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Icon(
                          Icons.password_rounded,
                          size: 64,
                          color: _green,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          widget.fromProfile
                              ? 'Choose your own password'
                              : 'Create New Password',
                          style: GoogleFonts.poppins(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          usesTemporary
                              ? "You're still using the temporary password "
                                    'from your email. Type it below as the '
                                    'current password.'
                              : 'Your new password must be at least 8 '
                                    'characters long.',
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            color: usesTemporary
                                ? const Color(0xFF6B4600)
                                : Colors.grey[700],
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 24),

                        if (widget.fromProfile) ...[
                          TextFormField(
                            controller: _currentController,
                            obscureText: _obscure,
                            decoration: _decoration(
                              usesTemporary
                                  ? 'Temporary password'
                                  : 'Current password',
                            ),
                            validator: (v) => (v == null || v.isEmpty)
                                ? 'Enter your current password'
                                : null,
                          ),
                          const SizedBox(height: 16),
                        ],

                        TextFormField(
                          controller: _newPasswordController,
                          obscureText: _obscure,
                          decoration: _decoration(
                            'New password',
                            hint: 'At least 8 characters',
                          ),
                          validator: (v) {
                            final value = v?.trim() ?? '';
                            if (value.isEmpty) {
                              return 'Enter a new password';
                            }
                            if (value.length < 8) {
                              return 'Minimum 8 characters';
                            }
                            if (widget.fromProfile &&
                                value == _currentController.text.trim()) {
                              return 'Choose a password different from the '
                                  'current one';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),

                        TextFormField(
                          controller: _confirmPasswordController,
                          obscureText: _obscure,
                          decoration: _decoration('Confirm new password'),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return 'Type the new password again';
                            }
                            if (v.trim() !=
                                _newPasswordController.text.trim()) {
                              return "The new passwords don't match";
                            }
                            return null;
                          },
                        ),

                        if (_errorMessage != null) ...[
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.red.shade50,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.red.shade200),
                            ),
                            child: Text(
                              _errorMessage!,
                              style: const TextStyle(
                                color: Colors.red,
                                fontSize: 12,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],

                        const SizedBox(height: 24),
                        ElevatedButton(
                          onPressed: _isLoading ? null : _changePassword,
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            backgroundColor: _green,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: _isLoading
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  'Save new password',
                                  style: GoogleFonts.poppins(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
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
        ),
      ),
    );
  }
}
