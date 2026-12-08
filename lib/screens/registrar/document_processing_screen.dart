import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../repositories/document_request_repository.dart';
import '../../models/document_request.dart';
import '../../widgets/app_drawer.dart';
import '../../widgets/app_drawer_menu_button.dart';
import '../../widgets/notification_bell.dart';
import '../../widgets/pagination_bar.dart';
import '../../routes/app_routes.dart';
import '../../utils/student_types.dart';

class DocumentProcessingScreen extends StatefulWidget {
  const DocumentProcessingScreen({super.key});

  @override
  State<DocumentProcessingScreen> createState() =>
      _DocumentProcessingScreenState();
}

class _DocumentProcessingScreenState extends State<DocumentProcessingScreen> {
  final DocumentRequestRepository _repo = DocumentRequestRepository();
  final TextEditingController _searchController = TextEditingController();

  List<DocumentRequest> _allRequests = [];
  List<DocumentRequest> _filteredRequests = [];
  bool _isLoading = true;

  // Filters and sorting.
  String _selectedFilter = 'Pending';

  /// 'All' or a student type ('Student', 'Inactive', 'Alumni', 'Former').
  String _selectedType = 'All';
  String _sortOption = 'Date (Newest)';

  /// Current page of [_filteredRequests], 0-based.
  int _page = 0;
  String _lastFilterKey = '';
  final ScrollController _listScroll = ScrollController();

