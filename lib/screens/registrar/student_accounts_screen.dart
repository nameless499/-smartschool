import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../services/student_account_service.dart';
import '../../widgets/app_alerts.dart';
import '../../widgets/pagination_bar.dart';
import '../../widgets/staff_page_scaffold.dart';

const Color _green = Color(0xFF006633);
const Color _greenDark = Color(0xFF004D26);
const Color _line = Color(0xFFDDE7E1);
const Color _muted = Color(0xFF55615A);
const Color _red = Color(0xFF912018);

/// The type names shown here, by students.student_category.
const Map<String, String> _typeNames = {
  'Student': 'Current',
  'Inactive': 'Inactive',
  'Alumni': 'Alumni',
  'Former': 'Former',
};

const Map<String, (Color, Color)> _typeColors = {
  'Current': (Color(0xFFDCEFE4), Color(0xFF004D26)),
  'Inactive': (Color(0xFFE6EEF6), Color(0xFF2E4A66)),
  'Alumni': (Color(0xFFFCEBC4), Color(0xFF6B4600)),
  'Former': (Color(0xFFE3E8EC), Color(0xFF36424B)),
};

enum _EmailFilter { all, notSent, sent, loggedIn }

/// Registrar page: every student record has an account (a username). The
/// Registrar selects students and sends them their username and a
/// temporary password by email. Students who already logged in are not
/// sent details again: they use Forgot password.
class StudentAccountsScreen extends StatefulWidget {
  const StudentAccountsScreen({super.key});

  @override
  State<StudentAccountsScreen> createState() => _StudentAccountsScreenState();
}

class _StudentAccountsScreenState extends State<StudentAccountsScreen> {
  final _service = StudentAccountService();
  final _search = TextEditingController();
  final _scroll = ScrollController();

  List<StudentAccount> _all = [];
  bool _loading = true;
  String? _loadError;

  String _type = 'All';
  _EmailFilter _email = _EmailFilter.all;
  final Set<String> _selected = {};
  int _page = 0;
  String _lastQuery = '';

