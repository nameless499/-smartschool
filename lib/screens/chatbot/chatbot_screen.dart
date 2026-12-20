import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../providers/auth_provider.dart';
import '../../models/student_model.dart';
import '../../services/chatbot_service.dart';
import '../../widgets/app_drawer.dart';
import '../../widgets/blurred_background.dart';
import '../../routes/app_routes.dart';

class ChatbotScreen extends StatefulWidget {
  const ChatbotScreen({super.key});

  @override
  State<ChatbotScreen> createState() => _ChatbotScreenState();
}

class _ChatbotScreenState extends State<ChatbotScreen> {
  final TextEditingController _messageController = TextEditingController();

  final List<Map<String, String>> _messages = [];

  bool _isLoading = false;

  @override
  void initState() {
    super.initState();

    _messages.add({
      'role': 'assistant',
      'content': 'Hello! I\'m SmartSchool Assistant. How can I help you today?',
    });
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();

    if (text.isEmpty || _isLoading) return;

    setState(() {
      _messages.add({'role': 'user', 'content': text});

      _messageController.clear();
      _isLoading = true;
    });

    try {
      final authProvider = context.read<AuthProvider>();
      final verified = authProvider.verifiedStudent;

      Student? student;

      if (verified != null) {
        student = Student(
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

      final chatbotService = ChatbotService();

      final response = await chatbotService.generateResponse(
        text,
        student,
        // Everything before the message being answered.
        history: [
          for (final m in _messages.take(_messages.length - 1))
            (fromStudent: m['role'] == 'user', text: m['content'] ?? ''),
        ],
      );

      if (!mounted) return;

      setState(() {
        _messages.add({'role': 'assistant', 'content': response});

        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _messages.add({
          'role': 'assistant',
          'content': 'Sorry, I encountered an error. Please try again.',
        });

        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,

      appBar: AppBar(
        title: Text(
          'SmartSchool Chatbot',
          style: GoogleFonts.poppins(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => context.go(AppRoutes.studentDashboard),
        ),
      ),

      drawer: const AppDrawer(),

      body: BlurredBackground(
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _messages.length,
                  itemBuilder: (context, index) {
                    final msg = _messages[index];
                    final isUser = msg['role'] == 'user';

                    return Align(
                      alignment: isUser
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.of(context).size.width * 0.75,
                        ),
                        decoration: BoxDecoration(
                          color: isUser
                              ? const Color(0xFF1B5E20)
                              : Colors.white.withOpacity(0.9),
                          borderRadius: BorderRadius.circular(20).copyWith(
                            bottomRight: isUser
                                ? const Radius.circular(4)
                                : const Radius.circular(20),
                            bottomLeft: isUser
                                ? const Radius.circular(20)
                                : const Radius.circular(4),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.1),
                              blurRadius: 4,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Text(
                          msg['content']!,
                          style: GoogleFonts.poppins(
                            color: isUser ? Colors.white : Colors.black87,
                            fontSize: 14,
                            fontWeight: FontWeight.w400,
                            height: 1.6,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              if (_isLoading)
                Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2.5,
                  ),
                ),

              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.9),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(20),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _messageController,
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          color: Colors.black87,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Type your question...',
                          hintStyle: GoogleFonts.poppins(
                            fontSize: 13,
                            color: Colors.grey[600],
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(30),
                            borderSide: BorderSide.none,
                          ),
                          filled: true,
                          fillColor: Colors.grey[100],
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                        onSubmitted: (_) => _sendMessage(),
                      ),
                    ),

                    IconButton(
                      icon: const Icon(Icons.send, color: Color(0xFF1B5E20)),
                      onPressed: _isLoading ? null : _sendMessage,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
