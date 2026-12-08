library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../format.dart';
import '../i18n.dart';
import '../native.dart';
import '../state.dart';
import '../updater.dart';
import 'actions.dart';

/// Shows the update sheet (or the blocking page for mandatory updates).
Future<void> showUpdatePrompt(BuildContext context) async {
  final u = Updater.I;
  if (!u.hasUpdate) return;
  if (u.mandatory) {
    await Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const ForcedUpdatePage()));
    return;
  }
  final later = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const _UpdateSheet(),
  );
  if (later != false && !u.busy && u.phase != UpdatePhase.done) u.snooze();
}

Future<void> _startInstall(BuildContext context) async {
  final u = Updater.I;
  final k = await u.kind();
  if (k == InstallKind.unsupported) {
    await openExternal(K.appPage);
    return;
  }
  try {
    await u.install();
  } catch (e) {
    if (!context.mounted) return;
    final msg = '$e';
    if (msg.contains('install-permission')) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.security_rounded, size: 34),
          title: Text(tr('allow_install', L)),
          content: Text(tr('allow_install_hint', L)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('later', L))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('open_settings', L))),
          ],
        ),
      );
      if (go == true) await Native.openInstallSettings();
    } else if (msg.contains('pkexec') && u.manualCommand != null) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('update_now', L)),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('linux_cmd', L)),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFF0B1220), borderRadius: BorderRadius.circular(10)),
              child: SelectableText(u.manualCommand!, style: const TextStyle(fontFamily: 'monospace', color: Color(0xFF9EF0B5), fontSize: 13.5)),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('close', L))),
            FilledButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: u.manualCommand!));
                Navigator.pop(ctx);
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: Text(L == 'en' ? 'Copy command' : 'Command එක කොපි කරන්න'),
            ),
          ],
        ),
      );
    } else if (msg.contains('no-asset') || msg.contains('unsupported')) {
      await openExternal(K.appPage);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${tr('update_failed', L)}: $msg')));
    }
  }
}

class _UpdateSheet extends StatelessWidget {
  const _UpdateSheet();
  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
          child: ListenableBuilder(listenable: Updater.I, builder: (context, _) => UpdateBody(onLater: () => Navigator.pop(context, true))),
        ),
      );
}

class UpdateBody extends StatelessWidget {
  final VoidCallback? onLater;
  const UpdateBody({super.key, this.onLater});

  @override
  Widget build(BuildContext context) {
    final u = Updater.I;
    final i = u.info!;
    final cs = Theme.of(context).colorScheme;
    final notes = i.notesFor(L);
    final busy = u.busy || u.phase == UpdatePhase.done;
    final asset = i.assets.values.isEmpty ? null : i.assets.values.first;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Container(
          width: 56,
          height: 56,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: BorderRadius.circular(16)),
          child: Image.asset('assets/brand/icon.png'),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr(u.mandatory ? 'update_required' : 'update_available', L), style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 2),
            Row(children: [
              Text('v${AppState.I.version}', style: TextStyle(color: cs.onSurfaceVariant, fontFamily: 'Inter')),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Icon(Icons.arrow_forward_rounded, size: 16, color: cs.onSurfaceVariant)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: const Color(0xFF12945F), borderRadius: BorderRadius.circular(6)),
                child: Text('v${i.version}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontFamily: 'Inter', fontSize: 13)),
              ),
            ]),
          ]),
        ),
      ]),
      if (u.mandatory) ...[
        const SizedBox(height: 14),
        Text(tr('update_required_hint', L), style: TextStyle(color: cs.onSurfaceVariant, height: 1.6)),
      ],
      if (notes.isNotEmpty) ...[
        const SizedBox(height: 18),
        Text(tr('whats_new', L), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .34),
          child: SingleChildScrollView(child: _Notes(notes)),
        ),
      ],
      const SizedBox(height: 18),
      if (busy) _Progress(u) else ...[
        FilledButton.icon(
          onPressed: () => _startInstall(context),
          icon: const Icon(Icons.system_update_alt_rounded),
          label: Text('${tr('update_now', L)}${asset != null && asset.size > 0 ? '  ·  ${fileSize(asset.size)}' : ''}'),
        ),
        if (!u.mandatory && onLater != null) ...[
          const SizedBox(height: 6),
          TextButton(onPressed: onLater, child: Text(tr('later', L))),
        ],
        if (u.phase == UpdatePhase.error && u.error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${tr('update_failed', L)} · ${u.error}', style: TextStyle(color: cs.error, fontSize: 12.5), textAlign: TextAlign.center),
          ),
      ],
    ]);
  }
}

class _Notes extends StatelessWidget {
  final List<String> notes;
  const _Notes(this.notes);
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final n in notes)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Padding(padding: EdgeInsets.only(top: 3), child: Icon(Icons.check_circle_rounded, size: 18, color: Color(0xFF12945F))),
              const SizedBox(width: 10),
              Expanded(child: Text(n, style: const TextStyle(height: 1.55, fontSize: 14.5))),
            ]),
          ),
      ]);
}

class _Progress extends StatelessWidget {
  final Updater u;
  const _Progress(this.u);
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final label = switch (u.phase) {
      UpdatePhase.downloading => tr('downloading', L),
      UpdatePhase.verifying => tr('verifying', L),
      UpdatePhase.installing => tr('installing', L),
      UpdatePhase.done => tr('restarting', L),
      _ => '',
    };
    final determinate = u.phase == UpdatePhase.downloading && u.total > 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
        const Spacer(),
        if (determinate)
          Text('${fileSize(u.received)} / ${fileSize(u.total)}  ·  ${(u.progress * 100).round()}%',
              style: TextStyle(fontFamily: 'Inter', fontSize: 12.5, color: cs.onSurfaceVariant)),
      ]),
      const SizedBox(height: 10),
      ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: LinearProgressIndicator(value: determinate ? u.progress : null, minHeight: 8, color: Brand.red, backgroundColor: cs.surfaceContainerHigh),
      ),
    ]);
  }
}

class ForcedUpdatePage extends StatelessWidget {
  const ForcedUpdatePage({super.key});
  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        child: Scaffold(
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: ListenableBuilder(listenable: Updater.I, builder: (context, _) => const UpdateBody()),
                ),
              ),
            ),
          ),
        ),
      );
}

/// "What's new" after an update (notes are bundled with the app).
Future<void> showWhatsNew(BuildContext context, String version) async {
  List<String> notes = [];
  try {
    final j = jsonDecode(await rootBundle.loadString('assets/changelog.json')) as Map<String, dynamic>;
    final v = j[version] as Map<String, dynamic>?;
    notes = ((v?[L] ?? v?['en'] ?? []) as List).map((e) => '$e').toList();
  } catch (_) {}
  if (notes.isEmpty || !context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.auto_awesome_rounded, color: Brand.gold, size: 28),
            const SizedBox(width: 10),
            Expanded(child: Text('${tr('whats_new', L)} · v$version', style: Theme.of(ctx).textTheme.titleMedium)),
          ]),
          const SizedBox(height: 14),
          ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .5), child: SingleChildScrollView(child: _Notes(notes))),
          const SizedBox(height: 12),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(L == 'en' ? 'Got it' : 'හරි')),
        ]),
      ),
    ),
  );
}
