import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../widgets/app_alerts.dart';
import '../../widgets/app_drawer.dart';
import '../../widgets/app_drawer_menu_button.dart';
import '../../widgets/pagination_bar.dart';
import '../../routes/app_routes.dart';

/// Student list module: every student with course, year level, academic
/// standing (Regular / Irregular), enrollment status (Enrolled / Not
/// Enrolled / Graduated), category (Current Student / Alumni) and enrollee
/// type (New / Old / Transferee / Returnee).
class StudentRecordsScreen extends StatefulWidget {
  const StudentRecordsScreen({super.key});

  @override
  State<StudentRecordsScreen> createState() => _StudentRecordsScreenState();
}

class _StudentRecordsScreenState extends State<StudentRecordsScreen> {
  final _searchController = TextEditingController();
  final _listScroll = ScrollController();
  String _lastQuery = '';

  /// Current page of [_filtered], 0-based.
  int _page = 0;

  List<Map<String, dynamic>> _allStudents = [];
  List<Map<String, dynamic>> _filtered = [];

  bool _isLoading = true;
  bool _isWorking = false;

  Map<String, dynamic>? _currentTerm;

  // Filters ('All' = no filter).
  String _category = 'All'; // All | Student | Alumni
  String _course = 'All';
  String _yearLevel = 'All';
  String _standing = 'All';
  String _enrollment = 'All';
  String _enrolleeType = 'All';
  String _sortOption = 'Name (A-Z)';

  List<String> _courses = ['All'];
  List<String> _yearLevels = ['All'];

  // Bulk "mark as graduated".
  bool _selectionMode = false;
  final Set<String> _selectedIds = {};

  static const Color _brandGreen = Color(0xFF006633);
  static const Color _brandGreenDark = Color(0xFF004D26);
  static const Color _bgColor = Color(0xFFF3F7F5);

  static const _yearOrder = [
    '1st Year',
    '2nd Year',
    '3rd Year',
    '4th Year',
    '5th Year',
    'Graduating',
  ];

  @override
  void initState() {
    super.initState();
    _loadStudents();
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _listScroll.dispose();
    super.dispose();
  }

  // ============================================================
  // DATA
  // ============================================================

  Future<void> _loadStudents() async {
    if (mounted) setState(() => _isLoading = true);

    final client = Supabase.instance.client;

    try {
      // PostgREST returns at most 1000 rows per request, so page through.
      const pageSize = 1000;
      final students = <Map<String, dynamic>>[];

      for (var from = 0; ; from += pageSize) {
        final page = await client
            .from('students')
            .select()
            .order('full_name')
            .range(from, from + pageSize - 1);

        students.addAll(List<Map<String, dynamic>>.from(page));

        if (page.length < pageSize) break;
      }

      Map<String, dynamic>? term;
      try {
        term = await client
            .from('academic_terms')
            .select()
            .eq('is_current', true)
            .maybeSingle();
      } catch (_) {
        term = null;
      }

      final courses =
          students
              .map((s) => (s['course'] ?? '').toString().trim())
              .where((c) => c.isNotEmpty)
              .toSet()
              .toList()
            ..sort();

      final years =
          students
              .map((s) => (s['year_level'] ?? '').toString().trim())
              .where((y) => y.isNotEmpty)
              .toSet()
              .toList()
            ..sort((a, b) {
              final ia = _yearOrder.indexOf(a);
              final ib = _yearOrder.indexOf(b);
              return (ia < 0 ? 99 : ia).compareTo(ib < 0 ? 99 : ib);
            });

      if (!mounted) return;

      setState(() {
        _allStudents = students;
        _currentTerm = term;
        _courses = ['All', ...courses];
        _yearLevels = ['All', ...years];
        if (!_courses.contains(_course)) _course = 'All';
        if (!_yearLevels.contains(_yearLevel)) _yearLevel = 'All';
        _isLoading = false;
      });

      _filterAndSort(resetPage: false);
    } catch (e) {
      if (!mounted) return;

      setState(() => _isLoading = false);
      _showSnack('Unable to load student records: $e', error: true);
    }
  }

  String _field(Map<String, dynamic> s, String key, [String fallback = '']) {
    final value = (s[key] ?? '').toString().trim();
    return value.isEmpty ? fallback : value;
  }

