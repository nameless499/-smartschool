import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';

import '../providers/auth_provider.dart';
import '../routes/app_routes.dart';
import '../widgets/app_alerts.dart';

class AppDrawer extends StatefulWidget {
  final bool sidebarMode;

  const AppDrawer({super.key, this.sidebarMode = false});

  @override
  State<AppDrawer> createState() => _AppDrawerState();
}

class _AppDrawerState extends State<AppDrawer> {
  bool _isHovered = false;

  static const Color _green = Color(0xFF176B3A);
  static const Color _greenDark = Color(0xFF104D2A);
  static const Color _greenTint = Color(0xFFEAF4ED);
  static const Color _canvas = Color(0xFFFFFFFF);
  static const Color _border = Color(0xFFE8EEE9);

  static const double _collapsedWidth = 76;
  static const double _expandedWidth = 258;

  bool get _isExpanded => !widget.sidebarMode || _isHovered;

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final profile = authProvider.profile;
    final role = authProvider.role ?? '';

    final currentPath = GoRouter.of(
      context,
    ).routeInformationProvider.value.uri.path;

    final content = _buildContent(
      context: context,
      authProvider: authProvider,
      profile: profile,
      role: role,
      currentPath: currentPath,
    );

    if (!widget.sidebarMode) {
      return Drawer(width: 280, backgroundColor: _canvas, child: content);
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 190),
        curve: Curves.easeOutCubic,
        width: _isExpanded ? _expandedWidth : _collapsedWidth,
        decoration: BoxDecoration(
          color: _canvas,
          border: const Border(right: BorderSide(color: _border)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: _isExpanded ? 0.13 : 0.045),
              blurRadius: _isExpanded ? 24 : 10,
              offset: const Offset(5, 0),
            ),
          ],
        ),
        clipBehavior: Clip.hardEdge,
        child: content,
      ),
    );
  }

  Widget _buildContent({
    required BuildContext context,
    required AuthProvider authProvider,
    required dynamic profile,
    required String role,
    required String currentPath,
  }) {
    return Column(
      children: [
        _buildBrandHeader(profile),
        Expanded(
          child: ListView(
            padding: EdgeInsets.symmetric(
              horizontal: _isExpanded ? 13 : 9,
              vertical: 17,
            ),
            children: [
              _sectionLabel('WORKSPACE'),

              _item(
                icon: Icons.grid_view_rounded,
                label: 'Dashboard',
                active:
                    currentPath == AppRoutes.studentDashboard ||
                    currentPath == AppRoutes.registrarDashboard ||
                    currentPath == AppRoutes.adminDashboard,
                onTap: () {
                  _closeDrawerIfNeeded(context);

                  if (role == 'student') {
                    context.go(AppRoutes.studentDashboard);
                  } else if (role == 'registrar') {
                    context.go(AppRoutes.registrarDashboard);
                  } else if (role == 'admin') {
                    context.go(AppRoutes.adminDashboard);
                  }
                },
              ),

              // STUDENT MENU
              if (role == 'student') ...[
                _sectionLabel('STUDENT SERVICES'),

                _item(
                  icon: Icons.description_outlined,
                  label: 'Request Document',
                  active: currentPath == AppRoutes.documentRequest,
                  onTap: () {
                    _closeDrawerIfNeeded(context);
                    context.go(AppRoutes.documentRequest);
                  },
                ),

                _item(
                  icon: Icons.receipt_long_outlined,
                  label: 'My Requests',
                  active: currentPath == AppRoutes.requestStatus,
                  onTap: () {
                    _closeDrawerIfNeeded(context);
                    context.go(AppRoutes.requestStatus);
                  },
                ),

                _item(
                  icon: Icons.account_balance_wallet_outlined,
                  label: 'Payments',
                  active: currentPath == AppRoutes.payments,
                  onTap: () {
                    _closeDrawerIfNeeded(context);
                    context.go(AppRoutes.payments);
                  },
                ),

                _item(
                  icon: Icons.folder_open_outlined,
                  label: 'Released Documents',
                  active: currentPath == AppRoutes.releasedDocs,
                  onTap: () {
                    _closeDrawerIfNeeded(context);
                    context.go(AppRoutes.releasedDocs);
                  },
                ),
              ],

              // REGISTRAR MENU
              if (role == 'registrar') ...[
                _sectionLabel('REGISTRAR TOOLS'),

                _item(
                  icon: Icons.manage_search_rounded,
                  label: 'Student Records',
                  active: currentPath == AppRoutes.studentRecords,
                  onTap: () {
                    _closeDrawerIfNeeded(context);
                    context.go(AppRoutes.studentRecords);
                  },
                ),

                // The scanner needs the phone camera: app only, not website.
                if (!kIsWeb)
                  _item(
                    icon: Icons.document_scanner_outlined,
                    label: 'Scanner',
                    active:
                        currentPath == AppRoutes.scanner ||
                        currentPath == AppRoutes.scannerPreview ||
                        currentPath == AppRoutes.scannerExtract,
                    onTap: () {
                      _closeDrawerIfNeeded(context);
                      context.go(AppRoutes.scanner);
                    },
                  ),

                _item(
                  icon: Icons.task_alt_rounded,
                  label: 'Process Requests',
                  active: currentPath == AppRoutes.documentProcessing,
                  onTap: () {
                    _closeDrawerIfNeeded(context);
                    context.go(AppRoutes.documentProcessing);
                  },
                ),

                _item(
                  icon: Icons.payments_outlined,
                  label: 'Payment Monitoring',
                  active: currentPath == AppRoutes.paymentMonitoring,
                  onTap: () {
                    _closeDrawerIfNeeded(context);
                    context.go(AppRoutes.paymentMonitoring);
                  },
                ),
              ],

              // ADMIN MENU
              if (role == 'admin') ...[
                _sectionLabel('ADMINISTRATION'),

                _item(
                  icon: Icons.groups_2_outlined,
                  label: 'Manage Users',
                  active: currentPath == AppRoutes.userManagement,
                  onTap: () {
                    _closeDrawerIfNeeded(context);
                    context.go(AppRoutes.userManagement);
                  },
                ),

                _item(
                  icon: Icons.assignment_outlined,
                  label: 'Student Requests',
                  active: currentPath == AppRoutes.adminStudentRequests,
                  onTap: () {
                    _closeDrawerIfNeeded(context);
                    context.go(AppRoutes.adminStudentRequests);
                  },
                ),

                _item(
                  icon: Icons.library_books_outlined,
                  label: 'Document Management',
                  active: currentPath == AppRoutes.adminDocumentManagement,
                  onTap: () {
                    _closeDrawerIfNeeded(context);
                    context.go(AppRoutes.adminDocumentManagement);
                  },
                ),

                _item(
                  icon: Icons.payments_outlined,
                  label: 'Payment Monitoring',
                  active: currentPath == AppRoutes.paymentMonitoring,
                  onTap: () {
                    _closeDrawerIfNeeded(context);
                    context.go(AppRoutes.paymentMonitoring);
                  },
                ),

                _item(
                  icon: Icons.psychology_alt_outlined,
                  label: 'Knowledge Base',
                  active: currentPath == AppRoutes.chatbotKnowledge,
                  onTap: () {
                    _closeDrawerIfNeeded(context);
                    context.go(AppRoutes.chatbotKnowledge);
                  },
                ),

                _item(
                  icon: Icons.school_outlined,
                  label: 'Student Records',
                  active: currentPath == AppRoutes.studentRecords,
                  onTap: () {
                    _closeDrawerIfNeeded(context);
                    context.go(AppRoutes.studentRecords);
                  },
                ),
              ],

              // ACCOUNT MENU
              if (role == 'registrar' || role == 'admin') ...[
                _sectionLabel('ACCOUNTS'),

                _item(
                  icon: Icons.key_rounded,
                  label: 'Student Accounts',
                  active: currentPath == AppRoutes.studentAccounts,
                  onTap: () {
                    _closeDrawerIfNeeded(context);
                    context.go(AppRoutes.studentAccounts);
                  },
                ),

                _sectionLabel('DOCUMENTS'),

                _item(
                  icon: Icons.qr_code_scanner_rounded,
                  label: 'Verify a Document',
                  active: currentPath.startsWith(AppRoutes.verifyDocument),
                  onTap: () {
                    _closeDrawerIfNeeded(context);
                    context.push(AppRoutes.verifyDocument);
                  },
                ),

                _sectionLabel('ALUMNI'),

                _item(
                  icon: Icons.workspace_premium_outlined,
                  label: 'Alumni Requests',
                  active: currentPath == AppRoutes.alumniRequests,
                  onTap: () {
                    _closeDrawerIfNeeded(context);
                    context.go(AppRoutes.alumniRequests);
                  },
                ),

                _item(
                  icon: Icons.school_outlined,
                  label: 'Graduates',
                  active: currentPath == AppRoutes.graduates,
                  onTap: () {
                    _closeDrawerIfNeeded(context);
                    context.go(AppRoutes.graduates);
                  },
                ),
              ],
            ],
          ),
        ),
        _buildAccountFooter(profile, authProvider),
      ],
    );
  }

  Widget _buildBrandHeader(dynamic profile) {
    final fullName = profile?.fullName ?? 'Loading...';
    final email = profile?.email ?? '';
    final avatarUrl = profile?.avatarUrl;

    return Container(
      padding: EdgeInsets.fromLTRB(
        _isExpanded ? 17 : 0,
        widget.sidebarMode ? 21 : 55,
        _isExpanded ? 14 : 0,
        18,
      ),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _border)),
      ),
      child: Column(
        crossAxisAlignment: _isExpanded
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: _isExpanded
                ? MainAxisAlignment.start
                : MainAxisAlignment.center,
            children: [
              Container(
                width: 42,
                height: 42,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _border),
                  boxShadow: [
                    BoxShadow(
                      color: _green.withValues(alpha: 0.10),
                      blurRadius: 9,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: Image.asset(
                    'assets/image/medinalogo.jpeg',
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) {
                      return const Icon(
                        Icons.school_rounded,
                        color: _green,
                        size: 23,
                      );
                    },
                  ),
                ),
              ),

              if (_isExpanded) ...[
                const SizedBox(width: 11),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'SmartSchool',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Color(0xFF183B28),
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'MEDINA IPIL COLLEGE',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Color(0xFF84948A),
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.05,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),

          if (_isExpanded) ...[
            const SizedBox(height: 19),
            Row(
              children: [
                _avatar(avatarUrl, fullName, radius: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fullName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF263A2E),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF89968E),
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _avatar(String? url, String fullName, {double radius = 17}) {
    final initial = fullName.trim().isNotEmpty
        ? fullName.trim()[0].toUpperCase()
        : '?';

    return CircleAvatar(
      radius: radius,
      backgroundColor: _greenTint,
      backgroundImage: url != null && url.isNotEmpty ? NetworkImage(url) : null,
      child: url == null || url.isEmpty
          ? Text(
              initial,
              style: TextStyle(
                color: _green,
                fontWeight: FontWeight.w800,
                fontSize: radius,
              ),
            )
          : null,
    );
  }

  Widget _sectionLabel(String title) {
    if (!_isExpanded) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 10),
        child: Divider(height: 1, color: _border),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(11, 17, 8, 8),
      child: Text(
        title,
        style: const TextStyle(
          color: Color(0xFF9AA69E),
          fontSize: 9,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.15,
        ),
      ),
    );
  }

  Widget _item({
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Tooltip(
        message: _isExpanded ? '' : label,
        preferBelow: false,
        child: Material(
          color: active ? _greenTint : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(11),
            hoverColor: _greenTint.withValues(alpha: 0.65),
            child: SizedBox(
              height: 45,
              child: Row(
                mainAxisAlignment: _isExpanded
                    ? MainAxisAlignment.start
                    : MainAxisAlignment.center,
                children: [
                  if (active)
                    Container(
                      width: 3,
                      height: 23,
                      decoration: const BoxDecoration(
                        color: _green,
                        borderRadius: BorderRadius.horizontal(
                          right: Radius.circular(4),
                        ),
                      ),
                    )
                  else
                    const SizedBox(width: 3),
                  SizedBox(
                    width: 48,
                    child: Icon(
                      icon,
                      size: 20,
                      color: active ? _green : const Color(0xFF718078),
                    ),
                  ),
                  if (_isExpanded)
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: active ? _greenDark : const Color(0xFF48584E),
                          fontSize: 12,
                          fontWeight: active
                              ? FontWeight.w800
                              : FontWeight.w600,
                        ),
                      ),
                    ),
                  if (_isExpanded && active)
                    const Padding(
                      padding: EdgeInsets.only(right: 12),
                      child: Icon(Icons.circle, size: 6, color: _green),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAccountFooter(dynamic profile, AuthProvider authProvider) {
    final fullName = profile?.fullName ?? 'Account';
    final avatarUrl = profile?.avatarUrl;

    return Container(
      padding: EdgeInsets.fromLTRB(
        _isExpanded ? 13 : 9,
        11,
        _isExpanded ? 13 : 9,
        13,
      ),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: _border)),
      ),
      child: Column(
        children: [
          if (_isExpanded)
            Row(
              children: [
                _avatar(avatarUrl, fullName, radius: 16),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    fullName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF48584E),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'My Profile',
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    _closeDrawerIfNeeded(context);
                    context.push(AppRoutes.profile);
                  },
                  icon: const Icon(
                    Icons.settings_outlined,
                    size: 18,
                    color: Color(0xFF718078),
                  ),
                ),
              ],
            ),
          // Collapsed sidebar: the avatar opens the profile instead.
          if (!_isExpanded)
            Tooltip(
              message: 'My Profile',
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () {
                  _closeDrawerIfNeeded(context);
                  context.push(AppRoutes.profile);
                },
                child: _avatar(avatarUrl, fullName, radius: 16),
              ),
            ),
          const SizedBox(height: 8),
          Tooltip(
            message: _isExpanded ? '' : 'Sign Out',
            child: Material(
              color: const Color(0xFFFFF1F0),
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                // Ask first; the drawer stays open behind the dialog.
                onTap: () => confirmAndSignOut(context),
                child: SizedBox(
                  height: 43,
                  child: Row(
                    mainAxisAlignment: _isExpanded
                        ? MainAxisAlignment.start
                        : MainAxisAlignment.center,
                    children: [
                      const SizedBox(width: 15),
                      const Icon(
                        Icons.logout_rounded,
                        color: Color(0xFFC94B45),
                        size: 19,
                      ),
                      if (_isExpanded) ...[
                        const SizedBox(width: 11),
                        const Expanded(
                          child: Text(
                            'Sign Out',
                            style: TextStyle(
                              color: Color(0xFFC94B45),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const Padding(
                          padding: EdgeInsets.only(right: 13),
                          child: Icon(
                            Icons.arrow_forward_rounded,
                            color: Color(0xFFD98A85),
                            size: 16,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _closeDrawerIfNeeded(BuildContext context) {
    if (!widget.sidebarMode && Navigator.of(context).canPop()) {
      Navigator.pop(context);
    }
  }
}
