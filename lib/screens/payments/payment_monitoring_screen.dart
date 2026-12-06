import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../models/document_request.dart';
import '../../repositories/document_request_repository.dart';
import '../../widgets/app_drawer.dart';
import '../../widgets/pagination_bar.dart';

/// Payment monitoring for staff. Top to bottom, by importance:
/// receipts waiting for verification, money collected / awaiting / unpaid,
/// then the records with status tabs, a compact search and sort.
class PaymentMonitoringScreen extends StatefulWidget {
  const PaymentMonitoringScreen({super.key});

  @override
  State<PaymentMonitoringScreen> createState() =>
      _PaymentMonitoringScreenState();
}

class _PaymentMonitoringScreenState extends State<PaymentMonitoringScreen> {
  final DocumentRequestRepository _repository = DocumentRequestRepository();
  final TextEditingController _searchController = TextEditingController();
  final GlobalKey _recordsKey = GlobalKey();

  List<DocumentRequest> _requests = [];

  bool _isLoading = true;
  String? _error;

  String _selectedFilter = 'All';
  String _selectedSort = 'Newest First';
  String _lastQuery = '';

  /// Current page of the records, 0-based.
  int _currentPage = 0;

  static const Color primaryGreen = Color(0xFF176B3A);
  static const Color backgroundColor = Color(0xFFF5F8F6);
  static const Color _ink = Color(0xFF1D2939);
  static const Color _line = Color(0xFFE8EDE9);
  static const Color _amber = Color(0xFFB7791F);

  /// Status tabs: (filter value, short label). Pending first: it needs action.
  static const List<(String, String)> _filters = [
    ('All', 'All'),
    ('Pending Verification', 'Pending'),
    ('Unpaid', 'Unpaid'),
    ('Paid', 'Paid'),
    ('Rejected', 'Rejected'),
  ];

  static const List<String> _sortOptions = [
    'Newest First',
    'Oldest First',
    'Student Name A-Z',
    'Student Name Z-A',
    'Highest Amount',
    'Lowest Amount',
  ];