  static const Color _brandGreen = Color(0xFF006633);
  static const Color _brandGreenDark = Color(0xFF004D26);
  static const Color _bgColor = Color(0xFFF3F7F5);

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_filterAndSort);
    _loadData();
  }

  @override
  void dispose() {
    _searchController.removeListener(_filterAndSort);
    _searchController.dispose();
    _listScroll.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    if (mounted) {
      setState(() => _isLoading = true);
    }

    try {
      final requests = await _repo.getAllRequests();

      if (!mounted) return;

      _allRequests = requests;
      _filterAndSort();

      if (mounted) {
        setState(() => _isLoading = false);
      }
    } catch (e) {
      if (!mounted) return;

      setState(() => _isLoading = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error loading requests: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _filterAndSort() {
    if (!mounted) return;

    final query = _searchController.text.toLowerCase().trim();

    // 1. Filter.
    List<DocumentRequest> result = _allRequests.where((req) {
      final matchesStatus =
          _selectedFilter == 'All' ||
          req.status.toLowerCase() == _selectedFilter.toLowerCase();

      final matchesType =
          _selectedType == 'All' ||
          StudentTypes.label(req.studentCategory) ==
              StudentTypes.label(_selectedType);

      final matchesSearch =
          req.studentName.toLowerCase().contains(query) ||
          req.documentName.toLowerCase().contains(query) ||
          req.requestNumber.toLowerCase().contains(query);

      return matchesStatus && matchesType && matchesSearch;
    }).toList();

    // 2. Sort.
    switch (_sortOption) {
      case 'Date (Newest)':
        result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        break;
      case 'Date (Oldest)':
        result.sort((a, b) => a.createdAt.compareTo(b.createdAt));
        break;
      case 'Document (A-Z)':
        result.sort(
          (a, b) => a.documentName.toLowerCase().compareTo(
            b.documentName.toLowerCase(),
          ),
        );
        break;
      case 'Student (A-Z)':
        result.sort(
          (a, b) => a.studentName.toLowerCase().compareTo(
            b.studentName.toLowerCase(),
          ),
        );
        break;
      case 'Status':
        result.sort((a, b) => a.status.compareTo(b.status));
        break;
    }

    // A new search, status tab or sort starts again at page 1; a reload (or
    // the search box firing on a cursor move) keeps the current page.
    final filterKey = '$query|$_selectedFilter|$_selectedType|$_sortOption';
    final filterChanged = filterKey != _lastFilterKey;
    _lastFilterKey = filterKey;

    setState(() {
      _filteredRequests = result;
      _page = filterChanged ? 0 : PaginationBar.clampPage(_page, result.length);
    });
    if (filterChanged && _listScroll.hasClients) _listScroll.jumpTo(0);
  }

  void _goToPage(int page) {
    setState(() => _page = page);
    if (_listScroll.hasClients) _listScroll.jumpTo(0);
  }

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'pending':
        return Colors.orange;
      case 'processing':
        return Colors.blue;
      case 'ready for pickup':
        return Colors.purple;
      case 'completed':
        return Colors.green;
      case 'rejected':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  IconData _statusIcon(String status) {
    switch (status.toLowerCase()) {
      case 'pending':
        return Icons.pending_actions_rounded;
      case 'processing':
        return Icons.autorenew_rounded;
      case 'ready for pickup':
        return Icons.shopping_bag_rounded;
      case 'completed':
        return Icons.check_circle_rounded;
      case 'rejected':
        return Icons.cancel_rounded;
      default:
        return Icons.info_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width > 800;

    return Scaffold(
      backgroundColor: _bgColor,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: isDesktop ? null : const AppDrawerMenuButton(),
        title: Text(
          'Process Requests',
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
          PopupMenuButton<String>(
            tooltip: 'Sort',
            icon: const Icon(Icons.sort_rounded, color: _brandGreenDark),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            onSelected: (value) {
              setState(() => _sortOption = value);
              _filterAndSort();
            },
            itemBuilder: (context) => [
              _buildSortItem('Date (Newest)'),
              _buildSortItem('Date (Oldest)'),
              _buildSortItem('Document (A-Z)'),
              _buildSortItem('Student (A-Z)'),
              _buildSortItem('Status'),
            ],
          ),
          const NotificationBell(),
          const SizedBox(width: 8),
        ],
      ),

      // Mobile uses the standard drawer. Desktop uses the persistent overlay.
      drawer: isDesktop ? null : const AppDrawer(),

      body: SafeArea(
        child: isDesktop
            ? Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  // Main content keeps its position and width during hover.
                  Positioned.fill(
                    child: _buildRequestsContent(isDesktop: true),
                  ),

                  // Persistent desktop sidebar, layered above the content.
                  const Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    child: AppDrawer(sidebarMode: true),
                  ),
                ],
              )
            : _buildRequestsContent(isDesktop: false),
      ),
    );
  }

  Widget _buildRequestsContent({required bool isDesktop}) {
    return _isLoading
        ? const Center(child: CircularProgressIndicator(color: _brandGreen))
        : Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(
                children: [
                  // Search bar and filter chips.
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      isDesktop ? 100 : 24,
                      16,
                      24,
                      8,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: _searchController,
                          style: GoogleFonts.poppins(fontSize: 14),
                          decoration: InputDecoration(
                            hintText: 'Search by name, document, or ref...',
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
                                    icon: const Icon(
                                      Icons.clear,
                                      color: Colors.grey,
                                    ),
                                    onPressed: () => _searchController.clear(),
                                  )
                                : null,
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 14,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide.none,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide(
                                color: Colors.grey.shade200,
                              ),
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
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children:
                                [
                                  'Pending',
                                  'Processing',
                                  'Completed',
                                  'All',
                                ].map((filter) {
                                  final isSelected = _selectedFilter == filter;

                                  return Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: ChoiceChip(
                                      showCheckmark: false,
                                      label: Text(
                                        filter,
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
                                      onSelected: (value) {
                                        if (value) {
                                          setState(() {
                                            _selectedFilter = filter;
                                          });
                                          _filterAndSort();
                                        }
                                      },
                                    ),
                                  );
                                }).toList(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        _buildTypeChips(),
                      ],
                    ),
                  ),

                  // Requests table.
                  Expanded(
                    child: _filteredRequests.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.search_off_rounded,
                                  size: 64,
                                  color: Colors.grey.shade300,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  'No requests found.',
                                  style: GoogleFonts.poppins(
                                    color: Colors.grey.shade500,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _loadData,
                            color: _brandGreen,
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                // Phones: one stacked card per request, so
                                // names and dates are not cut off.
                                final compact = constraints.maxWidth < 600;
                                final rows = PaginationBar.slice(
                                  _filteredRequests,
                                  _page,
                                );
                                final header = compact ? 0 : 1;

                                return ListView.builder(
                                  controller: _listScroll,
                                  padding: EdgeInsets.fromLTRB(
                                    isDesktop ? 100 : (compact ? 16 : 24),
                                    8,
                                    compact ? 16 : 24,
                                    16,
                                  ),
                                  itemCount: rows.length + header,
                                  itemBuilder: (context, index) {
                                    if (index < header) {
                                      return _buildTableHeader();
                                    }
                                    final req = rows[index - header];
                                    return compact
                                        ? _buildCompactRow(req)
                                        : _buildRequestRow(req, isDesktop);
                                  },
                                );
                              },
                            ),
                          ),
                  ),
                  if (PaginationBar.pageCount(_filteredRequests.length) > 1)
                    Container(
                      decoration: const BoxDecoration(
                        border: Border(
                          top: BorderSide(color: Color(0xFFE3EAE6)),
                        ),
                      ),
                      child: PaginationBar(
                        page: _page,
                        totalItems: _filteredRequests.length,
                        onPageChanged: _goToPage,
                        color: _brandGreen,
                        padding: EdgeInsets.fromLTRB(
                          isDesktop ? 100 : 16,
                          2,
                          16,
                          2,
                        ),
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
          const SizedBox(width: 12),
          _buildHeaderText('Student / Document', flex: 3),
          _buildHeaderText('Amount', flex: 2),
          _buildHeaderText('Date', flex: 2),
          _buildHeaderText('Status', flex: 2),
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

  // REQUEST CARD (PHONES).
  /// Requests split by the student's type, so the Registrar can work on
  /// one group at a time. Counts follow the status tab and search.
  Widget _buildTypeChips() {
    final query = _searchController.text.toLowerCase().trim();
    final base = _allRequests.where((req) {
      final matchesStatus =
          _selectedFilter == 'All' ||
          req.status.toLowerCase() == _selectedFilter.toLowerCase();
      return matchesStatus &&
          (req.studentName.toLowerCase().contains(query) ||
              req.documentName.toLowerCase().contains(query) ||
              req.requestNumber.toLowerCase().contains(query));
    }).toList();

    int count(String type) => type == 'All'
        ? base.length
        : base
              .where(
                (r) =>
                    StudentTypes.label(r.studentCategory) ==
                    StudentTypes.label(type),
              )
              .length;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              'TYPE',
              style: GoogleFonts.poppins(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: Colors.grey.shade600,
              ),
            ),
          ),
          for (final type in ['All', ...StudentTypes.categories])
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                showCheckmark: false,
                label: Text(
                  '${type == 'All' ? 'All' : StudentTypes.label(type)} · '
                  '${count(type)}',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: _selectedType == type
                        ? FontWeight.bold
                        : FontWeight.normal,
                    color: _selectedType == type
                        ? Colors.white
                        : Colors.black87,
                  ),
                ),
                selected: _selectedType == type,
                selectedColor: _brandGreen,
                backgroundColor: Colors.white,
                side: BorderSide(
                  color: _selectedType == type
                      ? _brandGreen
                      : Colors.grey.shade300,
                ),
                onSelected: (value) {
                  if (!value) return;
                  setState(() => _selectedType = type);
                  _filterAndSort();
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCompactRow(DocumentRequest req) {
    final color = _statusColor(req.status);

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => context.push(AppRoutes.requestDetail, extra: req),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey.shade100),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(_statusIcon(req.status), color: color, size: 18),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          req.studentName,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: _brandGreenDark,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      StudentTypeChip(req.studentCategory),
                    ],
                  ),
                  Text(
                    req.documentName,
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: Colors.grey.shade700,
                    ),
                  ),
                  Text(
                    DateFormat('MMM d, yyyy').format(req.createdAt.toLocal()),
                    style: GoogleFonts.poppins(
                      fontSize: 11,
                      color: Colors.grey.shade500,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '₱${req.totalAmount.toStringAsFixed(2)}',
                  style: GoogleFonts.poppins(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: _brandGreenDark,
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    req.status.toUpperCase(),
                    style: GoogleFonts.poppins(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                ),
              ],
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: Colors.grey,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  // REQUEST TABLE ROW.
  Widget _buildRequestRow(DocumentRequest req, bool isDesktop) {
    final color = _statusColor(req.status);

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => context.push(AppRoutes.requestDetail, extra: req),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey.shade100),
        ),
        child: Row(
          children: [
            // Status icon.
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(_statusIcon(req.status), color: color, size: 20),
            ),
            const SizedBox(width: 12),

            // Student name and document.
            Expanded(
              flex: 3,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          req.studentName,
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: _brandGreenDark,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      StudentTypeChip(req.studentCategory),
                    ],
                  ),
                  Text(
                    req.documentName,
                    style: GoogleFonts.poppins(
                      fontSize: 11,
                      color: Colors.grey.shade600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),

            // Amount.
            if (isDesktop || MediaQuery.of(context).size.width > 500)
              Expanded(
                flex: 2,
                child: Text(
                  '₱${req.totalAmount.toStringAsFixed(2)}',
                  style: GoogleFonts.poppins(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: _brandGreenDark,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),

            // Date.
            Expanded(
              flex: 2,
              child: Text(
                DateFormat('MMM d, yyyy').format(req.createdAt.toLocal()),
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  color: Colors.grey.shade600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),

            // Status badge.
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      req.status.toUpperCase(),
                      style: GoogleFonts.poppins(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                  ),
                ),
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
}
