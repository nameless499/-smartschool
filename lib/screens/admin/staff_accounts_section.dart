import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Admin: list of registrar / admin staff, with "Add Staff" and
/// deactivate / reactivate. Changes go through the manage-staff Edge
/// Function, which checks that the caller is an admin.
class StaffAccountsSection extends StatefulWidget {
  const StaffAccountsSection({super.key, this.onChanged});

  /// Called after a staff account is added or its status changes.
  final VoidCallback? onChanged;

  @override
  State<StaffAccountsSection> createState() => _StaffAccountsSectionState();
}

class _StaffAccountsSectionState extends State<StaffAccountsSection> {
  static const Color primary = Color(0xFF176B3A);
  static const Color textDark = Color(0xFF1D3025);

  final _client = Supabase.instance.client;

  List<Map<String, dynamic>> _staff = [];
  Set<String> _emailsWithLogin = {};
  bool _isLoading = true;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _isLoading = true);

    try {
      final results = await Future.wait([
        _client.from('staff').select().order('created_at'),
        _client.from('profiles').select('email').neq('role', 'student'),
      ]);

      if (!mounted) return;
      setState(() {
        _staff = List<Map<String, dynamic>>.from(results[0]);
        _emailsWithLogin = {
          for (final p in results[1])
            (p['email'] ?? '').toString().toLowerCase(),
        };
      });
    } catch (e) {
      _snack('Could not load the staff list: $e', error: true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<Map<String, dynamic>> _callManageStaff(
    Map<String, dynamic> body,
  ) async {
    try {
      final response = await _client.functions.invoke(
        'manage-staff',
        body: body,
      );
      final data = response.data;
      if (data is Map) return Map<String, dynamic>.from(data);
      return {'success': false, 'message': 'Unexpected response.'};
    } on FunctionException catch (e) {
      final details = e.details;
      if (details is Map && details['message'] != null) {
        return Map<String, dynamic>.from(details);
      }
      debugPrint('MANAGE STAFF ERROR: ${e.status} ${e.details}');
      return {
        'success': false,
        'message': 'The staff service is unavailable. Please try again.',
      };
    }
  }

  // ============================================================
  // ADD STAFF
  // ============================================================

  Future<void> _openAddDialog() async {
    final created = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AddStaffDialog(onSubmit: _callManageStaff),
    );

    if (created == null || !mounted) return;

    await _load();
    widget.onChanged?.call();
    if (!mounted) return;

    await _showCreatedDialog(created);
  }

  Future<void> _showCreatedDialog(Map<String, dynamic> result) async {
    final password = (result['temporaryPassword'] ?? '').toString();
    final emailed = result['emailed'] == true;
    final email = (result['email'] ?? '').toString();

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            const Icon(Icons.check_circle_rounded, color: primary),
            const SizedBox(width: 8),
            Text(
              'Staff Account Created',
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              emailed
                  ? 'The login details were emailed to $email.'
                  : 'The account was created, but the email could not be '
                        'sent. Give these details to the staff member '
                        'personally.',
              style: GoogleFonts.poppins(fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            Text(
              'Temporary password',
              style: GoogleFonts.poppins(
                fontSize: 11,
                color: Colors.grey.shade600,
              ),
            ),
            const SizedBox(height: 4),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFEAF5EE),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      password,
                      style: GoogleFonts.robotoMono(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copy',
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    onPressed: () =>
                        Clipboard.setData(ClipboardData(text: password)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'They sign in with this password, enter their Employee ID, '
              'then change the password in My Profile > Change Password.',
              style: GoogleFonts.poppins(
                fontSize: 11.5,
                color: Colors.grey.shade700,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(
              'Done',
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w700,
                color: primary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // ACTIVATE / DEACTIVATE
  // ============================================================

  Future<void> _setStatus(Map<String, dynamic> staff, bool active) async {
    final name = (staff['full_name'] ?? '').toString();

    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          active ? 'Reactivate $name?' : 'Deactivate $name?',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
        ),
        content: Text(
          active
              ? 'They will be able to sign in again.'
              : 'They will no longer be able to sign in. Their past work '
                    'and records are kept.',
          style: GoogleFonts.poppins(fontSize: 12.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: active ? primary : Colors.red,
              foregroundColor: Colors.white,
            ),
            child: Text(active ? 'Reactivate' : 'Deactivate'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _busyId = staff['id'] as String);

    final result = await _callManageStaff({
      'action': 'set_status',
      'staffId': staff['id'],
      'active': active,
    });

    if (!mounted) return;
    setState(() => _busyId = null);

    if (result['success'] == true) {
      _snack(active ? '$name was reactivated.' : '$name was deactivated.');
      await _load();
      widget.onChanged?.call();
    } else {
      _snack(result['message']?.toString() ?? 'Failed.', error: true);
    }
  }

  void _snack(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: GoogleFonts.poppins()),
        backgroundColor: error ? Colors.red : primary,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ============================================================
  // UI
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width > 600;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(wide ? 20 : 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE8EFEA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.09),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.badge_outlined, color: primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Staff Accounts',
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: textDark,
                      ),
                    ),
                    Text(
                      'Registrar staff and administrators',
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                onPressed: _isLoading ? null : _openAddDialog,
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                label: Text(
                  'Add Staff',
                  style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator(color: primary)),
            )
          else if (_staff.isEmpty)
            Text(
              'No staff yet.',
              style: GoogleFonts.poppins(color: Colors.grey.shade600),
            )
          else
            for (final s in _staff) _buildStaffRow(s),
        ],
      ),
    );
  }

  Widget _buildStaffRow(Map<String, dynamic> s) {
    final active = (s['status'] ?? 'Active') == 'Active';
    final role = (s['role'] ?? '').toString();
    final hasLogin = _emailsWithLogin.contains(
      (s['email'] ?? '').toString().toLowerCase(),
    );
    final busy = _busyId == s['id'];

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: active ? const Color(0xFFF8FBF9) : Colors.grey.shade100,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE8EFEA)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${s['full_name']}',
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: active ? textDark : Colors.grey,
                  ),
                ),
                Text(
                  '${s['employee_id']} · ${s['job_position']}',
                  style: GoogleFonts.poppins(
                    fontSize: 10.5,
                    color: Colors.grey.shade700,
                  ),
                ),
                Text(
                  '${s['email']}',
                  style: GoogleFonts.poppins(
                    fontSize: 10.5,
                    color: Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _chip(
                      role.toUpperCase(),
                      role == 'admin'
                          ? Colors.deepPurple
                          : const Color(0xFF2877B8),
                    ),
                    _chip(
                      active ? 'ACTIVE' : 'INACTIVE',
                      active ? primary : Colors.red,
                    ),
                    if (!hasLogin) _chip('NO LOGIN YET', Colors.orange),
                  ],
                ),
              ],
            ),
          ),
          busy
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : TextButton(
                  onPressed: () => _setStatus(s, !active),
                  style: TextButton.styleFrom(
                    foregroundColor: active ? Colors.red : primary,
                  ),
                  child: Text(active ? 'Deactivate' : 'Reactivate'),
                ),
        ],
      ),
    );
  }

  Widget _chip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: GoogleFonts.poppins(
          fontSize: 9,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

// ==============================================================
// ADD STAFF FORM
// ==============================================================

class _AddStaffDialog extends StatefulWidget {
  const _AddStaffDialog({required this.onSubmit});

  final Future<Map<String, dynamic>> Function(Map<String, dynamic>) onSubmit;

  @override
  State<_AddStaffDialog> createState() => _AddStaffDialogState();
}

class _AddStaffDialogState extends State<_AddStaffDialog> {
  final _formKey = GlobalKey<FormState>();
  final _employeeId = TextEditingController();
  final _fullName = TextEditingController();
  final _position = TextEditingController();
  final _email = TextEditingController();
  String _role = 'registrar';

  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _employeeId.dispose();
    _fullName.dispose();
    _position.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_formKey.currentState!.validate()) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    final email = _email.text.trim().toLowerCase();
    final result = await widget.onSubmit({
      'action': 'create',
      'employeeId': _employeeId.text.trim().toUpperCase(),
      'fullName': _fullName.text.trim(),
      'jobPosition': _position.text.trim(),
      'email': email,
      'role': _role,
    });

    if (!mounted) return;

    if (result['success'] == true) {
      Navigator.pop(context, {...result, 'email': email});
    } else {
      setState(() {
        _saving = false;
        _error = result['message']?.toString() ?? 'Could not add the staff.';
      });
    }
  }

  InputDecoration _decoration(String label, IconData icon, {String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: Icon(icon, size: 20),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      isDense: true,
    );
  }

  String? _required(String? value, String message) =>
      (value ?? '').trim().isEmpty ? message : null;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(
        'Add Staff',
        style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
      ),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _fullName,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.words,
                  decoration: _decoration('Full Name', Icons.person_outline),
                  validator: (v) => _required(v, 'Enter the full name'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _employeeId,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9-]')),
                    LengthLimitingTextInputFormatter(20),
                  ],
                  decoration: _decoration(
                    'Employee ID',
                    Icons.badge_outlined,
                    hint: 'e.g. REG005',
                  ),
                  validator: (v) => (v ?? '').trim().length < 3
                      ? 'Enter the Employee ID'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _position,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.words,
                  decoration: _decoration(
                    'Job Position',
                    Icons.work_outline,
                    hint: 'e.g. Records Officer',
                  ),
                  validator: (v) => _required(v, 'Enter the job position'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _email,
                  enabled: !_saving,
                  keyboardType: TextInputType.emailAddress,
                  decoration: _decoration(
                    'Email (their login)',
                    Icons.email_outlined,
                  ),
                  validator: (v) => RegExp(
                    r'^[\w.+-]+@([\w-]+\.)+[\w-]{2,}$',
                  ).hasMatch((v ?? '').trim())
                      ? null
                      : 'Enter a valid email address',
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _role,
                  decoration: _decoration(
                    'Role',
                    Icons.admin_panel_settings_outlined,
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'registrar',
                      child: Text('Registrar'),
                    ),
                    DropdownMenuItem(value: 'admin', child: Text('Admin')),
                  ],
                  onChanged: _saving
                      ? null
                      : (v) => setState(() => _role = v ?? 'registrar'),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: Colors.red.shade700,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  'A temporary password is created and emailed to them.',
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: Colors.grey.shade600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _saving ? null : _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF176B3A),
            foregroundColor: Colors.white,
          ),
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Create Account'),
        ),
      ],
    );
  }
}