  @override
  void initState() {
    super.initState();
    _loadPayments();

    _searchController.addListener(() {
      // Fires on cursor moves too; only a new query goes back to page 1.
      if (!mounted || _searchController.text == _lastQuery) return;
      _lastQuery = _searchController.text;
      setState(() => _currentPage = 0);
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadPayments() async {
    if (!mounted) return;

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final results = await _repository.getAllRequests();

      if (!mounted) return;

      setState(() {
        _requests = results;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  String _normalize(String value) => value.trim().toLowerCase();

  bool _hasStatus(DocumentRequest request, String status) =>
      _normalize(request.paymentStatus) == _normalize(status);

  bool _matchesSearch(DocumentRequest request) {
    final query = _normalize(_searchController.text);

    if (query.isEmpty) return true;

    return _normalize(request.studentName).contains(query) ||
        _normalize(request.studentId ?? '').contains(query) ||
        _normalize(request.requestNumber).contains(query) ||
        _normalize(request.documentName).contains(query);
  }

  DateTime _paymentDate(DocumentRequest request) {
    return request.paymentSubmittedAt ?? request.createdAt;
  }

  List<DocumentRequest> _filteredRequests() {
    final results = _requests
        .where(
          (r) => _selectedFilter == 'All' || _hasStatus(r, _selectedFilter),
        )
        .where(_matchesSearch)
        .toList();

    int byName(DocumentRequest a, DocumentRequest b) =>
        a.studentName.toLowerCase().compareTo(b.studentName.toLowerCase());

    switch (_selectedSort) {
      case 'Oldest First':
        results.sort((a, b) => _paymentDate(a).compareTo(_paymentDate(b)));
      case 'Student Name A-Z':
        results.sort(byName);
      case 'Student Name Z-A':
        results.sort((a, b) => byName(b, a));
      case 'Highest Amount':
        results.sort((a, b) => b.totalAmount.compareTo(a.totalAmount));
      case 'Lowest Amount':
        results.sort((a, b) => a.totalAmount.compareTo(b.totalAmount));
      default:
        results.sort((a, b) => _paymentDate(b).compareTo(_paymentDate(a)));
    }

    return results;
  }

  int _countByStatus(String status) {
    if (status == 'All') return _requests.length;
    return _requests.where((r) => _hasStatus(r, status)).length;
  }

  double _sumByStatus(String status) => _requests
      .where((r) => _hasStatus(r, status))
      .fold(0.0, (sum, r) => sum + r.totalAmount);

  void _setFilter(String filter) {
    setState(() {
      _selectedFilter = filter;
      _currentPage = 0;
    });
  }

  void _goToPage(int page) {
    setState(() => _currentPage = page);
    final records = _recordsKey.currentContext;
    if (records != null) {
      Scrollable.ensureVisible(
        records,
        duration: const Duration(milliseconds: 250),
      );
    }
  }

  String _currency(double amount) {
    return NumberFormat.currency(
      locale: 'en_PH',
      symbol: '₱',
      decimalDigits: 2,
    ).format(amount);
  }

  String _formatDate(DateTime? date) {
    if (date == null) return 'Not submitted';

    return DateFormat('MMM dd, yyyy • hh:mm a').format(date.toLocal());
  }

  Color _statusColor(String status) {
    switch (_normalize(status)) {
      case 'paid':
        return const Color(0xFF16834A);
      case 'pending verification':
        return _amber;
      case 'rejected':
        return const Color(0xFFDC4444);
      default:
        return const Color(0xFF64748B);
    }
  }

  IconData _statusIcon(String status) {
    switch (_normalize(status)) {
      case 'paid':
        return Icons.check_circle_outline;
      case 'pending verification':
        return Icons.hourglass_top_rounded;
      case 'rejected':
        return Icons.cancel_outlined;
      default:
        return Icons.money_off_outlined;
    }
  }

  // ============================================================
  // 1. NEEDS ATTENTION
  // ============================================================

  Widget _buildAttentionBar() {
    final pending = _countByStatus('Pending Verification');
    if (pending == 0) return const SizedBox.shrink();

    final reviewing = _selectedFilter == 'Pending Verification';

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8EB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF5DDB0)),
      ),
      child: Row(
        children: [
          const Icon(Icons.hourglass_top_rounded, color: _amber, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              pending == 1
                  ? '1 payment is waiting for verification'
                  : '$pending payments are waiting for verification',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFF7A4F0E),
              ),
            ),
          ),
          if (!reviewing)
            TextButton(
              onPressed: () => _setFilter('Pending Verification'),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF7A4F0E),
                visualDensity: VisualDensity.compact,
                textStyle: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: const Text('Review now'),
            ),
        ],
      ),
    );
  }

  // ============================================================
  // 2. OVERVIEW
  // ============================================================

  Widget _buildOverview() {
    final metrics = [
      (
        'Collected',
        _sumByStatus('Paid'),
        '${_countByStatus('Paid')} paid',
        primaryGreen,
      ),
      (
        'Awaiting verification',
        _sumByStatus('Pending Verification'),
        '${_countByStatus('Pending Verification')} receipts',
        _amber,
      ),
      (
        'Unpaid',
        _sumByStatus('Unpaid'),
        '${_countByStatus('Unpaid')} requests',
        const Color(0xFF64748B),
      ),
    ];

    Widget metric((String, double, String, Color) m) {
      final (label, amount, detail, color) = m;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey.shade600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                _currency(amount),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: _ink,
                ),
              ),
            ),
            Text(
              detail,
              style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _line),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 520) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < metrics.length; i++) ...[
                  if (i > 0) const Divider(height: 1, color: _line),
                  metric(metrics[i]),
                ],
              ],
            );
          }

          return IntrinsicHeight(
            child: Row(
              children: [
                for (var i = 0; i < metrics.length; i++) ...[
                  if (i > 0) const VerticalDivider(width: 1, color: _line),
                  Expanded(child: metric(metrics[i])),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  // ============================================================
  // 3. RECORDS: toolbar
  // ============================================================

  Widget _buildStatusTabs() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (value, label) in _filters)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: _statusTab(value, label),
            ),
        ],
      ),
    );
  }

  Widget _statusTab(String value, String label) {
    final selected = _selectedFilter == value;
    final count = _countByStatus(value);

    return Material(
      color: selected ? primaryGreen : const Color(0xFFF2F5F3),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _setFilter(value),
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : Colors.grey.shade700,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: selected
                      ? Colors.white.withValues(alpha: 0.8)
                      : Colors.grey.shade500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchField() {
    return SizedBox(
      height: 36,
      child: TextField(
        controller: _searchController,
        style: const TextStyle(fontSize: 12.5),
        textAlignVertical: TextAlignVertical.center,
        decoration: InputDecoration(
          isDense: true,
          hintText: 'Search name, ID or request #',
          hintStyle: TextStyle(fontSize: 12.5, color: Colors.grey.shade500),
          prefixIcon: Icon(Icons.search, size: 18, color: Colors.grey.shade500),
          prefixIconConstraints: const BoxConstraints(minWidth: 36),
          suffixIcon: _searchController.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear',
                  iconSize: 16,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.clear),
                  onPressed: _searchController.clear,
                ),
          filled: true,
          fillColor: const Color(0xFFF9FBF9),
          contentPadding: const EdgeInsets.symmetric(horizontal: 10),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: primaryGreen),
          ),
        ),
      ),
    );
  }

  Widget _buildSortMenu() {
    return PopupMenuButton<String>(
      tooltip: 'Sort: $_selectedSort',
      initialValue: _selectedSort,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      onSelected: (value) {
        setState(() {
          _selectedSort = value;
          _currentPage = 0;
        });
      },
      itemBuilder: (context) => [
        for (final option in _sortOptions)
          PopupMenuItem(
            value: option,
            height: 40,
            child: Row(
              children: [
                Icon(
                  Icons.check_rounded,
                  size: 16,
                  color: option == _selectedSort
                      ? primaryGreen
                      : Colors.transparent,
                ),
                const SizedBox(width: 8),
                Text(option, style: const TextStyle(fontSize: 13)),
              ],
            ),
          ),
      ],
      child: Container(
        height: 36,
        width: 36,
        decoration: BoxDecoration(
          color: const Color(0xFFF9FBF9),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.grey.shade300),
        ),
        child: const Icon(Icons.sort_rounded, size: 18, color: primaryGreen),
      ),
    );
  }

  Widget _buildToolbar() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final searchAndSort = Row(
          children: [
            Expanded(child: _buildSearchField()),
            const SizedBox(width: 6),
            _buildSortMenu(),
          ],
        );

        if (constraints.maxWidth < 720) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildStatusTabs(),
              const SizedBox(height: 10),
              searchAndSort,
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: _buildStatusTabs()),
            const SizedBox(width: 12),
            SizedBox(width: 300, child: searchAndSort),
          ],
        );
      },
    );
  }

  // ============================================================
  // 3. RECORDS: rows
  // ============================================================

  Widget _buildStatusBadge(String status) {
    final color = _statusColor(status);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_statusIcon(status), size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            status,
            style: TextStyle(
              color: color,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _detail(IconData icon, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: Colors.grey.shade500),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700),
          ),
        ),
      ],
    );
  }

  ButtonStyle _smallButton({Color? color, bool outlined = false}) {
    final c = color ?? primaryGreen;
    return ButtonStyle(
      visualDensity: VisualDensity.compact,
      minimumSize: const WidgetStatePropertyAll(Size(0, 32)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      foregroundColor: WidgetStatePropertyAll(outlined ? c : Colors.white),
      iconColor: WidgetStatePropertyAll(outlined ? c : Colors.white),
      backgroundColor: WidgetStatePropertyAll(
        outlined ? Colors.transparent : c,
      ),
      side: outlined
          ? WidgetStatePropertyAll(BorderSide(color: c.withValues(alpha: 0.6)))
          : null,
    );
  }

  Widget _buildRequestRow(DocumentRequest request) {
    final pending = request.isPaymentPending;
    final hasReceipt = request.hasPaymentReceipt;
    final name = request.studentName.trim();

    final method = request.paymentMethod ?? 'No method';
    final reference = request.paymentReference;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: pending ? const Color(0xFFFFFCF5) : Colors.white,
        border: const Border(bottom: BorderSide(color: _line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: primaryGreen.withValues(alpha: 0.08),
                child: Text(
                  name.isEmpty ? '?' : name[0].toUpperCase(),
                  style: const TextStyle(
                    color: primaryGreen,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isEmpty ? 'Unknown student' : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: _ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${request.studentId ?? 'No ID'} · '
                      '#${request.requestNumber}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.grey.shade600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 14,
                      runSpacing: 4,
                      children: [
                        _detail(
                          Icons.description_outlined,
                          request.documentName,
                        ),
                        _detail(
                          Icons.account_balance_wallet_outlined,
                          reference == null || reference.isEmpty
                              ? method
                              : '$method · Ref $reference',
                        ),
                        _detail(
                          Icons.schedule_rounded,
                          _formatDate(request.paymentSubmittedAt),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _currency(request.totalAmount),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: _ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  _buildStatusBadge(request.paymentStatus),
                ],
              ),
            ],
          ),
          if (hasReceipt || pending)
            Padding(
              padding: const EdgeInsets.only(top: 10, left: 46),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (hasReceipt)
                    OutlinedButton.icon(
                      onPressed: () => _viewReceipt(request),
                      style: _smallButton(outlined: true),
                      icon: const Icon(Icons.receipt_long_outlined, size: 15),
                      label: const Text('Receipt'),
                    )
                  else
                    Text(
                      'No receipt uploaded',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.grey.shade500,
                      ),
                    ),
                  if (pending) ...[
                    FilledButton.icon(
                      onPressed: () => _confirmReview(request, approved: true),
                      style: _smallButton(),
                      icon: const Icon(Icons.check, size: 15),
                      label: const Text('Verify'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _confirmReview(request, approved: false),
                      style: _smallButton(color: Colors.red, outlined: true),
                      icon: const Icon(Icons.close, size: 15),
                      label: const Text('Reject'),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _viewReceipt(DocumentRequest request) async {
    final path = request.paymentReceiptPath;

    if (path == null || path.isEmpty) return;

    try {
      final url = await _repository.getPaymentReceiptUrl(path);

      if (!mounted) return;

      final extension = (request.paymentReceiptName ?? path)
          .split('.')
          .last
          .toLowerCase();

      final isImage = ['jpg', 'jpeg', 'png', 'webp'].contains(extension);

      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return Dialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 650),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Payment Receipt',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (isImage)
                      SizedBox(
                        height: 420,
                        child: InteractiveViewer(
                          child: Image.network(
                            url,
                            fit: BoxFit.contain,
                            errorBuilder: (context, error, stackTrace) {
                              return const Center(
                                child: Text('Unable to display receipt image.'),
                              );
                            },
                          ),
                        ),
                      )
                    else
                      Column(
                        children: [
                          const Icon(
                            Icons.picture_as_pdf,
                            size: 55,
                            color: Colors.red,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            request.paymentReceiptName ?? 'Receipt PDF',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'PDF receipt link:',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          SelectableText(url),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: url));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Receipt link copied.'),
                                ),
                              );
                            },
                            icon: const Icon(Icons.copy),
                            label: const Text('Copy receipt link'),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Unable to open receipt: $e')));
    }
  }

  Future<void> _confirmReview(
    DocumentRequest request, {
    required bool approved,
  }) async {
    final action = approved ? 'verify' : 'reject';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          title: Text(approved ? 'Verify Payment?' : 'Reject Payment?'),
          content: Text(
            approved
                ? 'Confirm that you have checked the receipt for ${request.studentName} and want to mark this payment as Paid?'
                : 'Are you sure you want to reject the submitted payment of ${_currency(request.totalAmount)}?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: FilledButton.styleFrom(
                backgroundColor: approved ? primaryGreen : Colors.red,
              ),
              child: Text(approved ? 'Verify Payment' : 'Reject Payment'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    try {
      await _repository.reviewPayment(request.id, approved: approved);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            approved
                ? 'Payment successfully verified.'
                : 'Payment successfully rejected.',
          ),
          backgroundColor: approved ? primaryGreen : Colors.red,
        ),
      );

      await _loadPayments();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to $action payment: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Widget _buildEmptyState() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
      child: Column(
        children: [
          Icon(
            Icons.receipt_long_outlined,
            size: 40,
            color: Colors.grey.shade400,
          ),
          const SizedBox(height: 10),
          const Text(
            'No payment records found',
            style: TextStyle(fontWeight: FontWeight.w600, color: _ink),
          ),
          const SizedBox(height: 4),
          Text(
            'Try another status or search.',
            style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 45, color: Colors.red),
            const SizedBox(height: 12),
            const Text(
              'Unable to load payment records',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _loadPayments,
              icon: const Icon(Icons.refresh),
              label: const Text('Try Again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: primaryGreen),
      );
    }

    if (_error != null) return _buildErrorState();

    final filtered = _filteredRequests();
    _currentPage = PaginationBar.clampPage(_currentPage, filtered.length);
    final pageRows = PaginationBar.slice(filtered, _currentPage);

    return RefreshIndicator(
      onRefresh: _loadPayments,
      color: primaryGreen,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildAttentionBar(),
                  _buildOverview(),
                  const SizedBox(height: 16),
                  Container(
                    key: _recordsKey,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _line),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  const Text(
                                    'Payment Records',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: _ink,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    '${filtered.length} shown · '
                                    '$_selectedSort',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Colors.grey.shade500,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              _buildToolbar(),
                            ],
                          ),
                        ),
                        const Divider(height: 1, color: _line),
                        if (filtered.isEmpty)
                          _buildEmptyState()
                        else ...[
                          ...pageRows.map(_buildRequestRow),
                          PaginationBar(
                            page: _currentPage,
                            totalItems: filtered.length,
                            onPageChanged: _goToPage,
                            color: primaryGreen,
                            padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 1000;

        return Scaffold(
          backgroundColor: backgroundColor,

          // Mobile sidebar
          drawer: isDesktop ? null : const AppDrawer(),

          appBar: AppBar(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.white,
            elevation: 0,
            title: const Text(
              'Payment Monitoring',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 17,
                color: _ink,
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'Refresh payments',
                onPressed: _loadPayments,
                icon: const Icon(Icons.refresh, color: primaryGreen),
              ),
              const SizedBox(width: 8),
            ],
            bottom: const PreferredSize(
              preferredSize: Size.fromHeight(1),
              child: Divider(height: 1, color: _line),
            ),
          ),

          // Desktop sidebar and content
          body: isDesktop
              ? Row(
                  children: [
                    const AppDrawer(sidebarMode: true),
                    Expanded(child: _buildContent()),
                  ],
                )
              : _buildContent(),
        );
      },
    );
  }
}
