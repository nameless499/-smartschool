import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'config/supabase_config.dart';
import 'routes/app_routes.dart';
import 'services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  debugPrint('STARTUP: Flutter initialized');

  try {
    debugPrint('STARTUP: Initializing Supabase');

    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.anonKey,
    ).timeout(const Duration(seconds: 20));

    debugPrint('STARTUP: Supabase initialized');

    // Initialize notifications separately.
    try {
      await NotificationService().initialize().timeout(
        const Duration(seconds: 10),
      );

      debugPrint('STARTUP: Notifications initialized');
    } catch (e, stackTrace) {
      debugPrint('NOTIFICATION INITIALIZATION ERROR: $e');
      debugPrintStack(stackTrace: stackTrace);
      // Notification failure should not prevent the app from opening.
    }

    // Listen for authentication changes.
    Supabase.instance.client.auth.onAuthStateChange.listen(
      (data) {
        try {
          final session = data.session;

          if (data.event == AuthChangeEvent.passwordRecovery) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              AppRoutes.router.go(AppRoutes.changePassword);
            });
          }

          if (session != null) {
            NotificationService().subscribeToRealtime(session.user.id);
          } else {
            NotificationService().unsubscribe();
          }
        } catch (e, stackTrace) {
          debugPrint('AUTH STATE LISTENER ERROR: $e');
          debugPrintStack(stackTrace: stackTrace);
        }
      },
      onError: (error, stackTrace) {
        debugPrint('AUTH STREAM ERROR: $error');
        debugPrintStack(stackTrace: stackTrace);
      },
    );

    // Restore notification subscription for an existing session.
    final currentSession = Supabase.instance.client.auth.currentSession;

    if (currentSession != null) {
      NotificationService().subscribeToRealtime(currentSession.user.id);
    }

    debugPrint('STARTUP: Launching SmartSchool');

    runApp(const SmartSchoolApp());
  } catch (e, stackTrace) {
    debugPrint('FATAL STARTUP ERROR: $e');
    debugPrintStack(stackTrace: stackTrace);

    runApp(
      StartupErrorApp(
        onRetry: () {
          main();
        },
      ),
    );
  }
}

class StartupErrorApp extends StatelessWidget {
  final VoidCallback onRetry;

  const StartupErrorApp({super.key, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFFF5F8F6),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.cloud_off_rounded,
                  size: 65,
                  color: Colors.redAccent,
                ),
                const SizedBox(height: 20),
                const Text(
                  'Unable to Start SmartSchool',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                const Text(
                  'SmartSchool could not initialize its backend connection. '
                  'Please check your internet connection and try again.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Try Again'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
