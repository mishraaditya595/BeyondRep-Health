import 'package:flutter/widgets.dart';

import '../../core/storage/account_store.dart';
import '../progress/route_map_tiles.dart';
import '../watch/application/watch_route_sync.dart';
import 'account_auth_controller.dart';

/// Removes only a verified, previously bound account's directory after the
/// server has returned the exact success receipt. Never called for timeouts.
class NativeAccountDataCleaner implements LocalAccountDataCleaner {
  const NativeAccountDataCleaner({
    required this.projectHost,
    this.deleteStore = deleteBoundAccountStore,
    this.clearMapTiles = clearRouteMapTileCache,
    this.eraseRoutes = erasePairedRouteAccount,
  });

  final String projectHost;
  final Future<void> Function(String owner, {required String projectHost})
  deleteStore;
  final Future<void> Function() clearMapTiles;
  final Future<void> Function(String owner) eraseRoutes;

  @override
  Future<void> erase(String owner, {bool waitForUnmount = false}) async {
    if (waitForUnmount) {
      // Controller clears userId and notifies AccountGate *before* this call.
      // End of frame lets the old ProviderScope and ObjectBox Store dispose.
      WidgetsBinding.instance.scheduleFrame();
      await WidgetsBinding.instance.endOfFrame;
    }
    await deleteStore(owner, projectHost: projectHost);
    await eraseRoutes(owner);
    try {
      await clearMapTiles();
    } catch (_) {}
  }
}
