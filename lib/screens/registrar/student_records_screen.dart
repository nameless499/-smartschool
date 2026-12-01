import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../widgets/app_drawer.dart';
import '../../widgets/app_drawer_menu_button.dart';
import '../../routes/app_routes.dart';

class StudentRecordsScreen extends StatefulWidget {
  const StudentRecordsScreen({super.key});

  @override
  State<StudentRecordsScreen> createState() => _StudentRecordsScreenState();
}

class _StudentRecordsScreenState extends State<StudentRecordsScreen> {
  final _searchController = TextEditingController();

  List<Map<String, dynamic>> _allStudents = [];
  List<Map<String, dynamic>> _filtered = [];

  bool _isLoading = true;

  // Filter and sort state.
  String _selectedCourse = 'All';
  List<String> _courses = ['All'];
  String _sortOption = 'Name (A-Z)';

  static const Color _brandGreen = Color(0xFF006633);
  static const Color _brandGreenDark = Color(0xFF004D26);
  static const Color _bgColor = Color(0xFFF3F7F5);

  static const double _desktopContentOffset = 282;

  @override
  void initState() {
    super.initState();
    _loadStudents();
    _searchController.addListener(_filterAndSort);
  }

  @override
  void dispose() {
    _searchController.removeListener(_filterAndSort);
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadStudents() async {
    if (mounted) {
      setState(() => _isLoading = true);
    }

    try {
      final res = await Supabase.instance.client
          .from('students')
          .select()
          .order('full_name');

      final students = List<Map<String, dynamic>>.from(res);

      final uniqueCourses =
          students
              .map((student) => student['course'] as String? ?? 'Unknown')
              .where((course) => course.isNotEmpty && course != 'Unknown')
              .toSet()
              .toList()
            ..sort();

      if (!mounted) return;

      setState(() {
        _allStudents = students;
        _courses = ['All', ...uniqueCourses];
        _isLoading = false;
      });

      _filterAndSort();
    } catch (e) {
      if (!mounted) return;

      setState(() => _isLoading = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to load student records: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  void _filterAndSort() {
    if (!mounted) return;

    final query = _searchController.text.toLowerCase().trim();

    // 1. Filter.
    List<Map<String, dynamic>> result = _allStudents.where((student) {
      final course = (student['course'] ?? '').toString();
      final fullName = (student['full_name'] ?? '').toString();
      final studentId = (student['student_id'] ?? '').toString();

      final matchesCourse =
          _selectedCourse == 'All' || course == _selectedCourse;

      final matchesSearch =
          fullName.toLowerCase().contains(query) ||
          studentId.toLowerCase().contains(query);

      return matchesCourse && matchesSearch;
    }).toList();

    // 2. Sort.
    result.sort((a, b) {
      final nameA = (a['full_name'] ?? '').toString().toLowerCase();
      final nameB = (b['full_name'] ?? '').toString().toLowerCase();
      final idA = (a['student_id'] ?? '').toString();
      final idB = (b['student_id'] ?? '').toString();
      final courseA = (a['course'] ?? '').toString().toLowerCase();
      final courseB = (b['course'] ?? '').toString().toLowerCase();

      switch (_sortOption) {
        case 'Name (A-Z)':
          return nameA.compareTo(nameB);
        case 'Name (Z-A)':
          return nameB.compareTo(nameA);
        case 'Student ID':
          return idA.compareTo(idB);
        case 'Course':
          return courseA.compareTo(courseB);
        default:
          return 0;
      }
    });

    setState(() => _filtered = result);
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth > 800;

    return Scaffold(
      backgroundColor: _bgColor,

      // Mobile uses the normal drawer.
      // Desktop uses the overlay sidebar below.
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
              actions: [_buildSortMenu(), const SizedBox(width: 8)],
            ),

      body: SafeArea(
        child: isDesktop
            ? Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  // Desktop toolbar and original page content.
                  Positioned.fill(
                    child: Column(
                      children: [
                        _buildDesktopToolbar(),
                        Expanded(
                          child: _buildStudentRecordsContent(isDesktop: true),
                        ),
                      ],
                    ),
                  ),

                  // Persistent desktop sidebar.
                  const Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    child: AppDrawer(sidebarMode: true),
                  ),
                ],
              )
            : _buildStudentRecordsContent(isDesktop: false),
      ),
    );
  }

