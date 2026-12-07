import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/design/beyondrep_theme.dart';
import 'core/ids/uuid_factory.dart';
import 'features/account/account_auth_controller.dart';
import 'features/account/account_gate.dart';
import 'features/account/account_local_cleanup.dart';
import 'features/progress/route_map_tiles.dart';
import 'features/watch/application/watch_sync_controller.dart';
import 'features/watch/application/watch_wipe_retrier.dart';
import 'features/watch/data/watch_link.dart';
import 'features/watch/data/watch_status_store.dart';
import 'features/watch/data/watch_wipe_queue.dart';
import 'features/widgets/data/widget_store.dart';

/// Only public client settings are provided at build time. Never accept or
/// embed service_role / secret keys, database passwords or personal tokens.
/// These values are public in a distributed Flutter binary, so database RLS
/// and authenticated server-side authorization remain mandatory.
const _url = String.fromEnvironment('SUPABASE_URL');
const _publishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _AuthBootstrap());
}

bool get _isMobile =>
    defaultTargetPlatform == TargetPlatform.iOS ||
    defaultTargetPlatform == TargetPlatform.android;

class _AuthBootstrap extends StatefulWidget {
  const _AuthBootstrap();

  @override
  State<_AuthBootstrap> createState() => _AuthBootstrapState();
}

class _AuthBootstrapState extends State<_AuthBootstrap> {
  AccountAuthController? _controller;
  WatchWipeRetrier? _wipeRetrier;
  late Future<AccountAuthController> _opening = _initialize();

  Future<AccountAuthController> _initialize() async {
    final uri = Uri.tryParse(_url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        !_publishableKey.startsWith('sb_publishable_')) {
      throw const FormatException(
        'A public Supabase URL and publishable key are required.',
      );
    }
    await Supabase.initialize(
      url: _url,
      publishableKey: _publishableKey,
      authOptions: FlutterAuthClientOptions(
        localStorage: BeyondRepSecureSessionStorage(projectHost: uri.host),
        // Email codes are verified in-app; unexpected auth deep links must
        // never switch the JWT while another account's ObjectBox is open.
        detectSessionInUri: false,
      ),
    );

    final controller = AccountAuthController(
      SupabaseAccountAuthApi(Supabase.instance.client),
      SecureBoundAccountStore(projectHost: uri.host),
      SecureDeletionRecoveryStore(projectHost: uri.host),
      cleanupStore: SecureConfirmedDeletionCleanupStore(projectHost: uri.host),
      localCleaner: NativeAccountDataCleaner(projectHost: uri.host),
      // Routes are erased by the route sync's own sign-out step; the tiles
      // they were drawn on are a plain cache, cleared here.
      clearLocalCaches: clearRouteMapTileCache,
      // The signed-in scope is already gone by then, so this uses the link
      // directly instead of a provider.
      onAccountDeleted: (owner) {
        unawaited(
          announceWatchAccountDeleted(
            link: MethodChannelWatchLink.shared,
            userId: owner,
            ids: SecureUuidFactory(),
            nowUtc: DateTime.now().toUtc(),
            queue: WatchWipeQueue.open(),
          ),
        );
        unawaited(WatchStatusStore.clearStored());
        if (_isMobile) unawaited(MethodChannelWidgetStore.shared.clear());
      },
    );
    await controller.restore();
    _controller = controller;
    if (_isMobile && controller.userId == null) {
      // Signed out at start: a snapshot or tap link left by an earlier
      // session must not open or show anything for the next account.
      final store = MethodChannelWidgetStore.shared;
      unawaited(store.clear());
      unawaited(store.takeLaunchLink());
    }
    if (_isMobile && _wipeRetrier == null) {
      // One per process: a deletion wipe the watch has not confirmed yet is
      // resent until it acks, whichever account is signed in.
      _wipeRetrier = WatchWipeRetrier(
        link: MethodChannelWatchLink.shared,
        queue: WatchWipeQueue.open(),
      )..start();
    }
    return controller;
  }

  @override
  void dispose() {
    _wipeRetrier?.dispose();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<AccountAuthController>(
    future: _opening,
    builder: (context, snapshot) {
      if (snapshot.hasData) {
        return AccountGate(
          controller: snapshot.requireData,
          authenticatedBuilder: (accountId) => BoundAccountWorkoutApp(
            key: ValueKey(accountId),
            accountId: accountId,
            projectHost: Uri.parse(_url).host,
            controller: snapshot.requireData,
          ),
        );
      }
      return MaterialApp(
        title: 'BeyondRep',
        theme: BeyondRepTheme.build(Brightness.light),
        darkTheme: BeyondRepTheme.build(Brightness.dark),
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: snapshot.hasError
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.lock_outline, size: 44),
                          const SizedBox(height: 16),
                          const Text(
                            'BeyondRep authentication is unavailable. '
                            'Check the public build configuration and '
                            'secure storage setup. Workout data is locked.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          // Secure storage reads can fail transiently, e.g.
                          // before the first unlock after a reboot.
                          FilledButton(
                            onPressed: () =>
                                setState(() => _opening = _initialize()),
                            child: const Text('Try again'),
                          ),
                        ],
                      )
                    : const CircularProgressIndicator(),
              ),
            ),
          ),
        ),
      );
    },
  );
}
