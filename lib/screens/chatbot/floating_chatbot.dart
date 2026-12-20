import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:markdown/markdown.dart' as md;

import '../../providers/auth_provider.dart';
import '../../models/document_request.dart';
import '../../models/student_model.dart';
import '../../repositories/document_request_repository.dart';
import '../../routes/app_routes.dart';
import '../../services/chat_assistant.dart';
import '../../services/chatbot_service.dart';
import '../../widgets/payment_dialog.dart';

class FloatingChatbot extends StatefulWidget {
  const FloatingChatbot({super.key});

  @override
  State<FloatingChatbot> createState() => _FloatingChatbotState();
}

class _FloatingChatbotState extends State<FloatingChatbot>
    with SingleTickerProviderStateMixin {
  final SupabaseClient _supabase = Supabase.instance.client;
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<_ChatMessage> _messages = [];

  final DocumentRequestRepository _requestRepository =
      DocumentRequestRepository();

  /// Answers document, fee, payment and tracking questions from the
  /// student's records. Null until those records are loaded.
  ChatAssistant? _assistant;

  List<Map<String, dynamic>> _conversations = [];

  String? _conversationId;

  bool _isLoading = false;
  bool _isHistoryLoading = false;
  bool _isSidebarVisible = true;

  // On narrow screens the history slides in from the left over the chat.
  bool _isHistoryDrawerOpen = false;

  // The chat window is wide enough to keep the history beside the chat.
  static const double _inlineSidebarMinWidth = 720;

  // Chatbot-only theme setting.
  bool _isDarkMode = false;

  late AnimationController _animationController;
  late Animation<double> _scaleAnimation;
  late Animation<double> _fadeAnimation;

  static const Color primaryGreen = Color(0xFF1B5E20);
  static const Color lightGreen = Color(0xFF43A047);

  // LIGHT MODE COLORS
  static const Color lightBackground = Color(0xFFF4F6F8);
  static const Color lightSidebar = Color(0xFFEAF0EB);
  static const Color lightMessage = Colors.white;
  static const Color lightInput = Colors.white;
  static const Color lightText = Color(0xFF212121);
  static const Color lightSecondaryText = Color(0xFF757575);

  // DARK MODE COLORS
  static const Color darkBackground = Color(0xFF121212);
  static const Color darkSidebar = Color(0xFF1E1E1E);
  static const Color darkMessage = Color(0xFF252525);
  static const Color darkInput = Color(0xFF2C2C2C);
  static const Color darkText = Color(0xFFECECEC);
  static const Color darkSecondaryText = Color(0xFFB0B0B0);

  // Dynamic chatbot colors.
  Color get _backgroundColor => _isDarkMode ? darkBackground : lightBackground;

  Color get _sidebarColor => _isDarkMode ? darkSidebar : lightSidebar;

  Color get _messageColor => _isDarkMode ? darkMessage : lightMessage;

  Color get _inputColor => _isDarkMode ? darkInput : lightInput;

  Color get _textColor => _isDarkMode ? darkText : lightText;

  Color get _secondaryTextColor =>
      _isDarkMode ? darkSecondaryText : lightSecondaryText;

  String? get _userId => _supabase.auth.currentUser?.id;

  @override
  void initState() {
    super.initState();

    _showWelcomeMessage();
    _loadConversations();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAssistant());

    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );

    _scaleAnimation = Tween<double>(begin: 0.9, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOutCubic),
    );

    _fadeAnimation = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOut),
    );

    _animationController.forward();
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    _animationController.dispose();
    super.dispose();
  }

  // ============================================================
  // THEME TOGGLE
  // ============================================================

  void _toggleChatbotTheme() {
    setState(() {
      _isDarkMode = !_isDarkMode;
    });
  }

  // ============================================================
  // WELCOME MESSAGE
  // ============================================================

  void _showWelcomeMessage() {
    _messages.clear();
    _assistant?.startOver();

    final welcome = _assistant?.welcome();

    _messages.add(
      welcome == null
          ? const _ChatMessage.bot(
              'Hello! I\'m SmartSchool Assistant. How can I help you today?',
            )
          : _ChatMessage.fromReply(welcome),
    );
  }

  // ============================================================
  // STUDENT RECORDS FOR THE ASSISTANT
  // ============================================================

  Future<void> _loadAssistant() async {
    if (!mounted) return;
    final auth = context.read<AuthProvider>();

    try {
      if (auth.studentStatus == null) await auth.refreshStudentStatus();

      final types = await _requestRepository.getDocumentTypes();
      final email = auth.profile?.email;
      final requests = email == null
          ? <DocumentRequest>[]
          : await _requestRepository.getStudentRequests(email);

      if (!mounted) return;

      setState(() {
        _assistant = ChatAssistant(
          student: ChatStudent.fromStatus(
            auth.studentStatus,
            auth.profile?.fullName ?? '',
          ),
          types: types,
          requests: requests,
        );

        // Swap the plain greeting for the personal one if the student
        // has not started chatting yet.
        if (_conversationId == null &&
            _messages.length == 1 &&
            !_messages.first.isUser) {
          _showWelcomeMessage();
        }
      });
    } catch (e) {
      // The chat still works; questions go to the AI only.
      debugPrint('Chat assistant load error: $e');
    }
  }

  Future<void> _refreshRequests() async {
    final assistant = _assistant;
    final email = context.read<AuthProvider>().profile?.email;
    if (assistant == null || email == null) return;

    try {
      assistant.requests = await _requestRepository.getStudentRequests(email);
    } catch (e) {
      debugPrint('Chat requests refresh error: $e');
    }
  }

  // ============================================================
  // LOAD CONVERSATION HISTORY
  // ============================================================

  Future<void> _loadConversations() async {
    final userId = _userId;

    if (userId == null) return;

    setState(() {
      _isHistoryLoading = true;
    });

    try {
      final response = await _supabase
          .from('chat_conversations')
          .select()
          .eq('user_id', userId)
          .order('updated_at', ascending: false);

      if (!mounted) return;

      setState(() {
        _conversations = List<Map<String, dynamic>>.from(response);
        _isHistoryLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _isHistoryLoading = false;
      });

      debugPrint('Load conversation history error: $e');
    }
  }

  // ============================================================
  // CREATE NEW CONVERSATION
  // ============================================================

  Future<void> _createNewChat() async {
    if (_isLoading) return;

    setState(() {
      _conversationId = null;
      _showWelcomeMessage();
      _messageController.clear();
      _isHistoryDrawerOpen = false;
    });

    _scrollToBottom();
  }

  // ============================================================
  // CREATE CONVERSATION IN SUPABASE
  // ============================================================

  Future<String> _createConversation(String firstMessage) async {
    final userId = _userId;

    if (userId == null) {
      throw Exception('You must be logged in to save conversations.');
    }

    final title = _generateTitle(firstMessage);

    final response = await _supabase
        .from('chat_conversations')
        .insert({'user_id': userId, 'title': title})
        .select()
        .single();

    final id = response['id'] as String;

    if (mounted) {
      setState(() {
        _conversationId = id;
        _conversations.insert(0, response);
      });
    }

    return id;
  }

  // ============================================================
  // GENERATE CONVERSATION TITLE
  // ============================================================

  String _generateTitle(String message) {
    final cleanMessage = message.replaceAll('\n', ' ').trim();

    if (cleanMessage.length <= 35) {
      return cleanMessage;
    }

    return '${cleanMessage.substring(0, 35)}...';
  }

  // ============================================================
  // SAVE MESSAGE
  // ============================================================

  Future<void> _saveMessage(
    String conversationId,
    String role,
    String content,
  ) async {
    await _supabase.from('chat_messages').insert({
      'conversation_id': conversationId,
      'role': role,
      'content': content,
    });

    await _supabase
        .from('chat_conversations')
        .update({'updated_at': DateTime.now().toUtc().toIso8601String()})
        .eq('id', conversationId);

    if (mounted) {
      await _loadConversations();
    }
  }

  // ============================================================
  // LOAD SELECTED CONVERSATION
  // ============================================================

  Future<void> _openConversation(String id) async {
    if (_isLoading) return;

    setState(() {
      _isHistoryLoading = true;
      _isHistoryDrawerOpen = false;
    });

    try {
      final response = await _supabase
          .from('chat_messages')
          .select()
          .eq('conversation_id', id)
          .order('created_at', ascending: true);

      if (!mounted) return;

      final loadedMessages = <_ChatMessage>[];

      for (final item in response) {
        loadedMessages.add(
          _ChatMessage(
            role: item['role'] as String,
            content: item['content'] as String,
          ),
        );
      }

      setState(() {
        _conversationId = id;
        _assistant?.startOver();

        _messages
          ..clear()
          ..addAll(loadedMessages);

        if (_messages.isEmpty) {
          _showWelcomeMessage();
        }

        _isHistoryLoading = false;
      });

      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _isHistoryLoading = false;
      });

      _showSnackBar('Unable to load this conversation.');
      debugPrint('Open conversation error: $e');
    }
  }

  // ============================================================
  // DELETE CONVERSATION
  // ============================================================

  Future<void> _deleteConversation(String id) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: _messageColor,
          title: Text(
            'Delete conversation?',
            style: GoogleFonts.poppins(
              fontWeight: FontWeight.w600,
              color: _textColor,
            ),
          ),
          content: Text(
            'This conversation and its messages will be permanently deleted.',
            style: GoogleFonts.poppins(
              fontSize: 13,
              color: _secondaryTextColor,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(
                'Cancel',
                style: TextStyle(color: _secondaryTextColor),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Delete', style: TextStyle(color: Colors.red)),
            ),
          ],
        );
      },
    );

    if (confirm != true) return;

    try {
      await _supabase.from('chat_conversations').delete().eq('id', id);

      if (!mounted) return;

      if (_conversationId == id) {
        setState(() {
          _conversationId = null;
          _showWelcomeMessage();
        });
      }

      await _loadConversations();

      _showSnackBar('Conversation deleted.');
    } catch (e) {
      _showSnackBar('Unable to delete conversation.');
      debugPrint('Delete conversation error: $e');
    }
  }

  // ============================================================
  // SEND MESSAGE
  // ============================================================

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();

    if (text.isEmpty || _isLoading) return;

    _messageController.clear();

    final assistant = _assistant;

    await _runTurn(
      text,
      () async => assistant == null
          ? ChatOutcome(null, effect: ChatEffect.askAi, question: text)
          : assistant.reply(text),
    );
  }

  Future<void> _onChipTap(ChatChip chip) async {
    final assistant = _assistant;

    if (_isLoading || assistant == null) return;

    await _runTurn(chip.label, () async => assistant.act(chip.action));
  }

  /// Shows the student's message, works out the answer and shows it.
  Future<void> _runTurn(
    String userText,
    Future<ChatOutcome> Function() decide,
  ) async {
    if (_userId == null) {
      _showSnackBar('Please log in to use chat history.');
      return;
    }

    setState(() {
      _messages.add(_ChatMessage.user(userText));
      _isLoading = true;
    });

    _scrollToBottom();

    try {
      final conversationId =
          _conversationId ?? await _createConversation(userText);

      // Save student message.
      await _saveMessage(conversationId, 'user', userText);

      final reply = await _carryOut(await decide());

      if (!mounted) return;

      // Save assistant response.
      if (reply != null) {
        await _saveMessage(conversationId, 'assistant', reply.content);
      }

      if (!mounted) return;

      setState(() {
        if (reply != null) _messages.add(reply);
        _isLoading = false;
      });

      _scrollToBottom();
    } catch (e) {
      debugPrint('Chatbot error: $e');

      if (!mounted) return;

      setState(() {
        _messages.add(
          const _ChatMessage.bot(
            'Sorry, I encountered an error. Please try again.',
          ),
        );

        _isLoading = false;
      });

      _scrollToBottom();
    }
  }

  /// Does what the assistant decided and returns the message to show.
  Future<_ChatMessage?> _carryOut(ChatOutcome outcome) async {
    final assistant = _assistant;

    switch (outcome.effect) {
      case ChatEffect.none:
        final reply = outcome.reply;
        return reply == null ? null : _ChatMessage.fromReply(reply);

      case ChatEffect.askAi:
        final answer = await ChatbotService().generateResponse(
          outcome.question ?? '',
          _studentForAi(),
          context: assistant?.aiContext(),
          // Everything before the message being answered.
          history: [
            for (final m in _messages.take(_messages.length - 1))
              (fromStudent: m.isUser, text: m.content),
          ],
        );
        return _ChatMessage.bot(
          answer,
          chips: assistant?.afterAiChips ?? const [],
        );

      case ChatEffect.submitRequest:
        return _ChatMessage.fromReply(
          await _submitDraft(assistant!, outcome.draft!),
        );

      case ChatEffect.pay:
        return _ChatMessage.fromReply(
          await _payFor(assistant!, outcome.requestId!),
        );

      case ChatEffect.openRequests:
        _openMyRequests();
        return null;
    }
  }

  Student? _studentForAi() {
    final verified = context.read<AuthProvider>().verifiedStudent;

    if (verified == null) return null;

    return Student(
      id: verified['id'] as String? ?? '',
      studentId: verified['student_id'] as String? ?? '',
      fullName: verified['full_name'] as String? ?? '',
      course: verified['course'] as String? ?? '',
      yearLevel: verified['year_level'] as String? ?? '',
      semester: verified['semester'] as String? ?? '1st Semester',
      schoolYear: verified['school_year'] as String? ?? '2026-2027',
      status: verified['status'] as String? ?? 'Enrolled',
      email: verified['email'] as String?,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
  }

  /// Files the request the student confirmed in the chat. The database
  /// sets the price, status and request number itself.
  Future<BotReply> _submitDraft(
    ChatAssistant assistant,
    RequestDraft draft,
  ) async {
    final profile = context.read<AuthProvider>().profile;

    if (profile == null) {
      return assistant.submitFailed('Please log in again.');
    }

    final type = draft.type;
    final now = DateTime.now();

    try {
      final saved = await _requestRepository.createRequest(
        DocumentRequest(
          id: '',
          requestNumber: DocumentRequestRepository.generateRequestNumber(),
          studentId: profile.studentId,
          studentName: profile.fullName,
          studentEmail: profile.email,
          documentTypeId: type.id,
          documentName: type.name,
          quantity: draft.copies,
          unitPrice: type.basePrice,
          totalAmount: draft.total,
          purpose: draft.purpose,
          status: 'Pending',
          paymentStatus: 'Unpaid',
          createdAt: now,
          updatedAt: now,
        ),
      );

      return assistant.submitted(saved, type);
    } on PostgrestException catch (e) {
      return assistant.submitFailed(e.message);
    } catch (e) {
      debugPrint('Chat request error: $e');
      return assistant.submitFailed(
        'Could not save your request. Please try again.',
      );
    }
  }

  /// Opens the usual payment window for one of the student's requests.
  Future<BotReply> _payFor(ChatAssistant assistant, String requestId) async {
    final request = await _requestRepository.getRequestById(requestId);

    if (!mounted) return assistant.payDone(sent: false);

    if (request == null || !ChatAssistant.needsPayment(request)) {
      await _refreshRequests();
      return BotReply(
        lines: const ['This request has no payment due right now.'],
        chips: assistant.menuChips,
      );
    }

    final sent = await PaymentDialog.show(context: context, request: request);

    await _refreshRequests();

    return assistant.payDone(sent: sent == true);
  }

  void _openMyRequests() {
    final router = GoRouter.of(context);

    Navigator.of(context).pop();
    router.go(AppRoutes.requestStatus);
  }

  // ============================================================
  // SCROLL TO BOTTOM
  // ============================================================

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;

      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    });
  }

  // ============================================================
  // SNACKBAR
  // ============================================================

  void _showSnackBar(String message) {
    if (!mounted) return;

    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(message, style: GoogleFonts.poppins(fontSize: 12)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ============================================================
  // MARKDOWN STYLE
  // ============================================================

  MarkdownStyleSheet _buildMarkdownStyle() {
    final textColor = _textColor;
    final secondaryTextColor = _secondaryTextColor;

    final codeBackground = _isDarkMode
        ? const Color(0xFF303030)
        : const Color(0xFFE8F5E9);

    return MarkdownStyleSheet(
      p: GoogleFonts.poppins(fontSize: 14, color: textColor, height: 1.6),
      h1: GoogleFonts.poppins(
        fontSize: 21,
        fontWeight: FontWeight.w700,
        color: _isDarkMode ? const Color(0xFF81C784) : primaryGreen,
      ),
      h2: GoogleFonts.poppins(
        fontSize: 19,
        fontWeight: FontWeight.w700,
        color: _isDarkMode ? const Color(0xFF81C784) : primaryGreen,
      ),
      h3: GoogleFonts.poppins(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: _isDarkMode ? const Color(0xFF81C784) : primaryGreen,
      ),
      strong: GoogleFonts.poppins(
        fontWeight: FontWeight.w700,
        color: textColor,
      ),
      em: GoogleFonts.poppins(fontStyle: FontStyle.italic, color: textColor),
      listBullet: GoogleFonts.poppins(fontSize: 14, color: textColor),
      blockquote: GoogleFonts.poppins(fontSize: 14, color: secondaryTextColor),
      code: GoogleFonts.robotoMono(
        fontSize: 12,
        color: _isDarkMode ? const Color(0xFFB9E7BC) : primaryGreen,
        backgroundColor: codeBackground,
      ),
      codeblockDecoration: BoxDecoration(
        color: codeBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      tableHead: GoogleFonts.poppins(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: Colors.white,
      ),
      tableBody: GoogleFonts.poppins(fontSize: 12, color: textColor),
      tableBorder: TableBorder.all(
        color: _isDarkMode ? Colors.grey.shade700 : Colors.grey.shade300,
        width: 0.7,
      ),
      tableCellsPadding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 8,
      ),
    );
  }

  // ============================================================
  // MESSAGE CONTENT
  // ============================================================

  Widget _buildMessageContent(String content, bool isUser) {
    if (isUser) {
      return Text(
        content,
        style: GoogleFonts.poppins(
          color: Colors.white,
          fontSize: 14,
          height: 1.5,
        ),
      );
    }

    return MarkdownBody(
      data: content,
      selectable: true,
      extensionSet: md.ExtensionSet.gitHubFlavored,
      styleSheet: _buildMarkdownStyle(),
    );
  }

  // ============================================================
  // QUICK-REPLY BUTTONS AND STUDENT STRIP
  // ============================================================

  Color get _accentColor =>
      _isDarkMode ? const Color(0xFF81C784) : primaryGreen;

  Widget _buildChip(ChatChip chip) {
    return ActionChip(
      label: Text(
        chip.label,
        style: GoogleFonts.poppins(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: _accentColor,
        ),
      ),
      backgroundColor: _messageColor,
      side: BorderSide(color: _accentColor.withValues(alpha: 0.45)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      onPressed: () => _onChipTap(chip),
    );
  }

  Widget _buildStudentStrip(ChatStudent student) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      color: _isDarkMode ? const Color(0xFF1E2A1F) : const Color(0xFFE8F5E9),
      child: Row(
        children: [
          Icon(Icons.verified_user_rounded, size: 15, color: _accentColor),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Chatting as ${student.fullName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(fontSize: 11.5, color: _textColor),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: _accentColor.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              student.typeLabel,
              style: GoogleFonts.poppins(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: _accentColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // HISTORY SIDEBAR
  // ============================================================

  Widget _buildHistorySidebar({double width = 230}) {
    return Container(
      width: width,
      color: _sidebarColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _isLoading ? null : _createNewChat,
                icon: const Icon(Icons.add, size: 18),
                label: Text(
                  'New Chat',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryGreen,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
            child: Text(
              'CHAT HISTORY',
              style: GoogleFonts.poppins(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: _secondaryTextColor,
                letterSpacing: 1,
              ),
            ),
          ),

          Expanded(
            child: _isHistoryLoading && _conversations.isEmpty
                ? const Center(
                    child: CircularProgressIndicator(
                      color: primaryGreen,
                      strokeWidth: 2,
                    ),
                  )
                : _conversations.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'No conversations yet.\nStart a new chat!',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(
                          fontSize: 11,
                          color: _secondaryTextColor,
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    itemCount: _conversations.length,
                    itemBuilder: (context, index) {
                      final conversation = _conversations[index];

                      final id = conversation['id'] as String;
                      final title =
                          conversation['title'] as String? ?? 'New Chat';

                      final isSelected = _conversationId == id;

                      return Container(
                        margin: const EdgeInsets.only(bottom: 5),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? (_isDarkMode
                                    ? const Color(0xFF353535)
                                    : Colors.white)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => _openConversation(id),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.chat_bubble_outline,
                                        size: 15,
                                        color: isSelected
                                            ? (_isDarkMode
                                                  ? const Color(0xFF81C784)
                                                  : primaryGreen)
                                            : _secondaryTextColor,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.poppins(
                                            fontSize: 11,
                                            fontWeight: isSelected
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                            color: _textColor,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            PopupMenuButton<String>(
                              color: _messageColor,
                              padding: EdgeInsets.zero,
                              icon: Icon(
                                Icons.more_horiz,
                                size: 18,
                                color: _secondaryTextColor,
                              ),
                              onSelected: (value) {
                                if (value == 'delete') {
                                  _deleteConversation(id);
                                }
                              },
                              itemBuilder: (context) => [
                                const PopupMenuItem(
                                  value: 'delete',
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.delete_outline,
                                        color: Colors.red,
                                        size: 18,
                                      ),
                                      SizedBox(width: 8),
                                      Text('Delete'),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // MAIN INTERFACE
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);

    final availableHeight =
        mediaQuery.size.height - mediaQuery.viewInsets.bottom;

    // The dialog leaves 16 px on each side of the screen.
    final chatWidth = mediaQuery.size.width - 32;
    final isWide = chatWidth >= _inlineSidebarMinWidth;
    final showSidebar = isWide && _isSidebarVisible;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: ScaleTransition(
        scale: _scaleAnimation,
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: Container(
            width: double.infinity,
            height: availableHeight * 0.85,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: _backgroundColor,
              borderRadius: BorderRadius.circular(28),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.2),
                  blurRadius: 30,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              children: [
                // ==================================================
                // HEADER
                // ==================================================
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF1B5E20), Color(0xFF2E7D32)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Row(
                    children: [
                      // CHAT HISTORY SIDEBAR BUTTON
                      IconButton(
                        tooltip: 'Chat history',
                        onPressed: () {
                          setState(() {
                            if (isWide) {
                              _isSidebarVisible = !_isSidebarVisible;
                            } else {
                              _isHistoryDrawerOpen = !_isHistoryDrawerOpen;
                            }
                          });
                        },
                        icon: const Icon(
                          Icons.view_sidebar_rounded,
                          color: Colors.white,
                          size: 25,
                        ),
                      ),

                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.2),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.smart_toy_rounded,
                          color: Colors.white,
                          size: 23,
                        ),
                      ),

                      const SizedBox(width: 10),

                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'SmartSchool AI',
                              style: GoogleFonts.poppins(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontSize: 15,
                              ),
                            ),
                            Row(
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: const BoxDecoration(
                                    color: Colors.greenAccent,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  'Online',
                                  style: GoogleFonts.poppins(
                                    color: Colors.white70,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      // LIGHT / DARK MODE TOGGLE
                      IconButton(
                        tooltip: _isDarkMode
                            ? 'Switch to Light Mode'
                            : 'Switch to Dark Mode',
                        onPressed: _toggleChatbotTheme,
                        icon: Icon(
                          _isDarkMode
                              ? Icons.light_mode_rounded
                              : Icons.dark_mode_rounded,
                          color: Colors.white,
                          size: 23,
                        ),
                      ),

                      // CLOSE CHATBOT
                      IconButton(
                        tooltip: 'Close chatbot',
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white,
                        ),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),

                if (_assistant?.student.category != null)
                  _buildStudentStrip(_assistant!.student),

                // ==================================================
                // CHAT BODY AND SIDEBAR
                // ==================================================
                Expanded(
                  child: Stack(
                    children: [
                      Row(
                        children: [
                          if (showSidebar) _buildHistorySidebar(),

                          Expanded(
                            child: Column(
                              children: [
                                // MESSAGES
                                Expanded(
                                  child: _isHistoryLoading && _messages.isEmpty
                                      ? const Center(
                                          child: CircularProgressIndicator(
                                            color: primaryGreen,
                                          ),
                                        )
                                      : ListView.builder(
                                          controller: _scrollController,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 20,
                                          ),
                                          itemCount: _messages.length,
                                          itemBuilder: (context, index) {
                                            final msg = _messages[index];
                                            final isUser = msg.isUser;
                                            final showChips =
                                                !isUser &&
                                                !_isLoading &&
                                                msg.chips.isNotEmpty &&
                                                index == _messages.length - 1;

                                            final bubble = Align(
                                              alignment: isUser
                                                  ? Alignment.centerRight
                                                  : Alignment.centerLeft,
                                              child: Container(
                                                margin: EdgeInsets.only(
                                                  bottom: showChips ? 8 : 16,
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 16,
                                                      vertical: 14,
                                                    ),
                                                constraints: BoxConstraints(
                                                  maxWidth:
                                                      MediaQuery.of(
                                                        context,
                                                      ).size.width *
                                                      0.65,
                                                ),
                                                decoration: BoxDecoration(
                                                  gradient: isUser
                                                      ? const LinearGradient(
                                                          colors: [
                                                            lightGreen,
                                                            primaryGreen,
                                                          ],
                                                        )
                                                      : null,
                                                  color: isUser
                                                      ? null
                                                      : _messageColor,
                                                  border: switch (msg.tone) {
                                                    ChatTone.warn => Border.all(
                                                      color: const Color(
                                                        0xFFF9A825,
                                                      ),
                                                      width: 1.3,
                                                    ),
                                                    ChatTone.ok => Border.all(
                                                      color: lightGreen,
                                                      width: 1.3,
                                                    ),
                                                    ChatTone.normal => null,
                                                  },
                                                  borderRadius: BorderRadius.only(
                                                    topLeft:
                                                        const Radius.circular(
                                                          20,
                                                        ),
                                                    topRight:
                                                        const Radius.circular(
                                                          20,
                                                        ),
                                                    bottomLeft: isUser
                                                        ? const Radius.circular(
                                                            20,
                                                          )
                                                        : const Radius.circular(
                                                            4,
                                                          ),
                                                    bottomRight: isUser
                                                        ? const Radius.circular(
                                                            4,
                                                          )
                                                        : const Radius.circular(
                                                            20,
                                                          ),
                                                  ),
                                                  boxShadow: [
                                                    if (!isUser)
                                                      BoxShadow(
                                                        color: Colors.black
                                                            .withOpacity(
                                                              _isDarkMode
                                                                  ? 0.15
                                                                  : 0.05,
                                                            ),
                                                        blurRadius: 10,
                                                        offset: const Offset(
                                                          0,
                                                          4,
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                                child: _buildMessageContent(
                                                  msg.content,
                                                  isUser,
                                                ),
                                              ),
                                            );

                                            if (!showChips) return bubble;

                                            return Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                bubble,
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        bottom: 16,
                                                      ),
                                                  child: Wrap(
                                                    spacing: 8,
                                                    runSpacing: 8,
                                                    children: [
                                                      for (final chip
                                                          in msg.chips)
                                                        _buildChip(chip),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            );
                                          },
                                        ),
                                ),

                                // TYPING INDICATOR
                                if (_isLoading)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 12),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const SizedBox(
                                          width: 12,
                                          height: 12,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: primaryGreen,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          'Assistant is typing...',
                                          style: GoogleFonts.poppins(
                                            fontSize: 11,
                                            color: _secondaryTextColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),

                                // ==================================================
                                // MESSAGE INPUT
                                // ==================================================
                                Container(
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    8,
                                    14,
                                    14,
                                  ),
                                  color: _backgroundColor,
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: _inputColor,
                                            borderRadius: BorderRadius.circular(
                                              30,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black.withOpacity(
                                                  _isDarkMode ? 0.15 : 0.05,
                                                ),
                                                blurRadius: 10,
                                                offset: const Offset(0, 4),
                                              ),
                                            ],
                                          ),
                                          child: TextField(
                                            controller: _messageController,
                                            enabled: !_isLoading,
                                            style: GoogleFonts.poppins(
                                              fontSize: 13,
                                              color: _textColor,
                                            ),
                                            cursorColor: _isDarkMode
                                                ? const Color(0xFF81C784)
                                                : primaryGreen,
                                            decoration: InputDecoration(
                                              // The app theme fills inputs with
                                              // light grey, which hid the light
                                              // dark-mode text. Use the bubble's
                                              // own colour instead.
                                              filled: true,
                                              fillColor: _inputColor,
                                              hintText: 'Ask me anything...',
                                              hintStyle: GoogleFonts.poppins(
                                                color: _secondaryTextColor,
                                                fontSize: 13,
                                              ),
                                              border: InputBorder.none,
                                              enabledBorder: InputBorder.none,
                                              focusedBorder: InputBorder.none,
                                              disabledBorder: InputBorder.none,
                                              contentPadding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 20,
                                                    vertical: 14,
                                                  ),
                                            ),
                                            onSubmitted: (_) => _sendMessage(),
                                          ),
                                        ),
                                      ),

                                      const SizedBox(width: 10),

                                      Container(
                                        decoration: const BoxDecoration(
                                          shape: BoxShape.circle,
                                          gradient: LinearGradient(
                                            colors: [lightGreen, primaryGreen],
                                          ),
                                        ),
                                        child: IconButton(
                                          icon: const Icon(
                                            Icons.send_rounded,
                                            color: Colors.white,
                                            size: 20,
                                          ),
                                          onPressed: _isLoading
                                              ? null
                                              : _sendMessage,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (!isWide) ..._buildHistoryDrawer(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ============================================================
  // HISTORY DRAWER (narrow screens)
  // ============================================================
  // Slides in from the left edge of the chat window, like a side menu,
  // instead of opening as a sheet in the middle of the screen.

  List<Widget> _buildHistoryDrawer() {
    const drawerWidth = 260.0;
    const duration = Duration(milliseconds: 250);

    return [
      // Dim the chat behind the open drawer; tapping it closes the drawer.
      IgnorePointer(
        ignoring: !_isHistoryDrawerOpen,
        child: AnimatedOpacity(
          opacity: _isHistoryDrawerOpen ? 1 : 0,
          duration: duration,
          child: GestureDetector(
            onTap: () => setState(() => _isHistoryDrawerOpen = false),
            child: Container(color: Colors.black.withValues(alpha: 0.35)),
          ),
        ),
      ),
      AnimatedPositioned(
        duration: duration,
        curve: Curves.easeOutCubic,
        top: 0,
        bottom: 0,
        left: _isHistoryDrawerOpen ? 0 : -(drawerWidth + 20),
        width: drawerWidth,
        child: Material(
          elevation: 12,
          color: _sidebarColor,
          child: _buildHistorySidebar(width: drawerWidth),
        ),
      ),
    ];
  }
}

/// One message in the chat. Assistant messages may carry a tone (warning or
/// success) and quick-reply buttons; only the last message shows them.
class _ChatMessage {
  final String role;
  final String content;
  final ChatTone tone;
  final List<ChatChip> chips;

  const _ChatMessage({
    required this.role,
    required this.content,
    this.tone = ChatTone.normal,
    this.chips = const [],
  });

  const _ChatMessage.user(String text) : this(role: 'user', content: text);

  const _ChatMessage.bot(String text, {List<ChatChip> chips = const []})
    : this(role: 'assistant', content: text, chips: chips);

  _ChatMessage.fromReply(BotReply reply)
    : this(
        role: 'assistant',
        content: reply.toMarkdown(),
        tone: reply.tone,
        chips: reply.chips,
      );

  bool get isUser => role == 'user';
}