  @override
  void initState() {
    super.initState();
    _search.addListener(() {
      if (_search.text == _lastQuery) return;
      _lastQuery = _search.text;
      setState(() => _page = 0);
    });
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final rows = await _service.fetchAccounts();
      if (!mounted) return;
      setState(() {
        _all = rows;
        // Drop selections that can no longer be sent to.
        final pickable = {
          for (final a in rows)
            if (a.canSelect) a.id,
        };
        _selected.retainAll(pickable);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError =
            'The student accounts could not be loaded. '
            'Check your connection and try again.';
      });
    }
  }

  String _typeOf(StudentAccount a) => _typeNames[a.category] ?? 'Current';

  bool _matchesEmail(StudentAccount a, _EmailFilter f) => switch (f) {
    _EmailFilter.all => true,
    _EmailFilter.notSent => a.state == AccountState.notSent,
    _EmailFilter.sent => a.state == AccountState.sent,
    _EmailFilter.loggedIn => a.state == AccountState.loggedIn,
  };

  List<StudentAccount> _filtered() {
    final q = _search.text.trim().toLowerCase();
    return _all.where((a) {
      if (_type != 'All' && _typeOf(a) != _type) return false;
      if (!_matchesEmail(a, _email)) return false;
      if (q.isEmpty) return true;
      return a.fullName.toLowerCase().contains(q) ||
          a.studentId.toLowerCase().contains(q) ||
          (a.username ?? '').contains(q) ||
          (a.email ?? '').contains(q);
    }).toList();
  }

  void _goToPage(int page) {
    setState(() => _page = page);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  // ------------------------------------------------------------------
  // SENDING
  // ------------------------------------------------------------------

  /// Resend: every selected student was sent details before.
  bool _isResend(List<StudentAccount> picked) =>
      picked.isNotEmpty && picked.every((a) => a.state == AccountState.sent);

  Future<void> _askSend() async {
    final picked = _all
        .where((a) => _selected.contains(a.id) && a.canSelect)
        .toList();
    if (picked.isEmpty) {
      showQuickToast(context, 'Select students first.');
      return;
    }

    final ok = picked.where((a) => a.hasEmail).toList();
    final noEmail = picked.where((a) => !a.hasEmail).toList();
    final again = ok.where((a) => a.state == AccountState.sent).length;
    final resend = _isResend(picked);
    final verb = resend ? 'Resend' : 'Send';

    if (ok.isEmpty) {
      await showAppAlert(
        context,
        kind: AlertKind.warning,
        title: 'Nothing to send',
        message:
            'None of the selected students has an email on record. Add it '
            "in the student's record first.",
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(
          '$verb login details to ${ok.length} '
          'student${ok.length == 1 ? '' : 's'}?',
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.w700,
            fontSize: 17,
            color: _greenDark,
          ),
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                resend
                    ? 'Each student gets a new email with their username and '
                          'a new temporary password. The old temporary '
                          'password stops working.'
                    : 'Each student gets an email with their username and a '
                          'temporary password. They log in with the username, '
                          'then change the password in Profile.'
                          '${again > 0 ? ' $again of them already got details before: their old temporary password stops working.' : ''}',
                style: GoogleFonts.poppins(fontSize: 13, height: 1.5),
              ),
              if (noEmail.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF6E0),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${noEmail.length} selected student'
                    '${noEmail.length == 1 ? ' is' : 's are'} skipped: no '
                    'email on record (${_names(noEmail)}). Add it in the '
                    "student's record.",
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      height: 1.45,
                      color: const Color(0xFF6B4600),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(backgroundColor: _green),
            child: Text('$verb to ${ok.length}'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) await _send(ok, resend);
  }

  String _names(List<StudentAccount> list) {
    final names = list.take(5).map((a) => a.fullName).join(', ');
    return list.length > 5 ? '$names and ${list.length - 5} more' : names;
  }

  Future<void> _send(List<StudentAccount> students, bool resend) async {
    final progress = ValueNotifier<int>(0);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          content: ValueListenableBuilder<int>(
            valueListenable: progress,
            builder: (_, done, _) => Row(
              children: [
                const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    color: _green,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    'Sending emails… $done of ${students.length}',
                    style: GoogleFonts.poppins(fontSize: 14),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    List<SendResult> results = const [];
    String? error;
    try {
      results = await _service.sendDetails(
        students.map((a) => a.id).toList(),
        onProgress: (done, _) => progress.value = done,
      );
    } catch (e) {
      error = e.toString().replaceFirst('Exception: ', '');
    }

    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    progress.dispose();

    final byId = {for (final a in students) a.id: a};
    final sent = results.where((r) => r.status == 'sent').toList();
    final notSent = results.where((r) => r.status != 'sent').toList();
    _selected.removeAll(sent.map((r) => r.id));

    final lines = <String>[
      if (sent.isNotEmpty)
        '${sent.length} email${sent.length == 1 ? '' : 's'} '
            '${resend ? 'resent' : 'sent'}. Each student got their username '
            'and a ${resend ? 'new ' : ''}temporary password.',
      if (notSent.isNotEmpty)
        'Not sent: ${notSent.map((r) => '${byId[r.id]?.fullName ?? r.id} (${r.reason ?? 'error'})').join('; ')}.',
      if (error != null)
        'Sending stopped: $error'
            '${results.isEmpty ? '' : ' The rest were not sent.'}',
    ];

    await showAppAlert(
      context,
      kind: error != null || sent.isEmpty
          ? AlertKind.warning
          : notSent.isNotEmpty
          ? AlertKind.info
          : AlertKind.success,
      title: sent.isEmpty
          ? 'Nothing was sent'
          : (resend ? 'Login details resent' : 'Login details sent'),
      message: lines.join('\n\n'),
    );
    await _load();
  }

  // ------------------------------------------------------------------
  // BUILD
  // ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return StaffPageScaffold(
      title: 'Student Accounts',
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading && _all.isEmpty) {
      return const Center(child: CircularProgressIndicator(color: _green));
    }
    if (_loadError != null && _all.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 60),
          Text(
            _loadError!,
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(fontSize: 14, color: _muted),
          ),
          const SizedBox(height: 14),
          Center(
            child: FilledButton(
              onPressed: _load,
              style: FilledButton.styleFrom(backgroundColor: _green),
              child: const Text('Try again'),
            ),
          ),
        ],
      );
    }

    final shown = _filtered();
    _page = PaginationBar.clampPage(_page, shown.length);
    final rows = PaginationBar.slice(shown, _page);

    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            color: _green,
            child: CustomScrollView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  sliver: SliverToBoxAdapter(child: _buildHeader(shown)),
                ),
                if (rows.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        'No students match these filters.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(
                          fontSize: 13.5,
                          color: _muted,
                        ),
                      ),
                    ),
                  )
                else ...[
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverList.builder(
                      itemCount: rows.length,
                      itemBuilder: (context, i) => _AccountTile(
                        account: rows[i],
                        type: _typeOf(rows[i]),
                        selected: _selected.contains(rows[i].id),
                        sharedWith: _sharedWith(rows[i]),
                        onToggle: rows[i].canSelect
                            ? () => setState(() {
                                if (!_selected.remove(rows[i].id)) {
                                  _selected.add(rows[i].id);
                                }
                              })
                            : null,
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    sliver: SliverToBoxAdapter(
                      child: PaginationBar(
                        page: _page,
                        totalItems: shown.length,
                        onPageChanged: _goToPage,
                        color: _green,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        _buildFooter(),
      ],
    );
  }

  /// Other students with the same email (e.g. siblings sharing a family
  /// email): fine, since each has their own username.
  List<String> _sharedWith(StudentAccount a) {
    if (!a.hasEmail) return const [];
    return _all
        .where((b) => b.id != a.id && b.email == a.email)
        .map((b) => b.fullName)
        .take(3)
        .toList();
  }

  Widget _buildHeader(List<StudentAccount> shown) {
    int count(bool Function(StudentAccount) test) => _all.where(test).length;

    final pickable = shown.where((a) => a.canSelect).toList();
    final selectedShown = pickable
        .where((a) => _selected.contains(a.id))
        .length;
    final allOn = pickable.isNotEmpty && selectedShown == pickable.length;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Send login details',
            style: GoogleFonts.poppins(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: _greenDark,
            ),
          ),
          Text(
            'Every student record has a username (initials + Student ID). '
            'Select students and send them their username and a temporary '
            'password at the email on record.',
            style: GoogleFonts.poppins(fontSize: 12.5, color: _muted),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, c) {
              final cards = [
                (
                  'Not sent yet',
                  count((a) => a.state == AccountState.notSent),
                  const Color(0xFFEEF1F3),
                  const Color(0xFF36424B),
                ),
                (
                  'Sent, not logged in yet',
                  count((a) => a.state == AccountState.sent),
                  const Color(0xFFFFF6E0),
                  const Color(0xFF6B4600),
                ),
                (
                  'Logged in',
                  count((a) => a.state == AccountState.loggedIn),
                  const Color(0xFFE8F5EC),
                  _greenDark,
                ),
              ];
              final width = c.maxWidth < 520
                  ? c.maxWidth
                  : (c.maxWidth - 20) / 3;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final (label, n, bg, fg) in cards)
                    Container(
                      width: width,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Text(
                            '$n',
                            style: GoogleFonts.poppins(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: fg,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              label,
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                color: fg,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          _filterRow('TYPE', [
            for (final t in ['All', 'Current', 'Inactive', 'Alumni', 'Former'])
              _pill(
                label:
                    '$t · ${t == 'All' ? _all.length : count((a) => _typeOf(a) == t)}',
                selected: _type == t,
                onTap: () => setState(() {
                  _type = t;
                  _page = 0;
                }),
              ),
          ]),
          const SizedBox(height: 8),
          _filterRow('EMAIL', [
            for (final (f, label) in [
              (_EmailFilter.all, 'All'),
              (_EmailFilter.notSent, 'Not sent'),
              (_EmailFilter.sent, 'Already sent'),
              (_EmailFilter.loggedIn, 'Logged in'),
            ])
              _pill(
                label: '$label · ${count((a) => _matchesEmail(a, f))}',
                selected: _email == f,
                onTap: () => setState(() {
                  _email = f;
                  _page = 0;
                }),
              ),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _search,
            decoration: InputDecoration(
              hintText: 'Search name, Student ID, username or email',
              prefixIcon: const Icon(Icons.search_rounded),
              isDense: true,
              filled: true,
              fillColor: const Color(0xFFF8FBF9),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFC9D6CE)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFC9D6CE)),
              ),
            ),
          ),
          if (pickable.isNotEmpty) ...[
            const SizedBox(height: 8),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() {
                if (allOn) {
                  _selected.removeAll(pickable.map((a) => a.id));
                } else {
                  _selected.addAll(pickable.map((a) => a.id));
                }
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Checkbox(
                      value: allOn
                          ? true
                          : selectedShown == 0
                          ? false
                          : null,
                      tristate: true,
                      activeColor: _green,
                      onChanged: (_) => setState(() {
                        if (allOn) {
                          _selected.removeAll(pickable.map((a) => a.id));
                        } else {
                          _selected.addAll(pickable.map((a) => a.id));
                        }
                      }),
                    ),
                    Expanded(
                      child: Text(
                        'Select all ${pickable.length} shown'
                        '${shown.length > pickable.length ? ' (logged-in students are left out)' : ''}',
                        style: GoogleFonts.poppins(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _greenDark,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _filterRow(String label, List<Widget> pills) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 52,
          child: Padding(
            padding: const EdgeInsets.only(top: 9),
            child: Text(
              label,
              style: GoogleFonts.poppins(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: _muted,
                letterSpacing: .5,
              ),
            ),
          ),
        ),
        Expanded(child: Wrap(spacing: 8, runSpacing: 8, children: pills)),
      ],
    );
  }

  Widget _buildFooter() {
    final selectedAll = _all.where((a) => _selected.contains(a.id)).toList();
    final hiddenByFilters =
        selectedAll.length -
        _filtered().where((a) => _selected.contains(a.id)).length;

    final Widget content;
    if (_email == _EmailFilter.loggedIn) {
      content = Text(
        'These students already logged in, so their login details are not '
        'sent again. If one forgets the password, they tap Forgot password '
        'on the login screen.',
        style: GoogleFonts.poppins(fontSize: 12.5, color: _muted),
      );
    } else {
      final resend = selectedAll.isEmpty
          ? _email == _EmailFilter.sent
          : _isResend(selectedAll);
      final label =
          '${resend ? 'Resend' : 'Send'} login details'
          '${selectedAll.isEmpty ? '' : ' (${selectedAll.length})'}';
      content = Row(
        children: [
          Expanded(
            child: Text(
              selectedAll.isEmpty
                  ? 'Tick students, or use Select all.'
                  : '${selectedAll.length} selected'
                        '${hiddenByFilters > 0 ? ' ($hiddenByFilters hidden by the filters)' : ''}',
              style: GoogleFonts.poppins(fontSize: 12.5, color: _muted),
            ),
          ),
          if (selectedAll.isNotEmpty)
            TextButton(
              onPressed: () => setState(_selected.clear),
              child: const Text('Clear'),
            ),
          const SizedBox(width: 6),
          FilledButton.icon(
            onPressed: selectedAll.isEmpty ? null : _askSend,
            icon: const Icon(Icons.send_rounded, size: 18),
            label: Text(label),
            style: FilledButton.styleFrom(
              backgroundColor: _green,
              minimumSize: const Size(0, 46),
              textStyle: GoogleFonts.poppins(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: _line)),
      ),
      child: SafeArea(top: false, child: content),
    );
  }
}

/// Small rounded filter button.
Widget _pill({
  required String label,
  required bool selected,
  required VoidCallback onTap,
}) {
  return Material(
    color: selected ? _green : Colors.white,
    shape: StadiumBorder(
      side: BorderSide(color: selected ? _green : const Color(0xFFC9D6CE)),
    ),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Text(
          label,
          style: GoogleFonts.poppins(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : _greenDark,
          ),
        ),
      ),
    ),
  );
}

Widget _chip(String label, Color bg, Color fg) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: GoogleFonts.poppins(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: fg,
      ),
    ),
  );
}

