import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../widgets/staff_page_scaffold.dart';

/// Registrar reviews alumni verification requests from graduates who are
/// not in the records. Approving adds (or updates) the graduate record, so
/// the Registrar sends the login details from Student Accounts. The alumnus
/// is emailed the decision.
class AlumniRequestsScreen extends StatefulWidget {
  const AlumniRequestsScreen({super.key});

  @override
  State<AlumniRequestsScreen> createState() => _AlumniRequestsScreenState();
}

class _AlumniRequestsScreenState extends State<AlumniRequestsScreen>
    with SingleTickerProviderStateMixin {
  static const _statuses = ['Pending', 'Approved', 'Rejected'];
  static const Color _brandGreen = StaffPageScaffold.brandGreen;
  static const Color _brandGreenDark = StaffPageScaffold.brandGreenDark;

  late final TabController _tabController = TabController(
    length: _statuses.length,
    vsync: this,
  );

  List<Map<String, dynamic>> _requests = [];
  bool _isLoading = true;
  String? _busyId;

  final _client = Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _isLoading = true);

    try {
      final data = await _client
          .from('alumni_verification_requests')
          .select()
          .order('created_at', ascending: false)
          .limit(500);

      if (mounted) {
        setState(() => _requests = List<Map<String, dynamic>>.from(data));
      }
    } catch (e) {
      _snack('Could not load the requests: $e', error: true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ============================================================
  // ACTIONS
  // ============================================================

  Future<void> _viewProof(Map<String, dynamic> request) async {
    try {
      final url = await _client.storage
          .from('alumni_proofs')
          .createSignedUrl(request['proof_path'] as String, 600);

      if (!mounted) return;

      if (request['proof_type'] == 'application/pdf') {
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
        return;
      }

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          insetPadding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: InteractiveViewer(
                  maxScale: 5,
                  child: Image.network(
                    url,
                    fit: BoxFit.contain,
                    loadingBuilder: (context, child, progress) =>
                        progress == null
                        ? child
                        : const Padding(
                            padding: EdgeInsets.all(40),
                            child: CircularProgressIndicator(),
                          ),
                    errorBuilder: (context, error, stack) => const Padding(
                      padding: EdgeInsets.all(40),
                      child: Text('Could not load the photo.'),
                    ),
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      _snack('Could not open the proof: $e', error: true);
    }
  }

  Future<void> _approve(Map<String, dynamic> request) async {
    final idController = TextEditingController(
      text: (request['student_id'] as String?) ?? '',
    );
    final remarksController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          'Approve as graduate',
          style: GoogleFonts.poppins(fontWeight: FontWeight.bold),
        ),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Check the diploma or TOR against the school archive first. '
                'Approving adds ${_name(request)} to the records as a '
                'graduate of ${request['course']} '
                '(${request['year_graduated']}).',
                style: GoogleFonts.poppins(fontSize: 12.5),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: idController,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Student ID (from the archive)',
                  border: OutlineInputBorder(),
                ),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? 'Enter the Student ID from the archive'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: remarksController,
                decoration: const InputDecoration(
                  labelText: 'Remarks (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(dialogContext, true);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: _brandGreen,
              foregroundColor: Colors.white,
            ),
            child: const Text('Approve'),
          ),
        ],
      ),
    );

    final studentId = idController.text.trim().toUpperCase();
    final remarks = remarksController.text.trim();
    idController.dispose();
    remarksController.dispose();

    if (confirmed != true) return;

    await _review(request, 'approve', studentId: studentId, remarks: remarks);
  }

  Future<void> _reject(Map<String, dynamic> request) async {
    final reasonController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          'Reject request',
          style: GoogleFonts.poppins(fontWeight: FontWeight.bold),
        ),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: reasonController,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Reason (sent to the applicant)',
              hintText: 'e.g. No record found in the graduation list.',
              border: OutlineInputBorder(),
            ),
            validator: (value) =>
                (value ?? '').trim().isEmpty ? 'Enter the reason' : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(dialogContext, true);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade600,
              foregroundColor: Colors.white,
            ),
            child: const Text('Reject'),
          ),
        ],
      ),
    );

    final reason = reasonController.text.trim();
    reasonController.dispose();

    if (confirmed != true) return;

    await _review(request, 'reject', remarks: reason);
  }

  Future<void> _review(
    Map<String, dynamic> request,
    String decision, {
    String? studentId,
    String? remarks,
  }) async {
    final id = request['id'] as String;
    setState(() => _busyId = id);

    try {
      await _client.rpc(
        'review_alumni_request',
        params: {
          'p_request_id': id,
          'p_decision': decision,
          'p_student_id': studentId,
          'p_remarks': remarks,
        },
      );
    } catch (e) {
      if (mounted) setState(() => _busyId = null);
      final message = e is PostgrestException ? e.message : e.toString();
      _snack(message, error: true);
      return;
    }

    // The decision is saved; the email is a courtesy.
    var emailed = true;
    try {
      final response = await _client.functions.invoke(
        'student-registration',
        body: {'action': 'notify_alumni_decision', 'requestId': id},
      );
      final data = response.data;
      emailed = data is Map && data['success'] == true;
    } catch (e) {
      debugPrint('NOTIFY ALUMNI ERROR: $e');
      emailed = false;
    }

    if (!mounted) return;
    setState(() => _busyId = null);

    _snack(
      '${decision == 'approve' ? 'Approved' : 'Rejected'}. '
      '${emailed ? 'The applicant was emailed.' : 'The email could not be sent; please contact the applicant.'}',
      error: !emailed,
    );

    await _load();
  }

  void _snack(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.redAccent : _brandGreen,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String _name(Map<String, dynamic> r) => [
    r['first_name'],
    r['middle_name'],
    r['last_name'],
  ].where((p) => p != null && '$p'.trim().isNotEmpty).join(' ');

  // ============================================================
  // UI
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return StaffPageScaffold(
      title: 'Alumni Requests',
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _isLoading ? null : _load,
          icon: const Icon(Icons.refresh_rounded, color: _brandGreenDark),
        ),
      ],
      bottom: TabBar(
        controller: _tabController,
        labelColor: _brandGreenDark,
        indicatorColor: _brandGreen,
        labelStyle: GoogleFonts.poppins(fontWeight: FontWeight.w600),
        tabs: [
          for (final status in _statuses)
            Tab(
              text:
                  '$status (${_requests.where((r) => r['status'] == status).length})',
            ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                for (final status in _statuses) _buildList(status),
              ],
            ),
    );
  }

  Widget _buildList(String status) {
    final items = _requests.where((r) => r['status'] == status).toList();

    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          children: [
            const SizedBox(height: 80),
            Icon(Icons.inbox_outlined, size: 56, color: Colors.grey.shade400),
            const SizedBox(height: 10),
            Text(
              'No ${status.toLowerCase()} requests.',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(color: Colors.grey.shade600),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, i) => _buildCard(items[i]),
      ),
    );
  }

  Widget _buildCard(Map<String, dynamic> r) {
    final busy = _busyId == r['id'];
    final created = DateTime.tryParse('${r['created_at']}')?.toLocal();
    final pending = r['status'] == 'Pending';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8EFEA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _name(r),
                  style: GoogleFonts.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: _brandGreenDark,
                  ),
                ),
              ),
              if (created != null)
                Text(
                  DateFormat('MMM d, yyyy h:mm a').format(created),
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: Colors.grey.shade600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          _info(Icons.school_outlined, '${r['course']} · ${r['year_graduated']}'),
          _info(
            Icons.badge_outlined,
            r['status'] == 'Approved'
                ? 'Student ID: ${r['approved_student_id']}'
                : 'Student ID given: ${r['student_id'] ?? 'none'}',
          ),
          _info(Icons.email_outlined, '${r['personal_email']}'),
          if (r['contact_number'] != null)
            _info(Icons.phone_outlined, '${r['contact_number']}'),
          if ((r['remarks'] ?? '').toString().isNotEmpty)
            _info(Icons.notes_rounded, 'Remarks: ${r['remarks']}'),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: busy ? null : () => _viewProof(r),
                icon: const Icon(Icons.image_search_rounded, size: 18),
                label: const Text('View Diploma / TOR'),
                style: OutlinedButton.styleFrom(foregroundColor: _brandGreen),
              ),
              if (pending) ...[
                ElevatedButton.icon(
                  onPressed: busy ? null : () => _approve(r),
                  icon: busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.check_rounded, size: 18),
                  label: const Text('Approve'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _brandGreen,
                    foregroundColor: Colors.white,
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : () => _reject(r),
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: const Text('Reject'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red.shade600,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _info(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: Colors.grey.shade600),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: GoogleFonts.poppins(
                fontSize: 12.5,
                color: Colors.grey.shade800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
