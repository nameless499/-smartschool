import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';

/// Runs [onProfileReady] once the signed-in user's profile has loaded, and
/// again if the profile's email changes.
///
/// Right after login, or after a browser refresh, the profile is still
/// loading when a screen opens. A screen that reads `profile?.email` in
/// `initState` then gets null, shows nothing, and never tries again. Use
/// this mixin instead of loading in `initState`.
mixin LoadWhenProfileReady<T extends StatefulWidget> on State<T> {
  String? _loadedForEmail;

  /// Load the screen's data. Called after a frame, so `setState` is safe.
  void onProfileReady();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final auth = Provider.of<AuthProvider>(context);
    if (auth.isLoading) return;

    final email = auth.profile?.email ?? '';
    if (email == _loadedForEmail) return;
    _loadedForEmail = email;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) onProfileReady();
    });
  }
}