  void _onSearchChanged() {
    // The controller also fires on cursor moves; only a new query counts.
    if (_searchController.text == _lastQuery) return;
    _lastQuery = _searchController.text;
    _filterAndSort();
  }

  void _goToPage(int page) {
    setState(() => _page = page);
    if (_listScroll.hasClients) _listScroll.jumpTo(0);
  }

  /// Filters and sorts the list. A new search, filter or sort starts again
  /// at page 1; a reload keeps the page being viewed.
  void _filterAndSort({bool resetPage = true}) {
    if (!mounted) return;

    final query = _searchController.text.toLowerCase().trim();

    final result = _allStudents.where((s) {
      bool matches(String filter, String key) =>
          filter == 'All' || _field(s, key) == filter;

      final matchesSearch =
          query.isEmpty ||
          _field(s, 'full_name').toLowerCase().contains(query) ||
          _field(s, 'student_id').toLowerCase().contains(query);

      return matchesSearch &&
          matches(_category, 'student_category') &&
          matches(_course, 'course') &&
          matches(_yearLevel, 'year_level') &&
          matches(_standing, 'academic_standing') &&
          matches(_enrollment, 'enrollment_status') &&
          matches(_enrolleeType, 'enrollee_type');
    }).toList();

    int yearIndex(Map<String, dynamic> s) {
      final i = _yearOrder.indexOf(_field(s, 'year_level'));
      return i < 0 ? 99 : i;
    }

    result.sort((a, b) {
      final nameA = _field(a, 'full_name').toLowerCase();
      final nameB = _field(b, 'full_name').toLowerCase();

      return switch (_sortOption) {
        'Name (Z-A)' => nameB.compareTo(nameA),
        'Student ID' => _field(
          a,
          'student_id',
        ).compareTo(_field(b, 'student_id')),
        'Course' => _field(a, 'course').compareTo(_field(b, 'course')),
        'Year Level' => yearIndex(a).compareTo(yearIndex(b)),
        _ => nameA.compareTo(nameB),
      };
    });

    setState(() {
      _filtered = result;
      _page = resetPage ? 0 : PaginationBar.clampPage(_page, result.length);
    });
    if (resetPage && _listScroll.hasClients) _listScroll.jumpTo(0);
  }

  int _count(String key, String value) =>
      _allStudents.where((s) => _field(s, key) == value).length;

  // ============================================================
  // ACTIONS
  // ============================================================

