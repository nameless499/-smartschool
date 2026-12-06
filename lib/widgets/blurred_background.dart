import 'package:flutter/material.dart';

/// School-green backdrop behind the chatbot and staff profile pages.
///
/// It used to show a campus photo (assets/image/medina.jpg) that is not in
/// the app, so those pages showed a red "Image Not Found" screen instead.
class BlurredBackground extends StatelessWidget {
  final Widget child;
  const BlurredBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF004D26), Color(0xFF006633), Color(0xFF1B7A4A)],
        ),
      ),
      child: child,
    );
  }
}
