import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';

import '../providers/auth_provider.dart';
import '../models/document_request.dart';

import '../screens/auth/login_screen.dart';
import '../screens/auth/forgot_password_screen.dart';
import '../screens/auth/change_password_screen.dart';
import '../screens/auth/alumni_request_screen.dart';
import '../screens/landing/landing_screen.dart';
import '../screens/verify/verify_document_screen.dart';

import '../screens/student/student_dashboard.dart';
import '../screens/student/student_profile.dart';
import '../screens/student/verify_student_id_screen.dart';

import '../screens/registrar/registrar_dashboard.dart';
import '../screens/registrar/student_records_screen.dart';
import '../screens/registrar/document_processing_screen.dart';
import '../screens/registrar/student_detail_screen.dart';
import '../screens/registrar/verify_staff_screen.dart';
import '../screens/registrar/request_detail_screen.dart';
import '../screens/registrar/graduates_screen.dart';
import '../screens/registrar/alumni_requests_screen.dart';
import '../screens/registrar/student_accounts_screen.dart';

import '../screens/admin/admin_dashboard.dart';
import '../screens/admin/user_management_screen.dart';
import '../screens/admin/chatbot_knowledge_screen.dart';
import '../screens/admin/admin_student_requests_screen.dart';
import '../screens/admin/document_management_screen.dart';

import '../screens/chatbot/chatbot_screen.dart';

import '../screens/scanner/scanner_screen.dart';
import '../screens/scanner/scan_preview_screen.dart';
import '../screens/scanner/extracted_data_screen.dart';

import '../screens/requests/document_request_screen.dart';
import '../screens/requests/request_status_screen.dart';

import '../screens/payments/payment_screen.dart';
import '../screens/payments/payment_monitoring_screen.dart';

import '../screens/documents/released_documents_screen.dart';
import '../screens/profile/profile_screen.dart';

class AppRoutes {
  static const String landing = '/';
  static const String login = '/login';
  static const String forgotPassword = '/forgot-password';
  static const String changePassword = '/change-password';
  static const String alumniRequest = '/alumni-request';

  /// Checking a printed e-copy: public, for anyone, signed in or not.
  /// The QR code on an e-copy opens /verify/<code>.
  static const String verifyDocument = '/verify';

  static const String profile = '/profile';

  // STUDENT
  static const String studentDashboard = '/student';
  static const String studentProfile = '/student/profile';
  static const String verifyStudentId = '/student/verify';
  static const String chatbot = '/student/chatbot';
  static const String documentRequest = '/student/request';
  static const String requestStatus = '/student/requests';
  static const String payments = '/student/payments';
  static const String releasedDocs = '/student/released';

  // REGISTRAR
  static const String registrarDashboard = '/registrar';
  static const String studentRecords = '/registrar/records';
  static const String documentProcessing = '/registrar/processing';
  static const String studentDetail = '/registrar/student/detail';
  static const String requestDetail = '/registrar/request/detail';
  static const String verifyStaff = '/staff/verify';
  static const String graduates = '/registrar/graduates';
  static const String alumniRequests = '/registrar/alumni-requests';
  static const String studentAccounts = '/registrar/accounts';

  // SCANNER
  static const String scanner = '/registrar/scanner';
  static const String scannerPreview = '/registrar/scanner/preview';
  static const String scannerExtract = '/registrar/scanner/extract';

  // SHARED STAFF
  static const String paymentMonitoring = '/staff/payment-monitoring';

  // ADMIN
  static const String adminDashboard = '/admin';
  static const String userManagement = '/admin/users';
  static const String chatbotKnowledge = '/admin/knowledge';
  static const String adminStudentRequests = '/admin/student-requests';
  static const String adminDocumentManagement = '/admin/documents';

