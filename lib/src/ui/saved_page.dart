library;

import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../i18n.dart';
import '../state.dart';
import 'widgets.dart';

class SavedPage extends StatelessWidget {
  const SavedPage({super.key});
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('saved', L)),
          toolbarHeight: 60,
          bottom: TabBar(
            indicatorColor: Brand.red,
            labelColor: Theme.of(context).colorScheme.primary,
            labelStyle: const TextStyle(fontFamily: 'NotoSansSinhala', fontWeight: FontWeight.w700, fontSize: 14.5),
            tabs: [Tab(text: tr('saved', L)), Tab(text: tr('history', L))],
          ),
        ),
        body: ListenableBuilder(
          listenable: AppState.I,
          builder: (context, _) {
            final s = AppState.I;
            return TabBarView(children: [
              s.saved.isEmpty
                  ? MessageView(icon: Icons.bookmarks_outlined, title: tr('saved_empty', L), body: tr('saved_empty_hint', L))
                  : ListView.separated(
                      padding: const EdgeInsets.only(bottom: 30),
                      itemCount: s.saved.length,
                      separatorBuilder: (_, _) => const Constrained(max: 860, child: Divider(indent: 16, endIndent: 16)),
                      itemBuilder: (_, i) {
                        final a = s.saved[i];
                        return Constrained(
                          max: 860,
                          child: Dismissible(
                            key: ValueKey('saved-${a.slug}'),
                            direction: DismissDirection.endToStart,
                            background: Container(
                              color: Brand.red,
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.only(right: 24),
                              child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
                            ),
                            onDismissed: (_) {
                              s.toggleSave(a);
                              ScaffoldMessenger.of(context)
                                ..hideCurrentSnackBar()
                                ..showSnackBar(SnackBar(
                                  content: Text(tr('removed', L)),
                                  action: SnackBarAction(label: tr('undo', L), textColor: Brand.gold, onPressed: () => s.restoreSaved(a, i)),
                                ));
                            },
                            child: ArticleTile(a, section: 'saved'),
                          ),
                        );
                      },
                    ),
              s.history.isEmpty
                  ? MessageView(icon: Icons.history_rounded, title: tr('history_empty', L))
                  : ListView.separated(
                      padding: const EdgeInsets.only(bottom: 30),
                      itemCount: s.history.length + 1,
                      separatorBuilder: (_, i) => i == 0 ? const SizedBox.shrink() : const Constrained(max: 860, child: Divider(indent: 16, endIndent: 16)),
                      itemBuilder: (_, i) => i == 0
                          ? Constrained(
                              max: 860,
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                                  child: TextButton.icon(onPressed: s.clearHistory, icon: const Icon(Icons.delete_sweep_outlined), label: Text(tr('clear_history', L))),
                                ),
                              ),
                            )
                          : Constrained(max: 860, child: ArticleTile(s.history[i - 1], section: 'hist')),
                    ),
            ]);
          },
        ),
      ),
    );
  }
}
