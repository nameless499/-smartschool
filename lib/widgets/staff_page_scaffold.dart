import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_drawer.dart';
import 'app_drawer_menu_button.dart';

/// Page frame for staff screens: sidebar + toolbar on desktop, drawer +
/// app bar on mobile. The body is centred and limited to [maxWidth].
class StaffPageScaffold extends StatelessWidget {
  const StaffPageScaffold({
    super.key,
    required this.title,
    required this.body,
    this.actions = const [],
    this.bottom,
    this.maxWidth = 1100,
  });

  final String title;
  final Widget body;
  final List<Widget> actions;

  /// Shown under the title bar (e.g. a TabBar).
  final PreferredSizeWidget? bottom;
  final double maxWidth;

  static const Color brandGreen = Color(0xFF006633);
  static const Color brandGreenDark = Color(0xFF004D26);
  static const Color background = Color(0xFFF3F7F5);

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width > 800;

    final content = Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: body,
      ),
    );

    if (!isDesktop) {
      return Scaffold(
        backgroundColor: background,
        drawer: const AppDrawer(),
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: const AppDrawerMenuButton(),
          title: Text(
            title,
            style: GoogleFonts.poppins(
              fontWeight: FontWeight.w600,
              color: brandGreenDark,
            ),
          ),
          backgroundColor: background,
          elevation: 0,
          centerTitle: false,
          iconTheme: const IconThemeData(color: brandGreenDark),
          actions: actions,
          bottom: bottom,
        ),
        body: SafeArea(child: content),
      );
    }

    return Scaffold(
      backgroundColor: background,
      body: SafeArea(
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned.fill(
              child: Column(
                children: [
                  Container(
                    width: double.infinity,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      border: Border(
                        bottom: BorderSide(color: Color(0xFFE8EFEA)),
                      ),
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: maxWidth + 100),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 100, right: 24),
                          child: Column(
                            children: [
                              SizedBox(
                                height: 68,
                                child: Row(
                                  children: [
                                    Text(
                                      title,
                                      style: GoogleFonts.poppins(
                                        fontSize: 27,
                                        fontWeight: FontWeight.w900,
                                        color: brandGreenDark,
                                      ),
                                    ),
                                    const Spacer(),
                                    ...actions,
                                  ],
                                ),
                              ),
                              ?bottom,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 84),
                      child: content,
                    ),
                  ),
                ],
              ),
            ),
            const Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: AppDrawer(sidebarMode: true),
            ),
          ],
        ),
      ),
    );
  }
}
