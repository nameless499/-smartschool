import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../widgets/app_alerts.dart';
import '../../widgets/pagination_bar.dart';
import '../../widgets/staff_page_scaffold.dart';

const Color _green = Color(0xFF006633);
const Color _greenDark = Color(0xFF004D26);
const Color _line = Color(0xFFDDE7E1);
const Color _muted = Color(0xFF55615A);
const Color _orange = Color(0xFF9A4A00);

/// One student shown on the Graduates page or in the import pop-up.
class _Grad {
  _Grad(Map<String, dynamic> row, {this.hasForm = true})
    : rowId = (row['id'] ?? '').toString(),
      studentId = (row['student_id'] ?? '').toString(),
      name = (row['full_name'] ?? '').toString().trim(),
      course = (row['course'] ?? '').toString().trim(),
      yearLevel = (row['year_level'] ?? '').toString(),
      standing = (row['academic_standing'] ?? 'Regular').toString(),
      enrollment = (row['enrollment_status'] ?? '').toString(),
      schoolYearEnrolled = (row['school_year'] ?? '').toString(),
      yearGraduated = (row['year_graduated'] ?? '').toString().trim();

  final String rowId;
  final String studentId;
  final String name;
  final String course;
  String yearLevel;
  final String standing;
  String enrollment;
  final String schoolYearEnrolled;
  String yearGraduated;

  /// Has an enrollment form for the current term. Students without one
  /// may have stopped, so they are not offered for Graduating.
  final bool hasForm;

  bool get isAlumni => enrollment == 'Graduated';
  bool get isEnrolled => enrollment == 'Enrolled';
  bool get isGraduating => isEnrolled && yearLevel == 'Graduating';
  bool get isFourthYear => isEnrolled && yearLevel == '4th Year';

  String get status => isAlumni ? 'Alumni' : 'Graduating';

  /// Graduating students belong to the school year they are enrolled in;
  /// alumni to the school year that ended in their graduation year.
  String get schoolYear {
    if (isAlumni) {
      final y = int.tryParse(yearGraduated);
      return y == null ? '' : '${y - 1}-$y';
    }
    return schoolYearEnrolled;
  }

  String get displayName => name.isEmpty ? studentId : name;
}

/// Registrar page: graduating students and alumni, filtered by status and
/// school year. "Import graduates" opens the pop-up that moves enrolled
/// 4th-year students to Graduating and graduating students to Alumni.
class GraduatesScreen extends StatefulWidget {
  const GraduatesScreen({super.key});

  @override
  State<GraduatesScreen> createState() => _GraduatesScreenState();
}

class _GraduatesScreenState extends State<GraduatesScreen> {
  final _search = TextEditingController();

  List<_Grad> _all = [];
  String? _currentSchoolYear;

  /// e.g. '2nd Semester 2026-2027'.
  String? _currentTerm;
  bool _loading = true;
  String? _loadError;

  String _status = 'All'; // All | Graduating | Alumni
  String _schoolYear = 'All';

  /// Current page of the list, 0-based.
  int _page = 0;
  String _lastQuery = '';
  final _scroll = ScrollController();

  static const _columns =
      'id, student_id, full_name, course, year_level, academic_standing, '
      'enrollment_status, school_year, year_graduated';

