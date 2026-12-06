import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../widgets/staff_page_scaffold.dart';

/// Registrar imports the official list of graduates (e.g. the graduation
/// list or the CHED Special Order). Existing students are marked Graduated;
/// graduates who are not in the system yet get a new Alumni record. Each
/// graduate can then sign up as Alumni.
class GraduateImportScreen extends StatefulWidget {
  const GraduateImportScreen({super.key});

  @override
  State<GraduateImportScreen> createState() => _GraduateImportScreenState();
}

class _GraduateRow {
  _GraduateRow(this.line, List<String> cells)
    : studentId = _cell(cells, 0).toUpperCase(),
      firstName = _cell(cells, 1),
      middleName = _cell(cells, 2),
      lastName = _cell(cells, 3),
      course = _cell(cells, 4),
      yearGraduated = _cell(cells, 5);

  final int line;
  final String studentId;
  final String firstName;
  final String middleName;
  final String lastName;
  final String course;
  final String yearGraduated;

  static String _cell(List<String> cells, int i) =>
      i < cells.length ? cells[i].trim() : '';

  /// Problems the server would reject anyway, shown before importing.
  String? get problem {
    if (studentId.isEmpty) return 'No Student ID';
    if (firstName.isEmpty || lastName.isEmpty) return 'Name is incomplete';
    if (course.isEmpty) return 'No course';
    final year = int.tryParse(yearGraduated);
    if (year == null || year < 1950 || year > DateTime.now().year) {
      return 'Year graduated is not valid';
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'student_id': studentId,
    'first_name': firstName,
    'middle_name': middleName,
    'last_name': lastName,
    'course': course,
    'year_graduated': yearGraduated,
  };
}

class _GraduateImportScreenState extends State<GraduateImportScreen> {
  final _inputController = TextEditingController();

  List<_GraduateRow> _rows = [];
  Set<String> _knownCourses = {};

  bool _isImporting = false;
  Map<String, dynamic>? _result;

  static const int _batchSize = 500;
  static const Color _brandGreen = StaffPageScaffold.brandGreen;
  static const Color _brandGreenDark = StaffPageScaffold.brandGreenDark;

  @override
  void initState() {
    super.initState();
    _loadCourses();
  }

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _loadCourses() async {
    try {
      final data = await Supabase.instance.client.rpc(
        'get_registration_courses',
      );
      if (!mounted) return;
      setState(() {
        _knownCourses = {
          for (final item in (data as List))
            (item is Map ? item.values.first : item)
                .toString()
                .toLowerCase(),
        };
      });
    } catch (e) {
      debugPrint('LOAD COURSES ERROR: $e');
    }
  }

  // ============================================================
  // PARSING (CSV or tab-separated, e.g. pasted from Excel)
  // ============================================================

  List<String> _splitLine(String line, String delimiter) {
    final cells = <String>[];
    final buffer = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < line.length; i++) {
      final c = line[i];

      if (c == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          buffer.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (c == delimiter && !inQuotes) {
        cells.add(buffer.toString());
        buffer.clear();
      } else {
        buffer.write(c);
      }
    }

    cells.add(buffer.toString());
    return cells;
  }

  void _parse() {
    final lines = _inputController.text
        .split(RegExp(r'\r?\n'))
        .where((l) => l.trim().isNotEmpty)
        .toList();

    if (lines.isEmpty) {
      setState(() {
        _rows = [];
        _result = null;
      });
      return;
    }

    final delimiter = lines.first.contains('\t') ? '\t' : ',';
    final rows = <_GraduateRow>[];

    for (var i = 0; i < lines.length; i++) {
      final cells = _splitLine(lines[i], delimiter);

      // Skip a header row such as "Student ID, First Name, ...".
      if (i == 0 && cells.first.toLowerCase().contains('id')) continue;

      rows.add(_GraduateRow(i + 1, cells));
    }

    setState(() {
      _rows = rows;
      _result = null;
    });
  }

  // ============================================================
  // IMPORT
  // ============================================================

  Future<void> _import() async {
    final valid = _rows.where((r) => r.problem == null).toList();
    if (valid.isEmpty || _isImporting) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          'Import ${valid.length} graduate(s)?',
          style: GoogleFonts.poppins(fontWeight: FontWeight.bold),
        ),
        content: Text(
          'Students already in the records will be marked Graduated. '
          'Graduates not in the records will be added as Alumni.\n\n'
          'Only import names from the official graduation list or '
          'Special Order.',
          style: GoogleFonts.poppins(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: _brandGreen,
              foregroundColor: Colors.white,
            ),
            child: const Text('Import'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isImporting = true);

    var created = 0, updated = 0, already = 0;
    final errors = <Map<String, dynamic>>[];

    try {
      for (var start = 0; start < valid.length; start += _batchSize) {
        final batch = valid.sublist(
          start,
          (start + _batchSize).clamp(0, valid.length),
        );

        final data = await Supabase.instance.client.rpc(
          'import_graduates',
          params: {'p_rows': batch.map((r) => r.toJson()).toList()},
        );

        final result = Map<String, dynamic>.from(data as Map);
        created += (result['created'] as num?)?.toInt() ?? 0;
        updated += (result['updated'] as num?)?.toInt() ?? 0;
        already += (result['already'] as num?)?.toInt() ?? 0;

        for (final e in (result['errors'] as List? ?? [])) {
          final error = Map<String, dynamic>.from(e as Map);
          // Server rows are 1-based within the batch; show the pasted line.
          final index = ((error['row'] as num?)?.toInt() ?? 1) - 1;
          error['line'] = batch[index.clamp(0, batch.length - 1)].line;
          errors.add(error);
        }
      }

      if (!mounted) return;
      setState(() {
        _result = {
          'created': created,
          'updated': updated,
          'already': already,
          'errors': errors,
        };
      });
    } catch (e) {
      if (!mounted) return;
      final message = e is PostgrestException ? e.message : e.toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Import failed: $message'),
          backgroundColor: Colors.redAccent,
        ),
      );
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  // ============================================================
  // UI
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final validCount = _rows.where((r) => r.problem == null).length;

