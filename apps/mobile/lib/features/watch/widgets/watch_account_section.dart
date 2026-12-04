import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/clock.dart';
import '../../../core/design/beyondrep_theme.dart';
import '../../../core/design/dialogs.dart';
import '../../../core/design/page_header.dart';
import '../../../core/design/section.dart';
import '../application/watch_status_provider.dart';
import '../application/watch_route_sync.dart';
import '../domain/watch_platform.dart';
import '../domain/watch_status.dart';
import 'watch_time_format.dart';

/// The watch section of Account & sync. Hidden unless the platform reports a
/// paired watch, so people without one see nothing.
class WatchAccountSection extends ConsumerWidget {
  const WatchAccountSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(watchLinkStateProvider);
    final status = state.status;
    if (status is WatchHidden) return const SizedBox.shrink();
    final now = ref.watch(localNowProvider);
    final theme = Theme.of(context);
    final stale = status is WatchStale;
    final lastSynced = switch (status) {
      WatchSynced(:final at) || WatchStale(:final at) => at,
      _ => null,
    };
    final summary = state.sentSummary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(watchName(defaultTargetPlatform)),
        NsListCard(
          icon: Icons.watch_outlined,
          title: switch (status) {
            WatchSynced() => 'Connected',
            WatchNotInstalled() => 'Not installed',
            WatchWaiting() => 'Waiting for the watch',
            WatchStale() => 'Not synced recently',
            WatchUpdateRequired() => 'Update needed on watch',
            PhoneUpdateRequired() => 'Update needed on phone',
            WatchHidden() => '',
          },
          subtitle: 'Status',
        ),
        const SizedBox(height: 8),
        NsListCard(
          icon: Icons.download_done_outlined,
          title: state.device.installed ? 'Installed' : 'Not installed',
          subtitle: 'BeyondRep on watch',
        ),
        const SizedBox(height: 8),
        NsListCard(
          icon: Icons.sync_outlined,
          title: lastSynced == null
              ? 'Not synced yet'
              : watchDayTime(context, lastSynced, now),
          subtitle: 'Last synced',
          trailing: stale
              ? Icon(
                  Icons.error_outline,
                  semanticLabel: 'Not synced recently',
                  color: theme.cautionColor,
                )
              : null,
        ),
        if (summary != null) ...[
          const SizedBox(height: 8),
          NsListCard(
            icon: Icons.upload_outlined,
            title: summary,
            subtitle: 'Sent to watch',
          ),
        ],
        if (defaultTargetPlatform == TargetPlatform.iOS &&
            state.device.paired &&
            state.device.installed) ...[
          const SizedBox(height: 8),
          NsListCard(
            icon: Icons.route_outlined,
            title: switch (ref.watch(routeTransferEnabledProvider)) {
              true => 'Routes on Apple Watch · On',
              false => 'Routes on Apple Watch · Off',
              null => 'Routes on Apple Watch',
            },
            subtitle:
                'Copies finished outdoor routes between this phone and '
                'its Apple Watch. Never sent to BeyondRep servers.',
            onTap: ref.watch(routeTransferEnabledProvider) == null
                ? null
                : () async {
                    final setting = ref.read(
                      routeTransferEnabledProvider.notifier,
                    );
                    if (ref.read(routeTransferEnabledProvider) == true) {
                      await setting.setEnabled(false);
                      return;
                    }
                    final accepted = await showNsConfirm(
                      context,
                      title: 'Copy routes to Apple Watch?',
                      message:
                          'Finished outdoor routes are copied between this '
                          'phone and your paired Apple Watch, so each shows '
                          'your routes. They are not backed up to BeyondRep '
                          'servers. Turning this off keeps copies already '
                          'made.',
                      confirmLabel: 'Turn on',
                    );
                    if (accepted && context.mounted) {
                      await setting.setEnabled(true);
                    }
                  },
          ),
        ],
        const SizedBox(height: 24),
      ],
    );
  }
}
