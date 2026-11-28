import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';

// Import Third Party Packages
import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timeago_flutter/timeago_flutter.dart' as timeago;

// Import App Files
import '../../providers/feed_provider.dart';

@RoutePage()
class NotificationsScreen extends ConsumerWidget {
  static const routeName = 'notifications';

  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifications = ref.watch(notificationsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Notifications'))),
      body: notifications.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (items) {
          if (items.isEmpty) return Center(child: Text(tr('No notifications')));
          return RefreshIndicator(
            onRefresh: () async => ref.refresh(notificationsProvider.future),
            child: ListView.separated(
            padding: const EdgeInsets.only(bottom: 96), /* clear the floating dock */
              itemCount: items.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final n = items[i];
                final seen = n['seen']?.toString() == '1';
                DateTime? time;
                try {
                  time = DateTime.parse(n['time'].toString());
                } catch (_) {}
                return Container(
                  color: seen ? null : const Color(0xFF1877F2).withValues(alpha: 0.08),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundImage: CachedNetworkImageProvider(
                        (n['user_picture'] ?? n['page_picture'] ?? '').toString(),
                      ),
                    ),
                    title: Text(n['full_message']?.toString() ?? n['message']?.toString() ?? ''),
                    subtitle: time != null
                        ? Text(timeago.format(time, locale: Localizations.localeOf(context).languageCode), style: const TextStyle(fontSize: 12))
                        : null,
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