  Future<void> _editStatus(Map<String, dynamic> student) async {
    var enrollment = _field(student, 'enrollment_status', 'Enrolled');
    var standing = _field(student, 'academic_standing', 'Regular');
    final yearController = TextEditingController(
      text: _field(student, 'year_graduated'),
    );

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            'Update Status',
            style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_field(student, 'full_name')} • '
                  '${_field(student, 'student_id')}',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: Colors.grey.shade700,
                  ),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: enrollment,
                  decoration: const InputDecoration(
                    labelText: 'Enrollment Status',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'Enrolled',
                      child: Text('Enrolled'),
                    ),
                    DropdownMenuItem(
                      value: 'Not Enrolled',
                      child: Text('Not Enrolled'),
                    ),
                    DropdownMenuItem(
                      value: 'Graduated',
                      child: Text('Graduated (Alumni)'),
                    ),
                    DropdownMenuItem(
                      value: 'Transferred Out',
                      child: Text('Transferred Out (Former Student)'),
                    ),
                    DropdownMenuItem(
                      value: 'Dropped',
                      child: Text('Dropped (Former Student)'),
                    ),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => enrollment = v ?? enrollment),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: standing,
                  decoration: const InputDecoration(
                    labelText: 'Academic Standing',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'Regular', child: Text('Regular')),
                    DropdownMenuItem(
                      value: 'Irregular',
                      child: Text('Irregular'),
                    ),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => standing = v ?? standing),
                ),
                if (enrollment == 'Graduated') ...[
                  const SizedBox(height: 14),
                  TextField(
                    controller: yearController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Year Graduated',
                      hintText: 'e.g. 2027',
                      border: OutlineInputBorder(),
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
              style: FilledButton.styleFrom(backgroundColor: _brandGreen),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    final yearGraduated = yearController.text.trim();
    yearController.dispose();

    if (saved != true) return;

    await _runAction(() async {
      await Supabase.instance.client.rpc(
        'update_student_academic_status',
        params: {
          'p_student_id': _field(student, 'student_id'),
          'p_enrollment_status': enrollment,
          'p_academic_standing': standing,
          'p_year_graduated': yearGraduated,
        },
      );
      return 'Student status updated.';
    });
  }

  Future<void> _chooseBulkAction() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Update ${_selectedIds.length} selected student(s)',
                style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
              ),
            ),
            ListTile(
              leading: const Icon(
                Icons.workspace_premium_rounded,
                color: Colors.indigo,
              ),
              title: const Text('Mark as Graduated'),
              subtitle: const Text('They become Alumni'),
              onTap: () => Navigator.pop(sheetContext, 'Graduated'),
            ),
            ListTile(
              leading: Icon(
                Icons.transfer_within_a_station_rounded,
                color: Colors.brown.shade600,
              ),
              title: const Text('Mark as Transferred Out'),
              subtitle: const Text('Moved to another school (Former Student)'),
              onTap: () => Navigator.pop(sheetContext, 'Transferred Out'),
            ),
            ListTile(
              leading: Icon(
                Icons.person_off_outlined,
                color: Colors.brown.shade600,
              ),
              title: const Text('Mark as Dropped'),
              subtitle: const Text('Stopped studying (Former Student)'),
              onTap: () => Navigator.pop(sheetContext, 'Dropped'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (action == null || !mounted) return;
    if (action == 'Graduated') {
      await _markSelectedGraduated();
    } else {
      await _markSelectedLeft(action);
    }
  }

  Future<void> _markSelectedLeft(String status) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Mark ${_selectedIds.length} as $status?',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 17),
        ),
        content: Text(
          'They will become Former Students. They can still log in and '
          'request documents open to former students (e.g. Good Moral), '
          'but not documents for current students. If they enroll again, '
          'they become current students '
          '(Returnee).',
          style: GoogleFonts.poppins(fontSize: 12.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.brown.shade600,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text('Mark as $status'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await _runAction(() async {
      final result = await Supabase.instance.client.rpc(
        'mark_students_left',
        params: {'p_student_ids': _selectedIds.toList(), 'p_status': status},
      );

      final count = result is Map ? result['updated_count'] : null;

      setState(() {
        _selectionMode = false;
        _selectedIds.clear();
      });

      return '${count ?? 0} student(s) marked as $status (Former Student).';
    });
  }

  Future<void> _markSelectedGraduated() async {
    if (_selectedIds.isEmpty) return;

    // A school year runs mid-June to April: 2026-2027 graduates are the
    // Class of 2027.
    final schoolYear = (_currentTerm?['school_year'] ?? '').toString();
    final now = DateTime.now();
    final classOf = RegExp(r'^\d{4}-\d{4}$').hasMatch(schoolYear)
        ? schoolYear.substring(5)
        : (now.month >= 6 ? now.year + 1 : now.year).toString();
    final yearController = TextEditingController(text: classOf);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Mark ${_selectedIds.length} as Graduated?',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 17),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'They will become Alumni. Alumni can request graduate '
              'documents (Certificate of Graduation, TOR for employment, '
              'etc.) and can no longer '
              'request documents for current students only.',
              style: GoogleFonts.poppins(fontSize: 12.5),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: yearController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Year Graduated',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _brandGreen),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Mark as Graduated'),
          ),
        ],
      ),
    );

    final year = yearController.text.trim();
    yearController.dispose();

    if (confirmed != true) return;

    await _runAction(() async {
      final result = await Supabase.instance.client.rpc(
        'mark_students_graduated',
        params: {
          'p_student_ids': _selectedIds.toList(),
          'p_year_graduated': year,
        },
      );

      final count = result is Map ? result['graduated_count'] : null;

      setState(() {
        _selectionMode = false;
        _selectedIds.clear();
      });

      return '${count ?? 0} student(s) marked as graduated (Alumni).';
    });
  }

  Future<void> _startNewTerm() async {
    final now = DateTime.now();
    final startYear = now.month >= 6 ? now.year : now.year - 1;
    final yearController = TextEditingController(
      text: '$startYear-${startYear + 1}',
    );
    var semester = '1st Semester';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            'Start New Term',
            style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Current term: ${_termLabel()}',
                  style: GoogleFonts.poppins(fontSize: 12.5),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: yearController,
                  decoration: const InputDecoration(
                    labelText: 'School Year',
                    hintText: '2027-2028',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: semester,
                  decoration: const InputDecoration(
                    labelText: 'Semester',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: '1st Semester',
                      child: Text('1st Semester'),
                    ),
                    DropdownMenuItem(
                      value: '2nd Semester',
                      child: Text('2nd Semester'),
                    ),
                    DropdownMenuItem(value: 'Summer', child: Text('Summer')),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => semester = v ?? semester),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Every enrolled student who has no enrollment form saved '
                    'for the new term becomes "Not Enrolled". They become '
                    '"Enrolled" again when their enrollment form is scanned '
                    'and saved. Graduates are not affected.',
                    style: GoogleFonts.poppins(
                      fontSize: 11.5,
                      color: Colors.orange.shade900,
                    ),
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
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _brandGreen),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Start Term'),
            ),
          ],
        ),
      ),
    );

    final schoolYear = yearController.text.trim();
    yearController.dispose();

    if (confirmed != true) return;

    await _runAction(() async {
      final result = await Supabase.instance.client.rpc(
        'start_new_term',
        params: {'p_school_year': schoolYear, 'p_semester': semester},
      );

      final count = result is Map ? result['not_enrolled_count'] : null;

      return 'New term started: $schoolYear $semester. '
          '${count ?? 0} student(s) marked Not Enrolled.';
    });
  }

  Future<void> _runAction(Future<String> Function() action) async {
    setState(() => _isWorking = true);

    try {
      final message = await action();
      if (!mounted) return;
      _showSnack(message);
      await _loadStudents();
    } on PostgrestException catch (e) {
      if (mounted) {
        await showAppAlert(context, kind: AlertKind.error, message: e.message);
      }
    } catch (e) {
      if (mounted) _showSnack('Action failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _isWorking = false);
    }
  }

  void _showSnack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red.shade700 : _brandGreen,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String _termLabel() {
    final term = _currentTerm;
    if (term == null) return 'not set';
    return '${term['school_year']} ${term['semester']}';
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width > 800;

    return Scaffold(
      backgroundColor: _bgColor,
      drawer: isDesktop ? null : const AppDrawer(),
      appBar: isDesktop
          ? null
          : AppBar(
              automaticallyImplyLeading: false,
              leading: const AppDrawerMenuButton(),
              title: Text(
                'Student Records',
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.w600,
                  color: _brandGreenDark,
                ),
              ),
              backgroundColor: _bgColor,
              elevation: 0,
              centerTitle: false,
              iconTheme: const IconThemeData(color: _brandGreenDark),
              actions: [
                _buildSortMenu(),
                _buildMoreMenu(),
                const SizedBox(width: 8),
              ],
            ),
      floatingActionButton: _selectionMode && _selectedIds.isNotEmpty
          ? FloatingActionButton.extended(
              backgroundColor: _brandGreen,
              foregroundColor: Colors.white,
              onPressed: _isWorking ? null : _chooseBulkAction,
              icon: const Icon(Icons.edit_note_rounded),
              label: Text('Update ${_selectedIds.length} selected'),
            )
          : null,
      body: SafeArea(
        child: isDesktop
            ? Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned.fill(
                    child: Column(
                      children: [
                        _buildDesktopToolbar(),
                        Expanded(child: _buildContent(isDesktop: true)),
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
              )
            : _buildContent(isDesktop: false),
      ),
    );
  }

  Widget _buildDesktopToolbar() {
    return Container(
      height: 68,
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE8EFEA))),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Padding(
            padding: const EdgeInsets.only(left: 100, right: 24),
            child: Row(
              children: [
                Text(
                  'Student Records',
                  style: GoogleFonts.poppins(
                    fontSize: 27,
                    fontWeight: FontWeight.w900,
                    color: _brandGreenDark,
                  ),
                ),
                const Spacer(),
                _buildSortMenu(),
                _buildMoreMenu(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMoreMenu() {
    return PopupMenuButton<String>(
      tooltip: 'More actions',
      enabled: !_isWorking,
      icon: const Icon(Icons.more_vert_rounded, color: _brandGreenDark),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      onSelected: (value) {
        switch (value) {
          case 'select':
            setState(() {
              _selectionMode = !_selectionMode;
              _selectedIds.clear();
            });
          case 'term':
            _startNewTerm();
          case 'refresh':
            _loadStudents();
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'select',
          child: Text(
            _selectionMode
                ? 'Cancel selection'
                : 'Select students (graduated / transferred / dropped)',
          ),
        ),
        const PopupMenuItem(value: 'term', child: Text('Start new term')),
        const PopupMenuItem(value: 'refresh', child: Text('Refresh')),
      ],
    );
  }

  Widget _buildSortMenu() {
    return PopupMenuButton<String>(
      tooltip: 'Sort Records',
      icon: const Icon(Icons.sort_rounded, color: _brandGreenDark),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      onSelected: (value) {
        setState(() => _sortOption = value);
        _filterAndSort();
      },
      itemBuilder: (context) => [
        for (final option in const [
          'Name (A-Z)',
          'Name (Z-A)',
          'Student ID',
          'Course',
          'Year Level',
        ])
          PopupMenuItem<String>(
            value: option,
            child: Row(
              children: [
                Icon(
                  Icons.check_rounded,
                  size: 18,
                  color: _sortOption == option
                      ? _brandGreen
                      : Colors.transparent,
                ),
                const SizedBox(width: 8),
                Text(option, style: GoogleFonts.poppins(fontSize: 13)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildContent({required bool isDesktop}) {
    final side = isDesktop ? 100.0 : 16.0;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1200),
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(side, 14, 16, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildSummary(),
                  const SizedBox(height: 12),
                  _buildCategoryTabs(),
                  const SizedBox(height: 10),
                  _buildSearchField(),
                  const SizedBox(height: 10),
                  _buildFilters(),
                  const SizedBox(height: 8),
                  Text(
                    'Showing ${_filtered.length} of ${_allStudents.length} '
                    '• Current term: ${_termLabel()}'
                    '${_selectionMode ? ' • Tap students to select' : ''}',
                    style: GoogleFonts.poppins(
                      fontSize: 11.5,
                      color: Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ),
            if (_isWorking) const LinearProgressIndicator(color: _brandGreen),
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(color: _brandGreen),
                    )
                  : _filtered.isEmpty
                  ? Center(
                      child: Text(
                        'No students match these filters.',
                        style: GoogleFonts.poppins(color: Colors.grey.shade500),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _loadStudents,
                      color: _brandGreen,
                      child: Builder(
                        builder: (context) {
                          final rows = PaginationBar.slice(_filtered, _page);
                          return ListView.builder(
                            controller: _listScroll,
                            padding: EdgeInsets.fromLTRB(
                              side,
                              8,
                              16,
                              _selectionMode ? 90 : 16,
                            ),
                            itemCount: rows.length + (isDesktop ? 1 : 0),
                            itemBuilder: (context, index) {
                              if (isDesktop) {
                                if (index == 0) return _buildTableHeader();
                                return _buildTableRow(rows[index - 1]);
                              }
                              return _buildMobileCard(rows[index]);
                            },
                          );
                        },
                      ),
                    ),
            ),
            if (!_isLoading && PaginationBar.pageCount(_filtered.length) > 1)
              Container(
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: Color(0xFFE3EAE6))),
                ),
                child: PaginationBar(
                  page: _page,
                  totalItems: _filtered.length,
                  onPageChanged: _goToPage,
                  color: _brandGreen,
                  padding: EdgeInsets.fromLTRB(
                    side,
                    4,
                    16,
                    _selectionMode ? 72 : 4,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummary() {
    final items = [
      ('Total', _allStudents.length, Colors.blueGrey),
      ('Enrolled', _count('enrollment_status', 'Enrolled'), _brandGreen),
      ('Alumni', _count('student_category', 'Alumni'), Colors.indigo),
      ('Inactive', _count('student_category', 'Inactive'), Colors.blueGrey),
      ('Former', _count('student_category', 'Former'), Colors.brown),
      ('Regular', _count('academic_standing', 'Regular'), Colors.teal),
      ('Irregular', _count('academic_standing', 'Irregular'), Colors.red),
    ];

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (label, count, color) in items)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color.withValues(alpha: 0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$count',
                  style: GoogleFonts.poppins(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
                Text(
                  label,
                  style: GoogleFonts.poppins(
                    fontSize: 10.5,
                    color: Colors.grey.shade700,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildCategoryTabs() {
    const tabs = [
      ('All', 'All'),
      ('Student', 'Current Students'),
      ('Inactive', 'Inactive Students'),
      ('Alumni', 'Alumni'),
      ('Former', 'Former Students'),
    ];

    return Wrap(
      spacing: 8,
      children: [
        for (final (value, label) in tabs)
          ChoiceChip(
            label: Text(
              label,
              style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _category == value ? Colors.white : Colors.black87,
              ),
            ),
            selected: _category == value,
            selectedColor: _brandGreen,
            backgroundColor: Colors.white,
            showCheckmark: false,
            onSelected: (_) {
              setState(() => _category = value);
              _filterAndSort();
            },
          ),
      ],
    );
  }

  Widget _buildSearchField() {
    return TextField(
      controller: _searchController,
      style: GoogleFonts.poppins(fontSize: 14),
      decoration: InputDecoration(
        hintText: 'Search by name or student ID...',
        hintStyle: GoogleFonts.poppins(
          color: Colors.grey.shade400,
          fontSize: 13,
        ),
        prefixIcon: const Icon(Icons.search, color: _brandGreen, size: 22),
        suffixIcon: _searchController.text.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.clear, color: Colors.grey),
                onPressed: () => _searchController.clear(),
              )
            : null,
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.grey.shade200),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.grey.shade200),
        ),
      ),
    );
  }

  Widget _buildFilters() {
    Widget dropdown(
      String label,
      String value,
      List<String> options,
      ValueChanged<String> onChanged,
    ) {
      return SizedBox(
        width: 170,
        child: DropdownButtonFormField<String>(
          initialValue: options.contains(value) ? value : 'All',
          isExpanded: true,
          decoration: InputDecoration(
            labelText: label,
            isDense: true,
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
          style: GoogleFonts.poppins(fontSize: 12, color: Colors.black87),
          items: options
              .map(
                (o) => DropdownMenuItem(
                  value: o,
                  child: Text(o, overflow: TextOverflow.ellipsis),
                ),
              )
              .toList(),
          onChanged: (v) {
            onChanged(v ?? 'All');
            _filterAndSort();
          },
        ),
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 10,
      children: [
        dropdown('Course', _course, _courses, (v) => _course = v),
        dropdown('Year Level', _yearLevel, _yearLevels, (v) => _yearLevel = v),
        dropdown('Standing', _standing, const [
          'All',
          'Regular',
          'Irregular',
        ], (v) => _standing = v),
        dropdown('Enrollment', _enrollment, const [
          'All',
          'Enrolled',
          'Not Enrolled',
          'Graduated',
          'Transferred Out',
          'Dropped',
        ], (v) => _enrollment = v),
        dropdown('Enrollee Type', _enrolleeType, const [
          'All',
          'New',
          'Old',
          'Transferee',
          'Returnee',
        ], (v) => _enrolleeType = v),
      ],
    );
  }

  // ============================================================
  // ROWS
  // ============================================================

  void _onRowTap(Map<String, dynamic> student) {
    if (_selectionMode) {
      final id = _field(student, 'student_id');
      if (_field(student, 'enrollment_status') == 'Graduated') return;

      setState(() {
        if (!_selectedIds.remove(id)) _selectedIds.add(id);
      });
      return;
    }

    context.push(AppRoutes.studentDetail, extra: student);
  }

  Widget _buildTableHeader() {
    Widget h(String text, int flex) => Expanded(
      flex: flex,
      child: Text(
        text,
        style: GoogleFonts.poppins(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: Colors.grey.shade600,
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const SizedBox(width: 40),
          h('Student Name', 4),
          h('Student ID', 2),
          h('Course', 3),
          h('Year', 2),
          h('Standing', 2),
          h('Enrollment', 2),
          h('Type', 2),
          const SizedBox(width: 40),
        ],
      ),
    );
  }

  Widget _buildTableRow(Map<String, dynamic> student) {
    final name = _field(student, 'full_name', '?');
    final selected = _selectedIds.contains(_field(student, 'student_id'));

    Widget cell(String text, int flex, {Color? color, bool bold = false}) =>
        Expanded(
          flex: flex,
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.poppins(
              fontSize: 12.5,
              color: color ?? Colors.grey.shade800,
              fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
        );

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _onRowTap(student),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        margin: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFE8F5E9) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? _brandGreen : Colors.grey.shade100,
          ),
        ),
        child: Row(
          children: [
            _buildAvatar(student, name),
            const SizedBox(width: 12),
            cell(name, 4, color: _brandGreenDark, bold: true),
            cell(_field(student, 'student_id', '—'), 2),
            cell(_field(student, 'course', '—'), 3, color: _brandGreen),
            cell(_field(student, 'year_level', '—'), 2),
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.centerLeft,
                child: _standingChip(student),
              ),
            ),
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.centerLeft,
                child: _enrollmentChip(student),
              ),
            ),
            cell(_field(student, 'enrollee_type', '—'), 2),
            SizedBox(
              width: 40,
              child: IconButton(
                tooltip: 'Update status',
                icon: const Icon(Icons.edit_note_rounded, size: 20),
                onPressed: _isWorking ? null : () => _editStatus(student),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileCard(Map<String, dynamic> student) {
    final name = _field(student, 'full_name', '?');
    final selected = _selectedIds.contains(_field(student, 'student_id'));

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _onRowTap(student),
      child: Container(
        padding: const EdgeInsets.all(12),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFE8F5E9) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? _brandGreen : Colors.grey.shade100,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildAvatar(student, name),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: GoogleFonts.poppins(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: _brandGreenDark,
                    ),
                  ),
                  Text(
                    '${_field(student, 'student_id', '—')} • '
                    '${_field(student, 'course', '—')} • '
                    '${_field(student, 'year_level', '—')}',
                    style: GoogleFonts.poppins(
                      fontSize: 11.5,
                      color: Colors.grey.shade700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _standingChip(student),
                      _enrollmentChip(student),
                      if (_field(student, 'enrollee_type').isNotEmpty)
                        _chip(
                          _field(student, 'enrollee_type'),
                          Colors.blueGrey,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Update status',
              icon: const Icon(Icons.edit_note_rounded, size: 20),
              onPressed: _isWorking ? null : () => _editStatus(student),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAvatar(Map<String, dynamic> student, String name) {
    if (_selectionMode) {
      final graduated = _field(student, 'enrollment_status') == 'Graduated';
      return SizedBox(
        width: 28,
        child: Checkbox(
          value: _selectedIds.contains(_field(student, 'student_id')),
          activeColor: _brandGreen,
          onChanged: graduated ? null : (_) => _onRowTap(student),
        ),
      );
    }

    return CircleAvatar(
      radius: 16,
      backgroundColor: _brandGreen.withValues(alpha: 0.1),
      child: Text(
        name.isNotEmpty ? name[0].toUpperCase() : '?',
        style: const TextStyle(
          color: _brandGreen,
          fontWeight: FontWeight.bold,
          fontSize: 13,
        ),
      ),
    );
  }

  Widget _standingChip(Map<String, dynamic> student) {
    final standing = _field(student, 'academic_standing', 'Regular');
    return _chip(standing, standing == 'Irregular' ? Colors.red : Colors.teal);
  }

  Widget _enrollmentChip(Map<String, dynamic> student) {
    final status = _field(student, 'enrollment_status', 'Enrolled');
    final color = switch (status) {
      'Graduated' => Colors.indigo,
      'Not Enrolled' => Colors.orange.shade800,
      'Transferred Out' || 'Dropped' => Colors.brown,
      _ => _brandGreen,
    };
    return _chip(status == 'Graduated' ? 'Alumni' : status, color);
  }

  Widget _chip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: GoogleFonts.poppins(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