  @override
  void initState() {
    super.initState();
    _search.addListener(() {
      // Fires on cursor moves too; only a new query goes back to page 1.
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

  void _goToPage(int page) {
    setState(() => _page = page);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });

    final client = Supabase.instance.client;

    try {
      Future<List<Map<String, dynamic>>> fetchAll(
        PostgrestFilterBuilder<List<Map<String, dynamic>>> Function() query,
      ) async {
        const pageSize = 1000;
        final rows = <Map<String, dynamic>>[];
        for (var from = 0; ; from += pageSize) {
          final page = await query()
              .order('full_name')
              .range(from, from + pageSize - 1);
          rows.addAll(page);
          if (page.length < pageSize) break;
        }
        return rows;
      }

      final current = await fetchAll(
        () => client
            .from('students')
            .select(_columns)
            .eq('enrollment_status', 'Enrolled')
            .inFilter('year_level', ['4th Year', 'Graduating']),
      );
      final alumni = await fetchAll(
        () => client
            .from('students')
            .select(_columns)
            .eq('enrollment_status', 'Graduated'),
      );

      String? schoolYear;
      String? semester;
      try {
        final term = await client
            .from('academic_terms')
            .select('school_year, semester')
            .eq('is_current', true)
            .maybeSingle();
        schoolYear = term?['school_year']?.toString();
        semester = term?['semester']?.toString();
      } catch (_) {
        schoolYear = null;
      }

      // Who has an enrollment form for the current term. With no current
      // term set there is nothing to check against.
      Set<String>? withForm;
      if (schoolYear != null && semester != null) {
        final ids = current.map((r) => r['id'].toString()).toList();
        withForm = {};
        for (var i = 0; i < ids.length; i += 200) {
          final rows = await client
              .from('enrollments')
              .select('student_row_id')
              .eq('school_year', schoolYear)
              .eq('semester', semester)
              .inFilter(
                'student_row_id',
                ids.sublist(i, i + 200 > ids.length ? ids.length : i + 200),
              );
          withForm.addAll(rows.map((r) => r['student_row_id'].toString()));
        }
      }

      if (!mounted) return;
      setState(() {
        _all = [
          for (final r in current)
            _Grad(
              r,
              hasForm:
                  withForm == null || withForm.contains(r['id'].toString()),
            ),
          ...alumni.map(_Grad.new),
        ];
        _currentTerm = semester == null ? null : '$semester $schoolYear';
        _currentSchoolYear = schoolYear;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'Could not load the students. Please try again.';
      });
    }
  }

  /// Only graduating students and alumni appear on this page.
  List<_Grad> get _listed =>
      _all.where((s) => s.isGraduating || s.isAlumni).toList();

  List<String> get _schoolYears {
    final years =
        _listed
            .map((s) => s.schoolYear)
            .where((y) => y.isNotEmpty)
            .toSet()
            .toList()
          ..sort((a, b) => b.compareTo(a));
    return ['All', ...years];
  }

  List<_Grad> _filtered() {
    final q = _search.text.trim().toLowerCase();
    return _listed.where((s) {
      if (_schoolYear != 'All' && s.schoolYear != _schoolYear) return false;
      if (_status != 'All' && s.status != _status) return false;
      if (q.isNotEmpty &&
          !s.name.toLowerCase().contains(q) &&
          !s.studentId.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList()..sort((a, b) {
      // Graduating first, then the newest alumni.
      final byStatus = (a.isAlumni ? 1 : 0).compareTo(b.isAlumni ? 1 : 0);
      if (byStatus != 0) return byStatus;
      final byYear = b.schoolYear.compareTo(a.schoolYear);
      if (byYear != 0) return byYear;
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
  }

  Future<void> _openImport() async {
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ImportGraduatesDialog(
        students: _all,
        schoolYear: _currentSchoolYear,
        term: _currentTerm,
      ),
    );
    if (changed == true && mounted) {
      setState(() {
        _status = 'All';
        _schoolYear = 'All';
        _page = 0;
      });
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return StaffPageScaffold(
      title: 'Graduates',
      body: RefreshIndicator(
        color: _green,
        onRefresh: _load,
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: _green));
    }

    if (_loadError != null) {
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

    final all = _filtered();
    _page = PaginationBar.clampPage(_page, all.length);
    final rows = PaginationBar.slice(all, _page);
    final years = _schoolYears;
    if (!years.contains(_schoolYear)) _schoolYear = 'All';

    final inYear = _listed
        .where((s) => _schoolYear == 'All' || s.schoolYear == _schoolYear)
        .toList();
    final counts = {
      'All': inYear.length,
      'Graduating': inYear.where((s) => s.isGraduating).length,
      'Alumni': inYear.where((s) => s.isAlumni).length,
    };

    return CustomScrollView(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          sliver: SliverToBoxAdapter(child: _buildHeader(counts, years)),
        ),
        if (rows.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                _listed.isEmpty
                    ? 'No graduating students or alumni yet. '
                          'Press “Import graduates” to start.'
                    : 'No students with this status and school year.',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(fontSize: 13.5, color: _muted),
              ),
            ),
          )
        else ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            sliver: SliverList.builder(
              itemCount: rows.length,
              itemBuilder: (context, i) => _FadeIn(
                key: ValueKey(
                  '${rows[i].studentId}-$_status-$_schoolYear-$_page-'
                  '${rows[i].status}',
                ),
                index: i,
                child: _GradTile(student: rows[i]),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            sliver: SliverToBoxAdapter(
              child: PaginationBar(
                page: _page,
                totalItems: all.length,
                onPageChanged: _goToPage,
                color: _green,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildHeader(Map<String, int> counts, List<String> years) {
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
          Wrap(
            spacing: 14,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Graduating students and alumni',
                      style: GoogleFonts.poppins(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: _greenDark,
                      ),
                    ),
                    Text(
                      'Graduated students become Alumni automatically.',
                      style: GoogleFonts.poppins(fontSize: 12.5, color: _muted),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: _openImport,
                icon: const Icon(Icons.school_outlined, size: 19),
                label: const Text('Import graduates'),
                style: FilledButton.styleFrom(
                  backgroundColor: _green,
                  minimumSize: const Size(0, 46),
                  textStyle: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final s in ['All', 'Graduating', 'Alumni'])
                _pill(
                  label: '$s · ${counts[s]}',
                  selected: _status == s,
                  onTap: () => setState(() {
                    _status = s;
                    _page = 0;
                  }),
                ),
              const SizedBox(width: 6),
              _schoolYearPicker(years),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _search,
            decoration: InputDecoration(
              hintText: 'Search name or student ID',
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
        ],
      ),
    );
  }

  Widget _schoolYearPicker(List<String> years) {
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FBF9),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFC9D6CE)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: _schoolYear,
          borderRadius: BorderRadius.circular(12),
          style: GoogleFonts.poppins(fontSize: 13, color: Colors.black87),
          items: [
            for (final y in years)
              DropdownMenuItem(
                value: y,
                child: Text(y == 'All' ? 'All school years' : 'S.Y. $y'),
              ),
          ],
          onChanged: (v) => setState(() {
            _schoolYear = v ?? 'All';
            _page = 0;
          }),
        ),
      ),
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
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Text(
          label,
          style: GoogleFonts.poppins(
            fontSize: 12.5,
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
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: GoogleFonts.poppins(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: fg,
      ),
    ),
  );
}

class _GradTile extends StatelessWidget {
  const _GradTile({required this.student});

  final _Grad student;

  @override
  Widget build(BuildContext context) {
    final s = student;
    final details = [
      s.studentId,
      if (s.course.isNotEmpty) s.course,
      if (s.schoolYear.isNotEmpty) 'S.Y. ${s.schoolYear}',
    ].join(' · ');

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _line),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.displayName,
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  details,
                  style: GoogleFonts.poppins(fontSize: 12, color: _muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          s.isAlumni
              ? _chip('Alumni', const Color(0xFFE8F5E9), _green)
              : _chip('Graduating', const Color(0xFFFFF3E0), _orange),
        ],
      ),
    );
  }
}

/// Fades and slides a list item in, one after another.
class _FadeIn extends StatelessWidget {
  const _FadeIn({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) return child;

    final delay = (index.clamp(0, 12)) * 35;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 260 + delay),
      curve: Interval(delay / (260 + delay), 1, curve: Curves.easeOutCubic),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 14),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

// ============================================================
// IMPORT POP-UP
// ============================================================

class _ImportGraduatesDialog extends StatefulWidget {
  const _ImportGraduatesDialog({
    required this.students,
    required this.schoolYear,
    required this.term,
  });

  /// Shared with the page: changes made here show up there when it closes.
  final List<_Grad> students;
  final String? schoolYear;
  final String? term;

  @override
  State<_ImportGraduatesDialog> createState() => _ImportGraduatesDialogState();
}

class _ImportGraduatesDialogState extends State<_ImportGraduatesDialog> {
  bool _onGraduatingTab = false;
  bool _showHidden = false;
  bool _busy = false;

  /// Current page of the shown list, 0-based.
  int _page = 0;
  final _listScroll = ScrollController();

  @override
  void dispose() {
    _listScroll.dispose();
    super.dispose();
  }

  void _goToPage(int page) {
    setState(() => _page = page);
    if (_listScroll.hasClients) _listScroll.jumpTo(0);
  }

  bool _changed = false;
  String? _done;

  /// Student IDs ticked on the current tab. Only these are added or marked.
  final Set<String> _selected = {};

  List<_Grad> _selectedIn(List<_Grad> shown) =>
      shown.where((s) => _selected.contains(s.studentId)).toList();

  void _toggle(_Grad s) => setState(() {
    if (!_selected.remove(s.studentId)) _selected.add(s.studentId);
  });

  void _toggleAll(List<_Grad> shown) => setState(() {
    if (shown.every((s) => _selected.contains(s.studentId))) {
      _selected.clear();
    } else {
      _selected.addAll(shown.map((s) => s.studentId));
    }
  });

  /// Enrolled 4th-year students with a form for this term.
  List<_Grad> get _fourthYear =>
      widget.students.where((s) => s.isFourthYear && s.hasForm).toList()
        ..sort((a, b) => a.displayName.compareTo(b.displayName));

  /// Enrolled 4th-year students with no form for this term: they may have
  /// stopped, so they are not offered.
  List<_Grad> get _noForm =>
      widget.students.where((s) => s.isFourthYear && !s.hasForm).toList()
        ..sort((a, b) => a.displayName.compareTo(b.displayName));
  List<_Grad> get _graduating =>
      widget.students.where((s) => s.isGraduating).toList()
        ..sort((a, b) => a.displayName.compareTo(b.displayName));

  Future<bool> _confirm(String title, String message, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          title,
          style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 17),
        ),
        content: Text(message, style: GoogleFonts.poppins(fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _green),
            onPressed: () => Navigator.pop(c, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _addToGraduating(List<_Grad> list) async {
    final ok = await _confirm(
      'Add ${list.length} to Graduating?',
      'These 4th-year students will be on the Graduating list of '
          'S.Y. ${widget.schoolYear ?? 'this school year'}.',
      'Add to Graduating',
    );
    if (!ok) return;

    await _run(() async {
      final result = await Supabase.instance.client.rpc(
        'mark_students_graduating',
        params: {'p_student_ids': list.map((s) => s.studentId).toList()},
      );
      final count = result is Map ? result['graduating_count'] ?? 0 : 0;
      for (final s in list) {
        s.yearLevel = 'Graduating';
      }
      return '$count student(s) added to Graduating.';
    });
  }

  /// A school year runs mid-June to April: S.Y. 2026-2027 students can be
  /// marked Graduated from April 1, 2027. The database checks this too.
  DateTime? get _graduationOpens {
    final sy = widget.schoolYear ?? '';
    if (!RegExp(r'^\d{4}-\d{4}$').hasMatch(sy)) return null;
    return DateTime(int.parse(sy.substring(5)), 4, 1);
  }

  bool get _schoolYearOngoing {
    final opens = _graduationOpens;
    return opens != null && DateTime.now().isBefore(opens);
  }

  String get _opensLabel {
    final opens = _graduationOpens;
    return opens == null ? '' : 'April 1, ${opens.year}';
  }

  Future<void> _markGraduated(List<_Grad> list) async {
    if (_schoolYearOngoing) {
      await showAppAlert(
        context,
        kind: AlertKind.warning,
        title: 'School year is still ongoing',
        message:
            'S.Y. ${widget.schoolYear} ends in April ${_graduationOpens!.year}. '
            'You can mark students as Graduated from $_opensLabel.',
      );
      return;
    }

    // Final check: the Registrar removes anyone who is not graduating
    // (e.g. enrolled for the last semester, then stopped).
    final removed = await showDialog<Map<String, _Removal>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _FinalCheckDialog(students: list),
    );
    if (removed == null) return;

    final graduates = list.where((s) => !removed.containsKey(s.studentId));
    final dropped = list.where((s) => removed[s.studentId] == _Removal.dropped);
    final kept = list.where((s) => removed[s.studentId] == _Removal.keep);

    await _run(() async {
      final result = await Supabase.instance.client.rpc(
        'finish_graduation',
        params: {
          'p_graduated': graduates.map((s) => s.studentId).toList(),
          'p_dropped': dropped.map((s) => s.studentId).toList(),
          'p_keep': kept.map((s) => s.studentId).toList(),
        },
      );
      final map = result is Map ? result : const {};
      final year = (map['year_graduated'] ?? '').toString();
      final skipped = (map['skipped'] as List?)?.cast<Object?>() ?? const [];
      for (final s in graduates) {
        if (skipped.contains(s.name)) continue;
        s.enrollment = 'Graduated';
        if (year.isNotEmpty) s.yearGraduated = year;
      }
      for (final s in dropped) {
        s.enrollment = 'Dropped';
        s.yearLevel = '4th Year';
      }
      for (final s in kept) {
        s.yearLevel = '4th Year';
      }

      final count = map['graduated_count'] ?? 0;
      return [
        '$count student(s) are now Alumni'
            '${year.isEmpty ? '' : ' (Class of $year)'} and can request '
            'graduate documents.',
        if (dropped.isNotEmpty)
          '${dropped.map((s) => s.displayName).join(', ')}: marked Dropped, '
              'now a Former Student.',
        if (kept.isNotEmpty)
          '${kept.map((s) => s.displayName).join(', ')}: back to 4th Year.',
        if (skipped.isNotEmpty)
          'Not marked (no longer enrolled or not on the Graduating list): '
              '${skipped.join(', ')}.',
      ].join(' ');
    });
  }

  Future<void> _run(Future<String> Function() action) async {
    setState(() {
      _busy = true;
      _done = null;
    });
    try {
      final message = await action();
      if (!mounted) return;
      setState(() {
        _changed = true;
        _done = message;
        _selected.clear();
      });
    } catch (e) {
      if (!mounted) return;
      await showAppAlert(
        context,
        kind: AlertKind.error,
        message: e is PostgrestException
            ? e.message
            : 'Could not save the change. Please try again.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final fourth = _fourthYear;
    final noForm = _noForm;
    final graduating = _graduating;

    final List<_Grad> shown;
    final String hint;
    final String empty;
    final String note;
    final String actionLabel;
    final VoidCallback? action;

    if (_onGraduatingTab) {
      shown = graduating;
    } else {
      shown = fourth;
    }
    final picked = _selectedIn(shown);
    final allPicked = shown.isNotEmpty && picked.length == shown.length;

    if (_onGraduatingTab) {
      hint =
          'Tick the students who will graduate. Marking them Graduated makes '
          'them Alumni right away.';
      empty = 'No graduating students left. They are now Alumni.';
      note = _schoolYearOngoing
          ? 'School year ongoing · available from $_opensLabel.'
          : '${picked.length} of ${shown.length} selected.';
      actionLabel = 'Mark ${picked.length} as Graduated';
      action = picked.isEmpty ? null : () => _markGraduated(picked);
    } else {
      hint =
          'Enrolled 4th-year students with an enrollment form for '
          '${widget.term ?? 'this semester'}. Tick the ones to add.';
      empty = 'No 4th-year students left to add.';
      note = '${picked.length} of ${shown.length} selected.';
      actionLabel = 'Add ${picked.length} to Graduating';
      action = picked.isEmpty ? null : () => _addToGraduating(picked);
    }

    _page = PaginationBar.clampPage(_page, shown.length);
    final pageRows = PaginationBar.slice(shown, _page);

    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 640,
          maxHeight: size.height * 0.88,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 16, 12, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Import graduates'
                      '${widget.schoolYear == null ? '' : ' · ${widget.schoolYear}'}',
                      style: GoogleFonts.poppins(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: _greenDark,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: _busy
                        ? null
                        : () => Navigator.pop(context, _changed),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xFFEDF2EF))),
              ),
              child: Row(
                children: [
                  _tab('4th Year', fourth.length, !_onGraduatingTab, () {
                    setState(() {
                      _onGraduatingTab = false;
                      _done = null;
                      _page = 0;
                      _selected.clear();
                    });
                  }),
                  _tab('Graduating', graduating.length, _onGraduatingTab, () {
                    setState(() {
                      _onGraduatingTab = true;
                      _done = null;
                      _page = 0;
                      _selected.clear();
                    });
                  }),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                controller: _listScroll,
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(22, 14, 22, 14),
                children: [
                  if (!_onGraduatingTab && noForm.isNotEmpty) ...[
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _showHidden = !_showHidden),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF6E0),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'Not shown: ${noForm.length} enrolled 4th-year '
                          'student${noForm.length == 1 ? '' : 's'} with no '
                          'enrollment form for '
                          '${widget.term ?? 'this semester'}. They may have '
                          'stopped. They appear here once their form is '
                          'scanned. ${_showHidden ? 'Hide' : 'Show names'}'
                          '${_showHidden ? ':\n${noForm.map((s) => s.displayName).join(', ')}' : ''}',
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            height: 1.45,
                            color: const Color(0xFF6B4600),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Text(
                    hint,
                    style: GoogleFonts.poppins(fontSize: 12.5, color: _muted),
                  ),
                  const SizedBox(height: 10),
                  if (_done != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE8F5E9),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.check_circle_rounded,
                            color: _green,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _done!,
                              style: GoogleFonts.poppins(
                                fontSize: 12.5,
                                color: _greenDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (shown.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Text(
                        empty,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(
                          fontSize: 13.5,
                          color: _muted,
                        ),
                      ),
                    )
                  else ...[
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: _busy ? null : () => _toggleAll(shown),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(2, 0, 8, 6),
                        child: Row(
                          children: [
                            Checkbox(
                              value: allPicked
                                  ? true
                                  : (picked.isEmpty ? false : null),
                              tristate: true,
                              activeColor: _green,
                              onChanged: _busy
                                  ? null
                                  : (_) => _toggleAll(shown),
                            ),
                            Text(
                              'Select all (${shown.length})',
                              style: GoogleFonts.poppins(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: _greenDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    for (var i = 0; i < pageRows.length; i++)
                      _FadeIn(
                        key: ValueKey(
                          '${pageRows[i].studentId}-$_onGraduatingTab-'
                          '$_page',
                        ),
                        index: i,
                        child: _candidateTile(pageRows[i]),
                      ),
                  ],
                ],
              ),
            ),
            if (PaginationBar.pageCount(shown.length) > 1)
              Container(
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: Color(0xFFEDF2EF))),
                ),
                child: PaginationBar(
                  page: _page,
                  totalItems: shown.length,
                  onPageChanged: _goToPage,
                  color: _green,
                  padding: const EdgeInsets.fromLTRB(22, 2, 14, 2),
                ),
              ),
            Container(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 14),
              decoration: const BoxDecoration(
                color: Color(0xFFFAFCFB),
                border: Border(top: BorderSide(color: Color(0xFFEDF2EF))),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 10,
                children: [
                  Text(
                    note,
                    style: GoogleFonts.poppins(fontSize: 12.5, color: _muted),
                  ),
                  FilledButton(
                    onPressed: _busy ? null : action,
                    style: FilledButton.styleFrom(
                      backgroundColor: _green,
                      minimumSize: const Size(0, 46),
                      textStyle: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.4,
                              color: Colors.white,
                            ),
                          )
                        : Text(actionLabel),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tab(String label, int count, bool selected, VoidCallback onTap) {
    return InkWell(
      onTap: _busy ? null : onTap,
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? _green : Colors.transparent,
              width: 3,
            ),
          ),
        ),
        child: Row(
          children: [
            Text(
              label,
              style: GoogleFonts.poppins(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: selected ? _greenDark : _muted,
              ),
            ),
            const SizedBox(width: 6),
            _chip(
              '$count',
              selected ? _green : const Color(0xFFE6EEE9),
              selected ? Colors.white : const Color(0xFF3B4A41),
            ),
          ],
        ),
      ),
    );
  }

  Widget _candidateTile(_Grad s) {
    final Widget chip;
    String? extra;
    if (s.isGraduating) {
      chip = _chip('Graduating', const Color(0xFFFFF3E0), _orange);
    } else {
      chip = _chip('4th Year', const Color(0xFFE8F5E9), _green);
      extra = 'Enrolled · form on file';
    }

    final ticked = _selected.contains(s.studentId);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: ticked ? const Color(0xFFF1F8F3) : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: ticked ? _green : _line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _busy ? null : () => _toggle(s),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 10, 14, 10),
            child: _candidateRow(s, chip, extra, ticked),
          ),
        ),
      ),
    );
  }

  Widget _candidateRow(_Grad s, Widget chip, String? extra, bool ticked) {
    return Row(
      children: [
        Checkbox(
          value: ticked,
          activeColor: _green,
          onChanged: _busy ? null : (_) => _toggle(s),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.displayName,
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '${s.studentId}${s.course.isEmpty ? '' : ' · ${s.course}'}'
                ' · 4th Year',
                style: GoogleFonts.poppins(fontSize: 12, color: _muted),
              ),
              if (extra != null)
                Text(
                  extra,
                  style: GoogleFonts.poppins(fontSize: 12, color: _muted),
                ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        chip,
      ],
    );
  }
}