    return StaffPageScaffold(
      title: 'Import Graduates',
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Paste the official list of graduates',
                  style: GoogleFonts.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: _brandGreenDark,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Copy the rows from Excel (or a CSV file) in this column '
                  'order:\nStudent ID · First Name · Middle Name · Last Name '
                  '· Course · Year Graduated',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: Colors.grey.shade700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Use the same course names as the student records so '
                  'graduates can sign up (e.g. BS Information Technology).',
                  style: GoogleFonts.poppins(
                    fontSize: 11.5,
                    color: Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _inputController,
                  minLines: 6,
                  maxLines: 12,
                  enabled: !_isImporting,
                  style: GoogleFonts.robotoMono(fontSize: 12),
                  decoration: InputDecoration(
                    hintText:
                        'Student ID\tFirst Name\tMiddle Name\tLast Name\tCourse\tYear Graduated\n'
                        '19-0123\tMaria\tSantos\tReyes\tBS Nursing\t2023',
                    hintStyle: GoogleFonts.robotoMono(
                      fontSize: 11,
                      color: Colors.grey.shade400,
                    ),
                    filled: true,
                    fillColor: Colors.grey.shade50,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _isImporting ? null : _parse,
                      icon: const Icon(Icons.preview_outlined),
                      label: const Text('Preview'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _brandGreen,
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed: _isImporting || validCount == 0
                          ? null
                          : _import,
                      icon: _isImporting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.upload_rounded),
                      label: Text(
                        validCount == 0
                            ? 'Import'
                            : 'Import $validCount graduate(s)',
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _brandGreen,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_result != null) ...[
            const SizedBox(height: 16),
            _buildResult(_result!),
          ],
          if (_rows.isNotEmpty) ...[
            const SizedBox(height: 16),
            _buildPreview(),
          ],
        ],
      ),
    );
  }

  Widget _buildResult(Map<String, dynamic> result) {
    final errors = (result['errors'] as List).cast<Map<String, dynamic>>();

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Import finished',
            style: GoogleFonts.poppins(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: _brandGreenDark,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _stat('Added as Alumni', result['created'], Colors.green),
              _stat('Marked Graduated', result['updated'], Colors.blue),
              _stat('Already graduated', result['already'], Colors.grey),
              _stat('Not imported', errors.length, Colors.red),
            ],
          ),
          if (errors.isNotEmpty) ...[
            const SizedBox(height: 14),
            for (final e in errors)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'Line ${e['line']} (${e['student_id'] ?? '-'}): '
                  '${e['reason']}',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: Colors.red.shade700,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildPreview() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Preview (${_rows.length} row(s))',
            style: GoogleFonts.poppins(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: _brandGreenDark,
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingTextStyle: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _brandGreenDark,
              ),
              dataTextStyle: GoogleFonts.poppins(
                fontSize: 12,
                color: Colors.black87,
              ),
              columns: const [
                DataColumn(label: Text('Line')),
                DataColumn(label: Text('Student ID')),
                DataColumn(label: Text('Name')),
                DataColumn(label: Text('Course')),
                DataColumn(label: Text('Year')),
                DataColumn(label: Text('Check')),
              ],
              rows: [
                for (final row in _rows.take(300))
                  DataRow(
                    cells: [
                      DataCell(Text('${row.line}')),
                      DataCell(Text(row.studentId)),
                      DataCell(
                        Text(
                          [
                            row.firstName,
                            row.middleName,
                            row.lastName,
                          ].where((p) => p.isNotEmpty).join(' '),
                        ),
                      ),
                      DataCell(Text(row.course)),
                      DataCell(Text(row.yearGraduated)),
                      DataCell(_rowCheck(row)),
                    ],
                  ),
              ],
            ),
          ),
          if (_rows.length > 300)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Showing the first 300 rows. All rows will be imported.',
                style: GoogleFonts.poppins(
                  fontSize: 11.5,
                  color: Colors.grey.shade600,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _rowCheck(_GraduateRow row) {
    final problem = row.problem;

    if (problem != null) {
      return Text(problem, style: TextStyle(color: Colors.red.shade700));
    }

    if (_knownCourses.isNotEmpty &&
        !_knownCourses.contains(row.course.toLowerCase())) {
      return Text(
        'New course name',
        style: TextStyle(color: Colors.orange.shade800),
      );
    }

    return const Icon(Icons.check_circle, color: Colors.green, size: 18);
  }

  Widget _stat(String label, Object? value, MaterialColor color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.shade50,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${value ?? 0}',
            style: GoogleFonts.poppins(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: color.shade800,
            ),
          ),
          Text(
            label,
            style: GoogleFonts.poppins(fontSize: 11, color: color.shade800),
          ),
        ],
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE8EFEA)),
      ),
      child: child,
    );
  }
}
