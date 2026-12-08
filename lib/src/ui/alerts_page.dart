library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../config.dart';
import '../format.dart';
import '../i18n.dart';
import '../models.dart';
import '../state.dart';
import 'actions.dart';
import 'widgets.dart';

class AlertsPage extends StatefulWidget {
  const AlertsPage({super.key});
  @override
  State<AlertsPage> createState() => _AlertsPageState();
}

class _AlertsPageState extends State<AlertsPage> {
  late Future<List<Alert>> f = Api.alerts(limit: 30);
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr('alerts', L))),
      body: FutureBuilder<List<Alert>>(
        future: f,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final list = snap.data ?? [];
          if (snap.hasError) {
            return MessageView(
              icon: Icons.wifi_off_rounded,
              title: tr('error_load', L),
              action: tr('retry', L),
              onAction: () => setState(() => f = Api.alerts(limit: 30)),
            );
          }
          if (list.isEmpty) return MessageView(icon: Icons.notifications_off_outlined, title: tr('alerts_empty', L));
          return Constrained(
            max: 760,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: list.length,
              separatorBuilder: (_, _) => const Divider(indent: 72),
              itemBuilder: (_, i) {
                final a = list[i];
                final br = a.kind == 'breaking';
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  leading: CircleAvatar(
                    backgroundColor: br ? Brand.red : cs.surfaceContainerHigh,
                    child: Icon(br ? Icons.bolt_rounded : Icons.notifications_rounded, color: br ? Brand.gold : cs.onSurfaceVariant),
                  ),
                  title: Text(a.title, style: const TextStyle(fontWeight: FontWeight.w700, height: 1.5)),
                  subtitle: Text([if (a.body.isNotEmpty) a.body, timeAgo(a.created, L)].join('\n'), style: TextStyle(color: cs.onSurfaceVariant, height: 1.5)),
                  onTap: () {
                    unawaited(Api.alertOpened(a.id));
                    handleLink(context, a.url);
                  },
                );
              },
            ),
          );
        },
      ),
    );
  }
}