// ============================================================
// FINAL CHECK POP-UP
// ============================================================

/// Why a student is taken off this year's graduates.
enum _Removal {
  /// Stopped studying: marked Dropped (becomes a Former Student).
  dropped,

  /// Still studying but not graduating this year: back to 4th Year.
  keep,
}

/// Before marking graduates, the Registrar confirms each one. Anyone who
/// is not graduating (e.g. enrolled for the last semester, then stopped)
/// is taken off with "Not graduating". Returns the removed students by
/// Student ID, or null when cancelled.
class _FinalCheckDialog extends StatefulWidget {
  const _FinalCheckDialog({required this.students});

  final List<_Grad> students;

  @override
  State<_FinalCheckDialog> createState() => _FinalCheckDialogState();
}

class _FinalCheckDialogState extends State<_FinalCheckDialog> {
  final Map<String, _Removal> _removed = {};

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final keep = widget.students.length - _removed.length;

    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 600,
          maxHeight: size.height * 0.88,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Final check before graduation',
                    style: GoogleFonts.poppins(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: _greenDark,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Is everyone below graduating? If a student stopped or '
                    'is not graduating this year, tap "Not graduating".',
                    style: GoogleFonts.poppins(fontSize: 12.5, color: _muted),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                itemCount: widget.students.length,
                itemBuilder: (context, i) => _row(widget.students[i]),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 14),
              decoration: const BoxDecoration(
                color: Color(0xFFFAFCFB),
                border: Border(top: BorderSide(color: Color(0xFFEDF2EF))),
              ),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 10,
                runSpacing: 8,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, Map.of(_removed)),
                    style: FilledButton.styleFrom(
                      backgroundColor: _green,
                      minimumSize: const Size(0, 46),
                      textStyle: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      keep > 0
                          ? 'Mark $keep as Graduated'
                                '${_removed.isEmpty ? '' : ' · ${_removed.length} removed'}'
                          : 'Save (${_removed.length} removed)',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(_Grad s) {
    final removal = _removed[s.studentId];
    final removed = removal != null;

    Widget choice(String label, _Removal value) {
      final selected = removal == value;
      return Padding(
        padding: const EdgeInsets.only(right: 6, top: 6),
        child: _pill(
          label: label,
          selected: selected,
          onTap: () => setState(() => _removed[s.studentId] = value),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: removed ? const Color(0xFFFBF4F3) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.displayName,
                      style: GoogleFonts.poppins(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: removed ? const Color(0xFF9AA39E) : null,
                        decoration: removed ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    Text(
                      '${s.studentId}${s.course.isEmpty ? '' : ' · ${s.course}'}',
                      style: GoogleFonts.poppins(fontSize: 12, color: _muted),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => setState(() {
                  if (removed) {
                    _removed.remove(s.studentId);
                  } else {
                    _removed[s.studentId] = _Removal.keep;
                  }
                }),
                style: TextButton.styleFrom(
                  foregroundColor: removed
                      ? _greenDark
                      : const Color(0xFF912018),
                ),
                child: Text(removed ? 'Undo' : 'Not graduating'),
              ),
            ],
          ),
          if (removed) ...[
            Text(
              'What happened to ${s.displayName.split(' ').first}?',
              style: GoogleFonts.poppins(fontSize: 12, color: _muted),
            ),
            Wrap(
              children: [
                choice('Mark as Dropped', _Removal.dropped),
                choice('Keep as 4th Year', _Removal.keep),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