class _AccountTile extends StatelessWidget {
  const _AccountTile({
    required this.account,
    required this.type,
    required this.selected,
    required this.sharedWith,
    required this.onToggle,
  });

  final StudentAccount account;
  final String type;
  final bool selected;
  final List<String> sharedWith;

  /// Null for students who already logged in: they cannot be selected.
  final VoidCallback? onToggle;

  static String _date(DateTime? d) {
    if (d == null) return '';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[d.month - 1]} ${d.day}, ${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final a = account;
    final (typeBg, typeFg) = _typeColors[type]!;

    final (stateLabel, stateBg, stateFg, stateNote) = switch (a.state) {
      AccountState.loggedIn => (
        'Logged in',
        const Color(0xFFE8F5EC),
        _greenDark,
        a.loginEmail != null && !a.loginEmail!.contains('@students.')
            ? 'Logs in with ${a.loginEmail}'
            : a.lastSignInAt != null
            ? 'Last login ${_date(a.lastSignInAt)}'
            : '',
      ),
      AccountState.sent => (
        'Sent',
        const Color(0xFFFFF6E0),
        const Color(0xFF6B4600),
        a.sentAt != null
            ? 'Sent ${_date(a.sentAt)} · not logged in yet'
            : 'Not logged in yet',
      ),
      AccountState.notSent => (
        'Not sent',
        const Color(0xFFEEF1F3),
        const Color(0xFF36424B),
        a.hasEmail ? 'Ready to send' : "Can't send yet",
      ),
    };

    final emailNote = !a.hasEmail
        ? (type == 'Current' || type == 'Inactive'
              ? 'Comes with the next scanned form'
              : "Add it in the student's record")
        : sharedWith.isNotEmpty
        ? 'Shared with ${sharedWith.join(', ')} (OK: different usernames)'
        : '';

    final studentInfo = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                a.fullName.isEmpty ? a.studentId : a.fullName,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            _chip(type, typeBg, typeFg),
          ],
        ),
        Text(
          [
            a.studentId,
            a.course,
            a.yearLevel,
          ].where((x) => x.trim().isNotEmpty).join(' · '),
          style: GoogleFonts.poppins(fontSize: 11.5, color: _muted),
        ),
      ],
    );

    final loginInfo = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectableText(
          a.username ?? '—',
          style: GoogleFonts.robotoMono(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: _greenDark,
          ),
        ),
        Text(
          a.hasEmail ? 'to ${a.email}' : 'No email on record',
          style: GoogleFonts.poppins(
            fontSize: 11.5,
            color: a.hasEmail ? _muted : _red,
          ),
        ),
        if (emailNote.isNotEmpty)
          Text(
            emailNote,
            style: GoogleFonts.poppins(fontSize: 10.5, color: _muted),
          ),
      ],
    );

    final stateInfo = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _chip(stateLabel, stateBg, stateFg),
        if (stateNote.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              stateNote,
              style: GoogleFonts.poppins(fontSize: 10.5, color: _muted),
            ),
          ),
      ],
    );

    final checkbox = SizedBox(
      width: 40,
      child: onToggle == null
          ? const SizedBox.shrink()
          : Checkbox(
              value: selected,
              activeColor: _green,
              onChanged: (_) => onToggle!(),
            ),
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: selected ? const Color(0xFFF1F8F4) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: selected ? const Color(0xFF9CC7AF) : _line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 14, 10),
          child: LayoutBuilder(
            builder: (context, c) {
              if (c.maxWidth < 640) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    checkbox,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          studentInfo,
                          const SizedBox(height: 8),
                          loginInfo,
                          const SizedBox(height: 8),
                          stateInfo,
                        ],
                      ),
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  checkbox,
                  Expanded(flex: 5, child: studentInfo),
                  const SizedBox(width: 12),
                  Expanded(flex: 5, child: loginInfo),
                  const SizedBox(width: 12),
                  SizedBox(width: 170, child: stateInfo),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
