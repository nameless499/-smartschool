import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../screens/notifications/notification_screen.dart';

class NotificationBell extends StatelessWidget {
  const NotificationBell({super.key});

  static const Color _brandGreen = Color(0xFF006633);

  @override
  Widget build(BuildContext context) {
    final user = Supabase.instance.client.auth.currentUser;

    // Keep the AppBar spacing even when no user is logged in.
    if (user == null) {
      return const SizedBox(width: 48);
    }

    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: Supabase.instance.client
          .from('notifications')
          .stream(primaryKey: ['id'])
          .eq('user_id', user.id)
          .order('created_at'),
      builder: (context, snapshot) {
        int unreadCount = 0;

        if (snapshot.hasData) {
          final notifications = snapshot.data!;

          unreadCount = notifications
              .where((notification) => notification['is_read'] == false)
              .length;
        }

        return SizedBox(
          width: 48,
          height: 48,
          child: IconButton(
            tooltip: 'Notifications',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            padding: const EdgeInsets.all(10),
            icon: Badge(
              label: Text(
                unreadCount > 99 ? '99+' : unreadCount.toString(),
                style: const TextStyle(fontSize: 10, color: Colors.white),
              ),
              isLabelVisible: unreadCount > 0,
              backgroundColor: Colors.redAccent,
              child: const Icon(
                Icons.notifications_outlined,
                color: _brandGreen,
                size: 25,
              ),
            ),
            onPressed: () {
              showGeneralDialog(
                context: context,
                barrierDismissible: true,
                barrierLabel: 'Notifications',
                barrierColor: Colors.black.withValues(alpha: 0.4),
                transitionDuration: const Duration(milliseconds: 350),
                pageBuilder: (context, animation, secondaryAnimation) {
                  return const NotificationScreen();
                },
                transitionBuilder:
                    (context, animation, secondaryAnimation, child) {
                      final scaleAnimation = Tween<double>(begin: 0.8, end: 1.0)
                          .animate(
                            CurvedAnimation(
                              parent: animation,
                              curve: Curves.easeOutBack,
                            ),
                          );

                      final fadeAnimation = Tween<double>(begin: 0.0, end: 1.0)
                          .animate(
                            CurvedAnimation(
                              parent: animation,
                              curve: Curves.easeIn,
                            ),
                          );

                      return FadeTransition(
                        opacity: fadeAnimation,
                        child: ScaleTransition(
                          scale: scaleAnimation,
                          alignment: Alignment.topRight,
                          child: child,
                        ),
                      );
                    },
              );
            },
          ),
        );
      },
    );
  }
}
