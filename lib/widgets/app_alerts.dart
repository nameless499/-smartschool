import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../routes/app_routes.dart';

/// How serious a message is. It decides the icon and colour of the pop-up.
enum AlertKind { success, info, warning, error }

const Color _brandGreen = Color(0xFF006633);

/// Shows an important message as a pop-up the user must close.
///
/// Use it for results that matter (a code was sent, saving failed, the
/// details did not match). Minor hints belong next to the field instead.
Future<void> showAppAlert(
  BuildContext context, {
  required String message,
  String? title,
  AlertKind kind = AlertKind.info,
  String buttonLabel = 'OK',
}) {
  final (IconData icon, Color color, String defaultTitle) = switch (kind) {
    AlertKind.success => (Icons.check_circle_rounded, _brandGreen, 'Success'),
    AlertKind.info => (Icons.info_rounded, _brandGreen, 'Notice'),
    AlertKind.warning => (
      Icons.warning_amber_rounded,
      const Color(0xFFE65100),
      'Please check',
    ),
    AlertKind.error => (
      Icons.error_rounded,
      Colors.redAccent,
      'Something went wrong',
    ),
  };

  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      icon: Icon(icon, color: color, size: 40),
      title: Text(
        title ?? defaultTitle,
        textAlign: TextAlign.center,
        style: GoogleFonts.poppins(fontWeight: FontWeight.bold, fontSize: 17),
      ),
      content: Text(
        message,
        textAlign: TextAlign.center,
        style: GoogleFonts.poppins(fontSize: 13),
      ),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext),
          style: FilledButton.styleFrom(
            backgroundColor: color,
            minimumSize: const Size(120, 44),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Text(
            buttonLabel,
            style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

/// A short message for minor things. It disappears after 2.5 seconds and
/// any older message is removed first, so messages never pile up.
void showQuickToast(
  BuildContext context,
  String message, {
  bool isError = false,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;

  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message, style: GoogleFonts.poppins(fontSize: 12)),
        backgroundColor: isError ? Colors.redAccent : _brandGreen,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        duration: const Duration(milliseconds: 2500),
      ),
    );
}

/// Asks "Sign out?" first, then signs out and opens the login screen.
Future<void> confirmAndSignOut(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      icon: const Icon(Icons.logout_rounded, color: Colors.redAccent, size: 36),
      title: Text(
        'Sign out?',
        textAlign: TextAlign.center,
        style: GoogleFonts.poppins(fontWeight: FontWeight.bold, fontSize: 17),
      ),
      content: Text(
        'You will need to sign in again to use SmartSchool.',
        textAlign: TextAlign.center,
        style: GoogleFonts.poppins(fontSize: 13),
      ),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text('Cancel', style: GoogleFonts.poppins()),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
          child: Text(
            'Sign Out',
            style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );

  if (confirmed != true || !context.mounted) return;

  await context.read<AuthProvider>().signOut();

  if (context.mounted) context.go(AppRoutes.login);
}
