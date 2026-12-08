import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../routes/app_routes.dart';

/// Shown to students who still use the temporary password from the
/// Registrar's email. Tapping it opens Change Password.
class TemporaryPasswordBanner extends StatelessWidget {
  const TemporaryPasswordBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFFFF6E0),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFF2C46B)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.push('${AppRoutes.changePassword}?mode=change'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              const Icon(Icons.key_rounded, color: Color(0xFF6B4600)),
              const SizedBox(width: 12),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: "You're using a temporary password.\n",
                        style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
                      ),
                      const TextSpan(
                        text:
                            'Tap here to choose your own. It stops working '
                            '7 days after it was sent.',
                      ),
                    ],
                  ),
                  style: GoogleFonts.poppins(
                    fontSize: 12.5,
                    height: 1.45,
                    color: const Color(0xFF6B4600),
                  ),
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Color(0xFF6B4600)),
            ],
          ),
        ),
      ),
    );
  }
}