  // DESKTOP TOOLBAR.
  // Uses the same centered content width and left padding
  // as the search field and student records list.
  Widget _buildDesktopToolbar() {
    return Container(
      height: 68,
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE8EFEA), width: 1)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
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
              ],
            ),
          ),
        ),
      ),
    );
  }

  // SORT MENU.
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
        _buildSortItem('Name (A-Z)'),
        _buildSortItem('Name (Z-A)'),
        _buildSortItem('Student ID'),
        _buildSortItem('Course'),
      ],
    );
  }

  Widget _buildStudentRecordsContent({required bool isDesktop}) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100),
        child: Column(
          children: [
            // Search field and course filters.
            Padding(
              padding: EdgeInsets.fromLTRB(isDesktop ? 100 : 24, 16, 24, 8),
              child: Column(
                children: [
                  TextField(
                    controller: _searchController,
                    style: GoogleFonts.poppins(fontSize: 14),
                    decoration: InputDecoration(
                      hintText: 'Search by name or student ID...',
                      hintStyle: GoogleFonts.poppins(
                        color: Colors.grey.shade400,
                        fontSize: 13,
                      ),
                      prefixIcon: const Icon(
                        Icons.search,
                        color: _brandGreen,
                        size: 22,
                      ),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, color: Colors.grey),
                              onPressed: () => _searchController.clear(),
                            )
                          : null,
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(vertical: 14),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: Colors.grey.shade200),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(
                          color: _brandGreen,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (!_isLoading && _courses.length > 1)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: _courses.map((course) {
                          final isSelected = _selectedCourse == course;

                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(
                                course,
                                style: GoogleFonts.poppins(
                                  fontSize: 12,
                                  fontWeight: isSelected
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                  color: isSelected
                                      ? Colors.white
                                      : Colors.black87,
                                ),
                              ),
                              selected: isSelected,
                              selectedColor: _brandGreen,
                              backgroundColor: Colors.white,
                              side: BorderSide(
                                color: isSelected
                                    ? _brandGreen
                                    : Colors.grey.shade300,
                              ),
                              onSelected: (selected) {
                                if (selected) {
                                  setState(() {
                                    _selectedCourse = course;
                                  });
                                  _filterAndSort();
                                }
                              },
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                ],
              ),
            ),

            // Student records list/table.
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(color: _brandGreen),
                    )
                  : _filtered.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.people_outline_rounded,
                            size: 64,
                            color: Colors.grey.shade300,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'No students found.',
                            style: GoogleFonts.poppins(
                              color: Colors.grey.shade500,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _loadStudents,
                      color: _brandGreen,
                      child: ListView.builder(
                        padding: EdgeInsets.fromLTRB(
                          isDesktop ? 100 : 24,
                          8,
                          24,
                          32,
                        ),
                        itemCount: _filtered.length + 1,
                        itemBuilder: (context, index) {
                          if (index == 0) {
                            return _buildTableHeader();
                          }

                          return _buildTableRow(_filtered[index - 1]);
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  // TABLE HEADER.
  Widget _buildTableHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          const SizedBox(width: 40),
          _buildHeaderText('Student Name', flex: 3),
          _buildHeaderText('Student ID', flex: 2),
          _buildHeaderText('Course', flex: 2),
          const SizedBox(width: 24),
        ],
      ),
    );
  }

  Widget _buildHeaderText(String text, {required int flex}) {
    return Expanded(
      flex: flex,
      child: Text(
        text,
        style: GoogleFonts.poppins(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Colors.grey.shade600,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  // STUDENT TABLE ROW.
  Widget _buildTableRow(Map<String, dynamic> student) {
    final name = student['full_name'] as String? ?? '?';
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () {
        context.push(AppRoutes.studentDetail, extra: student);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey.shade100),
        ),
        child: Row(
          children: [
            // Avatar.
            CircleAvatar(
              radius: 18,
              backgroundColor: _brandGreen.withValues(alpha: 0.1),
              child: Text(
                initial,
                style: const TextStyle(
                  color: _brandGreen,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ),
            const SizedBox(width: 16),

            // Student name.
            Expanded(
              flex: 3,
              child: Text(
                name,
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: _brandGreenDark,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),

            // Student ID.
            Expanded(
              flex: 2,
              child: Text(
                '${student['student_id'] ?? 'No ID'}',
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  color: Colors.grey.shade700,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),

            // Course.
            Expanded(
              flex: 2,
              child: Text(
                student['course'] ?? 'No Course',
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  color: _brandGreen,
                  fontWeight: FontWeight.w500,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),

            // Details arrow.
            const SizedBox(
              width: 24,
              child: Icon(
                Icons.chevron_right_rounded,
                color: Colors.grey,
                size: 20,
              ),
            ),
          ],
        ),
      ),
    );
  }

  PopupMenuEntry<String> _buildSortItem(String option) {
    final isSelected = _sortOption == option;

    return PopupMenuItem<String>(
      value: option,
      child: Row(
        children: [
          if (isSelected)
            const Icon(Icons.check_rounded, size: 18, color: _brandGreen)
          else
            const SizedBox(width: 18),
          const SizedBox(width: 8),
          Text(
            option,
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }
}
