import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';

import '../../providers/auth_provider.dart';
import '../../repositories/document_request_repository.dart';
import '../../models/document_request.dart';
import '../../widgets/app_drawer.dart';
import '../../widgets/blurred_background.dart';
import '../../routes/app_routes.dart';

class PaymentScreen extends StatefulWidget {
  final DocumentRequest? initialRequest;

  const PaymentScreen({super.key, this.initialRequest});

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen>
    with WidgetsBindingObserver {
  final DocumentRequestRepository _repository = DocumentRequestRepository();

  List<DocumentRequest> _requests = [];
  bool _isLoading = true;
  bool _initialPaymentHandled = false;

  static const Color _brandGreen = Color(0xFF006633);
  static const Color _brandGreenDark = Color(0xFF004D26);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadData();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadData();
    }
  }

  Future<void> _loadData() async {
    if (!mounted) return;

    setState(() => _isLoading = true);

    try {
      final email = context.read<AuthProvider>().profile?.email;

      if (email == null || email.trim().isEmpty) {
        if (mounted) {
          setState(() {
            _requests = [];
            _isLoading = false;
          });
        }
        return;
      }

      final requests = await _repository.getStudentRequests(email);

      if (!mounted) return;

      setState(() {
        _requests = requests;
        _isLoading = false;
      });

      // Automatically open the exact request passed by Pay Now.
      if (widget.initialRequest != null && !_initialPaymentHandled) {
        _initialPaymentHandled = true;

        DocumentRequest? selectedRequest;

        for (final request in requests) {
          if (request.id == widget.initialRequest!.id) {
            selectedRequest = request;
            break;
          }
        }

        if (selectedRequest != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _openPaymentDialog(selectedRequest!);
            }
          });
        } else {
          _showMessage(
            'The selected request could not be found. Please refresh.',
            isError: true,
          );
        }
      }
    } catch (e) {
      debugPrint('Error loading payment requests: $e');

      if (mounted) {
        setState(() => _isLoading = false);
        _showMessage(
          'Unable to load payment records. Please try again.',
          isError: true,
        );
      }
    }
  }

  bool _canSubmitPayment(DocumentRequest request) {
    final status = request.paymentStatus.toLowerCase().trim();

    return !request.isPaid && (status == 'unpaid' || status == 'rejected');
  }

  Color _paymentStatusColor(String status) {
    switch (status.toLowerCase().trim()) {
      case 'paid':
        return Colors.green;
      case 'pending verification':
        return Colors.orange;
      case 'rejected':
        return Colors.red;
      case 'unpaid':
        return Colors.grey;
      default:
        return Colors.blueGrey;
    }
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: GoogleFonts.poppins(fontSize: 12)),
        backgroundColor: isError ? Colors.red.shade700 : _brandGreen,
      ),
    );
  }

  Future<void> _openPaymentDialog(DocumentRequest request) async {
    if (request.isPaid) {
      _showMessage('This request has already been paid.');
      return;
    }

    if (request.isPaymentPending) {
      _showMessage(
        'Your receipt is already submitted and awaiting Registrar verification.',
      );
      return;
    }

    if (!_canSubmitPayment(request)) {
      _showMessage('Payment cannot be submitted for this request.');
      return;
    }

    final referenceController = TextEditingController();
    XFile? receiptFile;
    bool isSubmitting = false;
    String? errorMessage;

    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            Future<void> chooseReceipt() async {
              try {
                final pickedFile = await ImagePicker().pickImage(
                  source: ImageSource.gallery,
                  imageQuality: 85,
                );

                if (pickedFile != null) {
                  setModalState(() {
                    receiptFile = pickedFile;
                    errorMessage = null;
                  });
                }
              } catch (e) {
                setModalState(() {
                  errorMessage = 'Unable to select the receipt image.';
                });
              }
            }

            Future<void> submitReceipt() async {
              if (receiptFile == null) {
                setModalState(() {
                  errorMessage = 'Please select your payment receipt first.';
                });
                return;
              }

              setModalState(() {
                isSubmitting = true;
                errorMessage = null;
              });

              try {
                await _repository.uploadAndSubmitPayment(
                  requestId: request.id,
                  paymentMethod: 'gcash',
                  receiptFile: receiptFile!,
                  paymentReference: referenceController.text.trim().isEmpty
                      ? null
                      : referenceController.text.trim(),
                );

                if (sheetContext.mounted) {
                  Navigator.of(sheetContext).pop(true);
                }
              } catch (e) {
                debugPrint('Receipt submission error: $e');

                if (sheetContext.mounted) {
                  setModalState(() {
                    isSubmitting = false;
                    errorMessage =
                        'Unable to submit receipt. Please try again.';
                  });
                }
              }
            }

            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.90,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    20,
                    20,
                    MediaQuery.of(context).viewInsets.bottom + 20,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Center(
                        child: Container(
                          width: 42,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.grey.shade300,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),

                      Row(
                        children: [
                          const Icon(
                            Icons.account_balance_wallet_rounded,
                            color: _brandGreen,
                            size: 26,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'GCash Payment',
                              style: GoogleFonts.poppins(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: _brandGreenDark,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: isSubmitting
                                ? null
                                : () => Navigator.pop(sheetContext),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),

                      const SizedBox(height: 12),

                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F7F5),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.grey.shade200),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              request.documentName,
                              style: GoogleFonts.poppins(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                                color: _brandGreenDark,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Request: ${request.requestNumber}',
                              style: GoogleFonts.poppins(
                                fontSize: 11,
                                color: Colors.grey.shade600,
                              ),
                            ),
                            const Divider(height: 22),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Total Amount',
                                  style: GoogleFonts.poppins(
                                    fontSize: 13,
                                    color: Colors.grey.shade700,
                                  ),
                                ),
                                Text(
                                  '₱${request.totalAmount.toStringAsFixed(2)}',
                                  style: GoogleFonts.poppins(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                    color: _brandGreen,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 18),

                      Text(
                        '1. Scan the GCash QR code',
                        style: GoogleFonts.poppins(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 10),

                      Center(
                        child: Container(
                          width: 230,
                          height: 230,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.grey.shade300),
                          ),
                          child: Image.asset(
                            'assets/payment/gcash_qr.png',
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) {
                              return Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.qr_code_2_rounded,
                                    size: 60,
                                    color: Colors.grey.shade400,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'GCash QR image not found.',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.poppins(
                                      fontSize: 11,
                                      color: Colors.red,
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),

                      const SizedBox(height: 10),

                      Center(
                        child: Text(
                          'Pay the exact amount shown above.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.poppins(
                            fontSize: 11,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ),

                      const SizedBox(height: 22),

                      Text(
                        '2. Enter your GCash reference number',
                        style: GoogleFonts.poppins(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 8),

                      TextField(
                        controller: referenceController,
                        enabled: !isSubmitting,
                        style: GoogleFonts.poppins(fontSize: 13),
                        decoration: InputDecoration(
                          hintText: 'Enter reference number (optional)',
                          hintStyle: GoogleFonts.poppins(
                            fontSize: 11,
                            color: Colors.grey.shade400,
                          ),
                          prefixIcon: const Icon(
                            Icons.numbers_rounded,
                            color: _brandGreen,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),

                      const SizedBox(height: 20),

                      Text(
                        '3. Upload your payment receipt',
                        style: GoogleFonts.poppins(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 8),

                      InkWell(
                        onTap: isSubmitting ? null : chooseReceipt,
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF7FAF8),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: receiptFile == null
                                  ? Colors.grey.shade300
                                  : _brandGreen,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                receiptFile == null
                                    ? Icons.cloud_upload_outlined
                                    : Icons.image_rounded,
                                color: _brandGreen,
                                size: 28,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  receiptFile?.name ??
                                      'Tap to select receipt image',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.poppins(
                                    fontSize: 12,
                                    color: Colors.grey.shade700,
                                  ),
                                ),
                              ),
                              const Icon(
                                Icons.attach_file_rounded,
                                color: _brandGreen,
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 8),

                      Text(
                        'Accepted formats: JPG, PNG, WEBP. Maximum size: 5 MB.',
                        style: GoogleFonts.poppins(
                          fontSize: 10,
                          color: Colors.grey.shade500,
                        ),
                      ),

                      if (errorMessage != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          errorMessage!,
                          style: GoogleFonts.poppins(
                            color: Colors.red,
                            fontSize: 11,
                          ),
                        ),
                      ],

                      const SizedBox(height: 20),

                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton.icon(
                          onPressed: isSubmitting ? null : submitReceipt,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _brandGreen,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(13),
                            ),
                          ),
                          icon: isSubmitting
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.upload_file_rounded),
                          label: Text(
                            isSubmitting
                                ? 'Submitting Receipt...'
                                : 'Submit Payment Receipt',
                            style: GoogleFonts.poppins(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 12),

                      Center(
                        child: Text(
                          'Your payment will be marked as paid only after '
                          'the Registrar verifies your receipt.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.poppins(
                            fontSize: 10,
                            color: Colors.grey.shade600,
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
      },
    );

    referenceController.dispose();

    if (result == true && mounted) {
      await _loadData();

      if (mounted) {
        _showMessage(
          'Receipt submitted successfully. Awaiting Registrar verification.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(
          'Payments',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(AppRoutes.studentDashboard);
            }
          },
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            onPressed: _loadData,
          ),
        ],
      ),
      drawer: const AppDrawer(),
      body: BlurredBackground(
        child: SafeArea(
          child: _isLoading
              ? const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                )
              : _requests.isEmpty
              ? Center(
                  child: Text(
                    'No payment records found.',
                    style: GoogleFonts.poppins(color: Colors.white),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadData,
                  child: ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _requests.length,
                    itemBuilder: (context, index) {
                      final request = _requests[index];
                      final isPaid = request.isPaid;
                      final isPending = request.isPaymentPending;
                      final statusColor = _paymentStatusColor(
                        request.paymentStatus,
                      );

                      return Card(
                        elevation: 8,
                        color: Colors.white.withValues(alpha: 0.94),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        margin: const EdgeInsets.only(bottom: 14),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: statusColor.withValues(
                                        alpha: 0.12,
                                      ),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      isPaid
                                          ? Icons.verified_rounded
                                          : isPending
                                          ? Icons.hourglass_top_rounded
                                          : Icons.receipt_long_rounded,
                                      color: statusColor,
                                      size: 26,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          request.documentName,
                                          style: GoogleFonts.poppins(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                          ),
                                        ),
                                        Text(
                                          'Ref: ${request.requestNumber}',
                                          style: GoogleFonts.poppins(
                                            color: Colors.grey.shade600,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    '₱${request.totalAmount.toStringAsFixed(2)}',
                                    style: GoogleFonts.poppins(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: _brandGreenDark,
                                    ),
                                  ),
                                ],
                              ),

                              const SizedBox(height: 14),

                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                  horizontal: 14,
                                ),
                                decoration: BoxDecoration(
                                  color: statusColor.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      isPaid
                                          ? Icons.check_circle_rounded
                                          : isPending
                                          ? Icons.hourglass_top_rounded
                                          : Icons.info_outline_rounded,
                                      color: statusColor,
                                      size: 19,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        request.paymentStatus,
                                        style: GoogleFonts.poppins(
                                          color: statusColor,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              if (_canSubmitPayment(request)) ...[
                                const SizedBox(height: 12),
                                SizedBox(
                                  width: double.infinity,
                                  height: 46,
                                  child: ElevatedButton.icon(
                                    onPressed: () =>
                                        _openPaymentDialog(request),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: _brandGreen,
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(11),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.account_balance_wallet_rounded,
                                      size: 19,
                                    ),
                                    label: Text(
                                      request.paymentStatus.toLowerCase() ==
                                              'rejected'
                                          ? 'Resubmit Payment'
                                          : 'Pay with GCash',
                                      style: GoogleFonts.poppins(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ),
                              ],

                              if (isPending) ...[
                                const SizedBox(height: 10),
                                Text(
                                  'Your receipt has been submitted. '
                                  'Please wait for the Registrar to verify it.',
                                  style: GoogleFonts.poppins(
                                    fontSize: 11,
                                    color: Colors.orange.shade800,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
        ),
      ),
    );
  }
}
