import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../models/document_request.dart';
import '../../repositories/document_request_repository.dart';
import '../../widgets/app_drawer.dart';

class AdminStudentRequestsScreen extends StatefulWidget {
  const AdminStudentRequestsScreen({super.key});

  @override
  State<AdminStudentRequestsScreen> createState() =>
      _AdminStudentRequestsScreenState();
}

class _AdminStudentRequestsScreenState
    extends State<AdminStudentRequestsScreen> {
  static const int pageSize = 15;

  static const Color primaryGreen = Color(0xFF176B3A);
  static const Color backgroundColor = Color(0xFFF5F8F6);
  static const Color textDark = Color(0xFF1D3025);
  static const Color borderColor = Color(0xFFE6ECE8);

  final DocumentRequestRepository _repository = DocumentRequestRepository();

  final TextEditingController _searchController = TextEditingController();

  List<DocumentRequest> _requests = [];

  bool _isLoading = true;
  String? _errorMessage;

  String _searchQuery = '';
  String _selectedStatus = 'All';

  int _currentPage = 0;

  final List<String> _statusOptions = [
    'All',
    'Pending',
    'Processing',
    'Ready for Pickup',
    'Ready for Release',
    'Completed',
    'Rejected',
  ];

  @override
  void initState() {
    super.initState();
    _loadRequests();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // ============================================================
  // LOAD REQUESTS
  // ============================================================

  Future<void> _loadRequests() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final result = await _repository.getAllRequests();

      if (!mounted) return;

      setState(() {
        _requests = result;
        _currentPage = 0;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _errorMessage = e.toString();
        _isLoading = false;
      });
    }
  }

  // ============================================================
  // FILTERING
  // ============================================================

  String _normalizeStatus(String status) {
    return status.toLowerCase().replaceAll('_', ' ').trim();
  }

  List<DocumentRequest> get _filteredRequests {
    return _requests.where((request) {
      final query = _searchQuery.toLowerCase().trim();

      final matchesSearch =
          query.isEmpty ||
          request.requestNumber.toLowerCase().contains(query) ||
          request.studentName.toLowerCase().contains(query) ||
          (request.studentEmail ?? '').toLowerCase().contains(query) ||
          (request.studentId ?? '').toLowerCase().contains(query) ||
          request.documentName.toLowerCase().contains(query);

      final matchesStatus =
          _selectedStatus == 'All' ||
          _normalizeStatus(request.status) == _normalizeStatus(_selectedStatus);

      return matchesSearch && matchesStatus;
    }).toList();
  }

  // ============================================================
  // PAGINATION
  // ============================================================

  int get _totalPages {
    return _filteredRequests.isEmpty
        ? 1
        : (_filteredRequests.length / pageSize).ceil();
  }

  List<DocumentRequest> get _currentPageRequests {
    final records = _filteredRequests;

    if (records.isEmpty) return [];

    final start = _currentPage * pageSize;
    final end = (start + pageSize).clamp(0, records.length).toInt();

    return records.sublist(start, end);
  }

  int get _startRecord {
    return _filteredRequests.isEmpty ? 0 : _currentPage * pageSize + 1;
  }

  int get _endRecord {
    return ((_currentPage + 1) * pageSize)
        .clamp(0, _filteredRequests.length)
        .toInt();
  }

  void _goToPage(int page) {
    if (page < 0 || page >= _totalPages) return;

    setState(() {
      _currentPage = page;
    });
  }

  void _onSearchChanged(String value) {
    setState(() {
      _searchQuery = value;
      _currentPage = 0;
    });
  }

  void _onStatusChanged(String? value) {
    if (value == null) return;

    setState(() {
      _selectedStatus = value;
      _currentPage = 0;
    });
  }

  // ============================================================
  // FORMATTING
  // ============================================================

  String _formatDate(DateTime date) {
    return DateFormat('MMM dd, yyyy').format(date);
  }

  String _formatAmount(double amount) {
    return NumberFormat.currency(symbol: '₱', decimalDigits: 2).format(amount);
  }

  String _formatStatus(String status) {
    return status
        .replaceAll('_', ' ')
        .split(' ')
        .map(
          (word) => word.isEmpty
              ? ''
              : '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}',
        )
        .join(' ');
  }

  Color _statusColor(String status) {
    switch (_normalizeStatus(status)) {
      case 'pending':
        return const Color(0xFFE89A22);
      case 'processing':
        return const Color(0xFF2879C7);
      case 'ready for pickup':
      case 'ready for release':
        return const Color(0xFF7956B5);
      case 'completed':
        return const Color(0xFF23864D);
      case 'rejected':
        return const Color(0xFFD64545);
      default:
        return Colors.grey;
    }
  }

  // ============================================================
  // MAIN BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 900;

        return Scaffold(
          backgroundColor: backgroundColor,

          // Mobile drawer
          drawer: isDesktop ? null : const AppDrawer(),

          appBar: isDesktop
              ? null
              : AppBar(
                  backgroundColor: Colors.white,
                  elevation: 0,
                  surfaceTintColor: Colors.white,
                  title: Text(
                    'Student Requests',
                    style: GoogleFonts.poppins(
                      color: textDark,
                      fontSize: 27,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  actions: [
                    IconButton(
                      tooltip: 'Refresh',
                      onPressed: _isLoading ? null : _loadRequests,
                      icon: const Icon(Icons.refresh, color: primaryGreen),
                    ),
                    const SizedBox(width: 12),
                  ],
                ),

          body: isDesktop
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Let AppDrawer control its own animated width.
                    // Do not wrap it in a fixed-width SizedBox, otherwise
                    // the sidebar cannot expand when the pointer hovers.
                    const AppDrawer(sidebarMode: true),
                    Expanded(
                      child: Column(
                        children: [
                          _buildDesktopToolbar(),
                          Expanded(child: _buildMainContent()),
                        ],
                      ),
                    ),
                  ],
                )
              : _buildMainContent(),
        );
      },
    );
  }

  // ============================================================
  // DESKTOP TOOLBAR
  // ============================================================

  Widget _buildDesktopToolbar() {
    return Container(
      height: 64,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: borderColor)),
      ),
      child: Row(
        children: [
          Text(
            'Student Requests',
            style: GoogleFonts.poppins(
              color: textDark,
              fontSize: 27,
              fontWeight: FontWeight.w900,
            ),
          ),
          const Spacer(),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _isLoading ? null : _loadRequests,
            icon: const Icon(Icons.refresh, color: primaryGreen),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // MAIN CONTENT
  // ============================================================

  Widget _buildMainContent() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: primaryGreen),
      );
    }

    if (_errorMessage != null) {
      return _buildError();
    }

    return SafeArea(
      child: RefreshIndicator(
        color: primaryGreen,
        onRefresh: _loadRequests,
        child: _buildPage(),
      ),
    );
  }

  // ============================================================
  // PAGE CONTENT
  // ============================================================

  Widget _buildPage() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 750;

        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(
            horizontal: isMobile ? 12 : 22,
            vertical: isMobile ? 14 : 18,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSummaryCards(isMobile),
              const SizedBox(height: 18),
              _buildRequestPanel(isMobile),
            ],
          ),
        );
      },
    );
  }

  // ============================================================
  // SUMMARY CARDS
  // ============================================================

  Widget _buildSummaryCards(bool isMobile) {
    final total = _requests.length;

    final pending = _requests
        .where((r) => _normalizeStatus(r.status) == 'pending')
        .length;

    final processing = _requests
        .where((r) => _normalizeStatus(r.status) == 'processing')
        .length;

    final completed = _requests
        .where((r) => _normalizeStatus(r.status) == 'completed')
        .length;

    final cards = [
      _SummaryItem(
        title: 'Total Requests',
        value: total,
        icon: Icons.assignment_outlined,
        color: primaryGreen,
      ),
      _SummaryItem(
        title: 'Pending',
        value: pending,
        icon: Icons.schedule,
        color: const Color(0xFFE89A22),
      ),
      _SummaryItem(
        title: 'Processing',
        value: processing,
        icon: Icons.autorenew,
        color: const Color(0xFF2879C7),
      ),
      _SummaryItem(
        title: 'Completed',
        value: completed,
        icon: Icons.check_circle_outline,
        color: const Color(0xFF23864D),
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: cards.length,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: isMobile ? 2 : 4,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: isMobile ? 2.4 : 3.3,
      ),
      itemBuilder: (context, index) {
        final item = cards[index];

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            children: [
              Container(
                height: 38,
                width: 38,
                decoration: BoxDecoration(
                  color: item.color.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(item.icon, color: item.color, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.value.toString(),
                      style: GoogleFonts.poppins(
                        color: textDark,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        color: Colors.grey.shade600,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ============================================================
  // REQUEST PANEL
  // ============================================================

  Widget _buildRequestPanel(bool isMobile) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(isMobile ? 13 : 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Request Records',
                  style: GoogleFonts.poppins(
                    color: textDark,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '${_filteredRequests.length} records',
                style: GoogleFonts.poppins(
                  color: Colors.grey.shade600,
                  fontSize: 11,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (isMobile)
            Column(
              children: [
                _buildSearchField(),
                const SizedBox(height: 10),
                _buildStatusDropdown(),
              ],
            )
          else
            Row(
              children: [
                Expanded(flex: 3, child: _buildSearchField()),
                const SizedBox(width: 12),
                Expanded(flex: 1, child: _buildStatusDropdown()),
              ],
            ),
          const SizedBox(height: 16),
          if (_filteredRequests.isEmpty)
            _buildEmptyState()
          else ...[
            if (isMobile) _buildMobileList() else _buildDesktopTable(),

            // Pagination: no divider above it.
            const SizedBox(height: 12),
            _buildPagination(isMobile),
          ],
        ],
      ),
    );
  }

  // ============================================================
  // SEARCH FIELD
  // ============================================================

  Widget _buildSearchField() {
    return SizedBox(
      height: 44,
      child: TextField(
        controller: _searchController,
        onChanged: _onSearchChanged,
        style: GoogleFonts.poppins(fontSize: 12, color: textDark),
        decoration: InputDecoration(
          hintText: 'Search request number, student, or document...',
          hintStyle: GoogleFonts.poppins(
            fontSize: 11,
            color: Colors.grey.shade500,
          ),
          prefixIcon: Icon(Icons.search, size: 19, color: Colors.grey.shade600),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  onPressed: () {
                    _searchController.clear();
                    _onSearchChanged('');
                  },
                  icon: const Icon(Icons.close, size: 17),
                )
              : null,
          filled: true,
          fillColor: const Color(0xFFF7F9F7),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(9),
            borderSide: const BorderSide(color: borderColor),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(9),
            borderSide: const BorderSide(color: primaryGreen, width: 1.2),
          ),
        ),
      ),
    );
  }

  // ============================================================
  // STATUS FILTER
  // ============================================================

  Widget _buildStatusDropdown() {
    return SizedBox(
      height: 44,
      child: DropdownButtonFormField<String>(
        value: _selectedStatus,
        isExpanded: true,
        style: GoogleFonts.poppins(fontSize: 11, color: textDark),
        decoration: InputDecoration(
          labelText: 'Filter Status',
          labelStyle: GoogleFonts.poppins(fontSize: 10),
          filled: true,
          fillColor: const Color(0xFFF7F9F7),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 8,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(9),
            borderSide: const BorderSide(color: borderColor),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(9),
            borderSide: const BorderSide(color: primaryGreen, width: 1.2),
          ),
        ),
        items: _statusOptions.map((status) {
          return DropdownMenuItem<String>(
            value: status,
            child: Text(status, overflow: TextOverflow.ellipsis),
          );
        }).toList(),
        onChanged: _onStatusChanged,
      ),
    );
  }

  // ============================================================
  // DESKTOP TABLE
  // ============================================================

  Widget _buildDesktopTable() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFF4F7F5),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              _headerCell('REQUEST NUMBER', flex: 2),
              _headerCell('STUDENT', flex: 2),
              _headerCell('DOCUMENT', flex: 2),
              _headerCell('DATE SUBMITTED', flex: 1),
              _headerCell('AMOUNT', flex: 1),
              _headerCell('STATUS', flex: 1),
              const SizedBox(width: 28),
            ],
          ),
        ),
        ..._currentPageRequests.map((request) => _buildDesktopRow(request)),
      ],
    );
  }

  Widget _headerCell(String title, {required int flex}) {
    return Expanded(
      flex: flex,
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.poppins(
          color: Colors.grey.shade600,
          fontSize: 9,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
        ),
      ),
    );
  }

  Widget _buildDesktopRow(DocumentRequest request) {
    return InkWell(
      onTap: () => _showRequestDetails(request),
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: borderColor)),
        ),
        child: Row(
          children: [
            Expanded(
              flex: 2,
              child: Text(
                request.requestNumber,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  color: primaryGreen,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      request.studentName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        color: textDark,
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (request.studentEmail != null &&
                        request.studentEmail!.isNotEmpty)
                      Text(
                        request.studentEmail!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          color: Colors.grey.shade500,
                          fontSize: 9,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text(
                  request.documentName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(color: textDark, fontSize: 10),
                ),
              ),
            ),
            Expanded(
              flex: 1,
              child: Text(
                _formatDate(request.createdAt),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  color: Colors.grey.shade700,
                  fontSize: 10,
                ),
              ),
            ),
            Expanded(
              flex: 1,
              child: Text(
                _formatAmount(request.totalAmount),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  color: textDark,
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Expanded(
              flex: 1,
              child: Align(
                alignment: Alignment.centerLeft,
                child: _buildStatusBadge(request.status),
              ),
            ),
            SizedBox(
              width: 28,
              child: Icon(
                Icons.chevron_right,
                color: Colors.grey.shade400,
                size: 19,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // MOBILE LIST
  // ============================================================

  Widget _buildMobileList() {
    return Column(
      children: _currentPageRequests.map((request) {
        return InkWell(
          onTap: () => _showRequestDetails(request),
          borderRadius: BorderRadius.circular(9),
          child: Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 9),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              border: Border.all(color: borderColor),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        request.requestNumber,
                        style: GoogleFonts.poppins(
                          color: primaryGreen,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    _buildStatusBadge(request.status),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  request.studentName,
                  style: GoogleFonts.poppins(
                    color: textDark,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  request.documentName,
                  style: GoogleFonts.poppins(
                    color: Colors.grey.shade700,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(
                      Icons.calendar_today_outlined,
                      size: 12,
                      color: Colors.grey.shade500,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      _formatDate(request.createdAt),
                      style: GoogleFonts.poppins(
                        color: Colors.grey.shade600,
                        fontSize: 10,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      _formatAmount(request.totalAmount),
                      style: GoogleFonts.poppins(
                        color: textDark,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  // ============================================================
  // STATUS BADGE
  // ============================================================

  Widget _buildStatusBadge(String status) {
    final color = _statusColor(status);

    return Container(
      constraints: const BoxConstraints(maxWidth: 145),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        _formatStatus(status),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.poppins(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  // ============================================================
  // PAGINATION
  // ============================================================

  Widget _buildPagination(bool isMobile) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: isMobile
          ? Column(
              children: [
                Text(
                  'Showing $_startRecord–$_endRecord of ${_filteredRequests.length} requests',
                  style: GoogleFonts.poppins(
                    color: Colors.grey.shade600,
                    fontSize: 10,
                  ),
                ),
                const SizedBox(height: 10),
                _buildPaginationControls(),
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: Text(
                    'Showing $_startRecord–$_endRecord of ${_filteredRequests.length} requests',
                    style: GoogleFonts.poppins(
                      color: Colors.grey.shade600,
                      fontSize: 10,
                    ),
                  ),
                ),
                _buildPaginationControls(),
              ],
            ),
    );
  }

  Widget _buildPaginationControls() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _paginationButton(
          icon: Icons.chevron_left,
          enabled: _currentPage > 0,
          onTap: () => _goToPage(_currentPage - 1),
        ),
        const SizedBox(width: 10),
        Text(
          'Page ${_currentPage + 1} of $_totalPages',
          style: GoogleFonts.poppins(
            color: textDark,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(width: 10),
        _paginationButton(
          icon: Icons.chevron_right,
          enabled: _currentPage < _totalPages - 1,
          onTap: () => _goToPage(_currentPage + 1),
        ),
      ],
    );
  }

  Widget _paginationButton({
    required IconData icon,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        height: 32,
        width: 34,
        decoration: BoxDecoration(
          color: enabled ? primaryGreen : Colors.grey.shade200,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Icon(
          icon,
          size: 19,
          color: enabled ? Colors.white : Colors.grey,
        ),
      ),
    );
  }

  // ============================================================
  // EMPTY STATE
  // ============================================================

  Widget _buildEmptyState() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 45),
      child: Center(
        child: Column(
          children: [
            Icon(Icons.inbox_outlined, size: 42, color: Colors.grey.shade400),
            const SizedBox(height: 10),
            Text(
              'No requests found',
              style: GoogleFonts.poppins(
                color: textDark,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Try another search or status filter.',
              style: GoogleFonts.poppins(
                color: Colors.grey.shade600,
                fontSize: 10,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // ERROR STATE
  // ============================================================

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.red, size: 42),
            const SizedBox(height: 12),
            Text(
              'Unable to load requests',
              style: GoogleFonts.poppins(
                color: textDark,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _errorMessage ?? 'An unexpected error occurred.',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                color: Colors.grey.shade600,
                fontSize: 11,
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _loadRequests,
              icon: const Icon(Icons.refresh),
              label: const Text('Try Again'),
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryGreen,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // REQUEST DETAILS
  // ============================================================

  void _showRequestDetails(DocumentRequest request) {
    showDialog(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480, maxHeight: 650),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Request Details',
                          style: GoogleFonts.poppins(
                            color: textDark,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const Divider(),
                  const SizedBox(height: 8),
                  _detailRow('Request Number', request.requestNumber),
                  _detailRow('Student Name', request.studentName),
                  _detailRow(
                    'Student Email',
                    request.studentEmail ?? 'Not available',
                  ),
                  _detailRow(
                    'Student ID',
                    request.studentId ?? 'Not available',
                  ),
                  _detailRow('Document', request.documentName),
                  _detailRow('Quantity', request.quantity.toString()),
                  _detailRow('Unit Price', _formatAmount(request.unitPrice)),
                  _detailRow(
                    'Total Amount',
                    _formatAmount(request.totalAmount),
                  ),
                  _detailRow('Purpose', request.purpose ?? 'Not specified'),
                  _detailRow('Payment Status', request.paymentStatus),
                  _detailRow('Request Status', _formatStatus(request.status)),
                  _detailRow('Date Submitted', _formatDate(request.createdAt)),
                  _detailRow(
                    'Requirements',
                    request.requirementsPassed
                        ? 'Passed'
                        : 'Pending / Incomplete',
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryGreen,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: Text(
                        'Close',
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: GoogleFonts.poppins(
                color: Colors.grey.shade600,
                fontSize: 11,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: GoogleFonts.poppins(
                color: textDark,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// SUMMARY CARD MODEL
// ============================================================

class _SummaryItem {
  final String title;
  final int value;
  final IconData icon;
  final Color color;

  const _SummaryItem({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });
}