  static GoRouter router = GoRouter(
    initialLocation: landing,

    redirect: (context, state) {
      final authProvider = context.read<AuthProvider>();

      final isAuthenticated = authProvider.isAuthenticated;
      final role = authProvider.role;
      final path = state.uri.path;

      // Anyone may check a printed e-copy, signed in or not.
      if (path == verifyDocument || path.startsWith('$verifyDocument/')) {
        return null;
      }

      if (isAuthenticated &&
          authProvider.profile == null &&
          authProvider.isLoading) {
        return null;
      }

      // NOT AUTHENTICATED
      if (!isAuthenticated) {
        final publicPaths = [
          landing,
          login,
          forgotPassword,
          changePassword,
          alumniRequest,
        ];

        if (!publicPaths.contains(path)) {
          return login;
        }

        return null;
      }

      // AUTHENTICATED PUBLIC ROUTES
      if (path == landing ||
          path == login ||
          path == alumniRequest ||
          path == forgotPassword) {
        if (authProvider.profile == null) {
          return null;
        }

        return _defaultRouteForRole(role);
      }

      if (path == changePassword) return null;
      if (path == profile) return null;

      // STUDENT VERIFICATION
      if (role == 'student') {
        final isVerified = authProvider.isVerified;

        if (!isVerified && path != verifyStudentId) {
          return verifyStudentId;
        }

        if (isVerified && path == verifyStudentId) {
          return studentDashboard;
        }
      }

      // STAFF VERIFICATION
      if (role == 'registrar' || role == 'admin') {
        final isStaffVerified = authProvider.isStaffVerified;

        if (!isStaffVerified && path != verifyStaff) {
          return verifyStaff;
        }

        if (isStaffVerified && path == verifyStaff) {
          return role == 'admin' ? adminDashboard : registrarDashboard;
        }
      }

      // SCANNER: MOBILE APP ONLY
      // Forms are scanned with the phone camera, so the website has no
      // scanner; old links go to the dashboard.
      if (kIsWeb && path.startsWith(scanner)) {
        return _defaultRouteForRole(role);
      }

      // PAYMENT MONITORING: ADMIN AND REGISTRAR ONLY
      if (path == paymentMonitoring && role != 'admin' && role != 'registrar') {
        return _defaultRouteForRole(role);
      }

      // REGISTRAR ROUTE PROTECTION
      if (path.startsWith('/registrar') &&
          role != 'registrar' &&
          role != 'admin') {
        return _defaultRouteForRole(role);
      }

      // ADMIN-ONLY ROUTE PROTECTION
      if (path.startsWith('/admin') && role != 'admin') {
        return _defaultRouteForRole(role);
      }

      return null;
    },

    routes: [
      // PUBLIC
      GoRoute(
        path: landing,
        name: 'landing',
        builder: (context, state) => const LandingScreen(),
      ),
      GoRoute(
        path: login,
        name: 'login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: forgotPassword,
        name: 'forgotPassword',
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: alumniRequest,
        name: 'alumniRequest',
        builder: (context, state) => const AlumniRequestScreen(),
      ),
      GoRoute(
        path: verifyDocument,
        name: 'verifyDocument',
        builder: (context, state) => const VerifyDocumentScreen(),
        routes: [
          GoRoute(
            path: ':code',
            builder: (context, state) =>
                VerifyDocumentScreen(code: state.pathParameters['code']),
          ),
        ],
      ),
      GoRoute(
        path: changePassword,
        name: 'changePassword',
        // ?mode=change: from Profile (asks for the current password).
        // Otherwise: after a reset code.
        builder: (context, state) => ChangePasswordScreen(
          fromProfile: state.uri.queryParameters['mode'] == 'change',
        ),
      ),
      GoRoute(
        path: profile,
        name: 'profile',
        builder: (context, state) => const ProfileScreen(),
      ),

      // STUDENT
      GoRoute(
        path: verifyStudentId,
        name: 'verifyStudentId',
        builder: (context, state) => const VerifyStudentIdScreen(),
      ),
      GoRoute(
        path: studentDashboard,
        name: 'studentDashboard',
        builder: (context, state) => const StudentDashboard(),
      ),
      GoRoute(
        path: studentProfile,
        name: 'studentProfile',
        builder: (context, state) => const StudentProfileScreen(),
      ),
      GoRoute(
        path: chatbot,
        name: 'chatbot',
        builder: (context, state) => const ChatbotScreen(),
      ),
      GoRoute(
        path: documentRequest,
        name: 'documentRequest',
        builder: (context, state) => const DocumentRequestScreen(),
      ),
      GoRoute(
        path: requestStatus,
        name: 'requestStatus',
        builder: (context, state) => const RequestStatusScreen(),
      ),

      // UPDATED PAYMENT ROUTE
      GoRoute(
        path: payments,
        name: 'payments',
        builder: (context, state) {
          final request = state.extra as DocumentRequest?;

          return PaymentScreen(initialRequest: request);
        },
      ),

      GoRoute(
        path: releasedDocs,
        name: 'releasedDocs',
        builder: (context, state) => const ReleasedDocumentsScreen(),
      ),

      // STAFF VERIFICATION
      GoRoute(
        path: verifyStaff,
        name: 'verifyStaff',
        builder: (context, state) => const VerifyStaffScreen(),
      ),

      // SHARED STAFF PAYMENT MONITORING
      GoRoute(
        path: paymentMonitoring,
        name: 'paymentMonitoring',
        builder: (context, state) => const PaymentMonitoringScreen(),
      ),

      // REGISTRAR
      GoRoute(
        path: registrarDashboard,
        name: 'registrarDashboard',
        builder: (context, state) => const RegistrarDashboard(),
      ),
      GoRoute(
        path: studentRecords,
        name: 'studentRecords',
        builder: (context, state) => const StudentRecordsScreen(),
      ),
      GoRoute(
        path: graduates,
        name: 'graduates',
        builder: (context, state) => const GraduatesScreen(),
      ),
      GoRoute(
        path: alumniRequests,
        name: 'alumniRequests',
        builder: (context, state) => const AlumniRequestsScreen(),
      ),
      GoRoute(
        path: studentAccounts,
        name: 'studentAccounts',
        builder: (context, state) => const StudentAccountsScreen(),
      ),
      GoRoute(
        path: documentProcessing,
        name: 'documentProcessing',
        builder: (context, state) => const DocumentProcessingScreen(),
      ),

      // SCANNER
      GoRoute(
        path: scanner,
        name: 'scanner',
        builder: (context, state) => const ScannerScreen(),
      ),
      GoRoute(
        path: scannerPreview,
        name: 'scannerPreview',
        builder: (context, state) {
          final file = state.extra as XFile?;
          return ScanPreviewScreen(imageFile: file);
        },
      ),
      GoRoute(
        path: scannerExtract,
        name: 'scannerExtract',
        builder: (context, state) {
          final data = state.extra as Map<String, dynamic>?;
          return ExtractedDataScreen(data: data);
        },
      ),

      GoRoute(
        path: studentDetail,
        name: 'studentDetail',
        builder: (context, state) {
          final student = state.extra as Map<String, dynamic>?;

          if (student == null) {
            return const Scaffold(
              body: Center(child: Text('Student not found')),
            );
          }

          return StudentDetailScreen(student: student);
        },
      ),
      GoRoute(
        path: requestDetail,
        name: 'requestDetail',
        builder: (context, state) {
          final request = state.extra as DocumentRequest?;

          if (request == null) {
            return const Scaffold(
              body: Center(child: Text('Request not found')),
            );
          }

          return RequestDetailScreen(request: request);
        },
      ),

      // ADMIN
      GoRoute(
        path: adminDashboard,
        name: 'adminDashboard',
        builder: (context, state) => const AdminDashboard(),
      ),
      GoRoute(
        path: userManagement,
        name: 'userManagement',
        builder: (context, state) => const UserManagementScreen(),
      ),
      GoRoute(
        path: chatbotKnowledge,
        name: 'chatbotKnowledge',
        builder: (context, state) => const ChatbotKnowledgeScreen(),
      ),
      GoRoute(
        path: adminStudentRequests,
        name: 'adminStudentRequests',
        builder: (context, state) => const AdminStudentRequestsScreen(),
      ),
      GoRoute(
        path: adminDocumentManagement,
        name: 'adminDocumentManagement',
        builder: (context, state) => const DocumentManagementScreen(),
      ),
    ],
  );

  static String _defaultRouteForRole(String? role) {
    switch (role) {
      case 'student':
        return studentDashboard;
      case 'registrar':
        return registrarDashboard;
      case 'admin':
        return adminDashboard;
      default:
        return login;
    }
  }
}
