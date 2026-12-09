/// Account card, sign-in / sign-up sheet.
library;

import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../config.dart';
import '../format.dart';
import '../i18n.dart';
import '../state.dart';
import 'admin_page.dart';

void _snack(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

/// Opens the sign-in sheet. Returns true when the user is signed in afterwards.
Future<bool> showSignInSheet(BuildContext context, {bool signUp = false}) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _SignInSheet(startWithSignUp: signUp),
  );
  if (ok == true && context.mounted) {
    final a = Account.I;
    _snack(context, a.isAdmin ? tr('signed_in_admin', L) : '${tr('signed_in_as', L)} ${a.email}');
  }
  return ok == true;
}

/// Runs a bookmark sync and reports the result.
Future<void> syncNow(BuildContext context) async {
  try {
    final n = await Account.I.syncBookmarks();
    if (context.mounted) _snack(context, n > 0 ? '${tr('sync_done', L)} · +$n' : tr('sync_done', L));
  } on AuthException catch (e) {
    if (context.mounted) _snack(context, tr(e.key, L));
  } catch (_) {
    if (context.mounted) _snack(context, tr('sync_failed', L));
  }
}

class _SignInSheet extends StatefulWidget {
  final bool startWithSignUp;
  const _SignInSheet({required this.startWithSignUp});
  @override
  State<_SignInSheet> createState() => _SignInSheetState();
}

class _SignInSheetState extends State<_SignInSheet> {
  late bool signUp = widget.startWithSignUp;
  final email = TextEditingController(), pass = TextEditingController(), pass2 = TextEditingController();
  final form = GlobalKey<FormState>();
  bool busy = false, hide = true;
  String? error;

  @override
  void dispose() {
    email.dispose();
    pass.dispose();
    pass2.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (busy) return;
    setState(() => error = null);
    if (!(form.currentState?.validate() ?? false)) return;
    setState(() => busy = true);
    try {
      if (signUp) {
        await Account.I.signUp(email.text, pass.text);
      } else {
        await Account.I.signIn(email.text, pass.text);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on AuthException catch (e) {
      if (mounted) setState(() => error = tr(e.key, L));
    } catch (_) {
      if (mounted) setState(() => error = tr('auth_err_generic', L));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(22, 0, 22, 22 + bottom),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Form(
            key: form,
            child: AutofillGroup(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(color: Brand.red.withValues(alpha: .12), borderRadius: BorderRadius.circular(14)),
                        child: const Icon(Icons.person_rounded, color: Brand.red),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr(signUp ? 'create_account' : 'sign_in', L),
                              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            Text(tr('account_benefit', L), style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: false, label: Text(tr('sign_in', L))),
                      ButtonSegment(value: true, label: Text(tr('create_account', L))),
                    ],
                    selected: {signUp},
                    onSelectionChanged: busy
                        ? null
                        : (x) => setState(() {
                            signUp = x.first;
                            error = null;
                          }),
                  ),
                  const SizedBox(height: 18),
                  TextFormField(
                    controller: email,
                    enabled: !busy,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    autocorrect: false,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: tr('email', L),
                      prefixIcon: const Icon(Icons.alternate_email_rounded),
                      border: const OutlineInputBorder(),
                    ),
                    validator: (v) => Account.validEmail(v ?? '') ? null : tr('auth_err_email', L),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: pass,
                    enabled: !busy,
                    obscureText: hide,
                    autofillHints: [signUp ? AutofillHints.newPassword : AutofillHints.password],
                    textInputAction: signUp ? TextInputAction.next : TextInputAction.done,
                    onFieldSubmitted: (_) => signUp ? null : _submit(),
                    decoration: InputDecoration(
                      labelText: tr('password', L),
                      prefixIcon: const Icon(Icons.lock_outline_rounded),
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        tooltip: tr(hide ? 'show_password' : 'hide_password', L),
                        icon: Icon(hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                        onPressed: () => setState(() => hide = !hide),
                      ),
                    ),
                    validator: (v) {
                      if ((v ?? '').isEmpty) return tr('password_required', L);
                      if (signUp && v!.length < 8) return tr('auth_err_weak', L);
                      return null;
                    },
                  ),
                  if (signUp) ...[
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: pass2,
                      enabled: !busy,
                      obscureText: hide,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: tr('confirm_password', L),
                        prefixIcon: const Icon(Icons.lock_reset_rounded),
                        border: const OutlineInputBorder(),
                      ),
                      validator: (v) => v == pass.text ? null : tr('password_mismatch', L),
                    ),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: cs.errorContainer, borderRadius: BorderRadius.circular(12)),
                      child: Row(
                        children: [
                          Icon(Icons.error_outline_rounded, color: cs.onErrorContainer),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              error!,
                              style: TextStyle(color: cs.onErrorContainer, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: Brand.red, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(52)),
                    onPressed: busy ? null : _submit,
                    child: busy
                        ? const _BusyLabel()
                        : Text(tr(signUp ? 'create_account' : 'sign_in', L), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  ),
                  if (!signUp)
                    Align(
                      child: TextButton(
                        onPressed: busy
                            ? null
                            : () async {
                                final done = await showPasswordResetSheet(context, email: email.text);
                                if (done && context.mounted) Navigator.of(context).pop(true);
                              },
                        child: Text(tr('forgot_password', L)),
                      ),
                    )
                  else ...[
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.verified_user_outlined, size: 15, color: cs.onSurfaceVariant),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(tr('captcha_note', L), style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    tr('account_privacy', L),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12, height: 1.5),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Top-of-"More" card: sign-in call to action, or the signed-in account.
class AccountCard extends StatelessWidget {
  const AccountCard({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Account.I,
      builder: (context, _) {
        final a = Account.I;
        final shape = RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: cs.outlineVariant),
        );
        if (!a.signedIn) {
          return Card(
            margin: const EdgeInsets.only(top: 12),
            elevation: 0,
            color: cs.surfaceContainerLow,
            shape: shape,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: cs.primary.withValues(alpha: .1),
                        child: Icon(Icons.person_outline_rounded, color: cs.primary),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(tr('account', L), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                            const SizedBox(height: 2),
                            Text(tr('account_benefit', L), style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13, height: 1.4)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: Brand.red, foregroundColor: Colors.white),
                          onPressed: () => showSignInSheet(context),
                          child: Text(tr('sign_in', L)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(onPressed: () => showSignInSheet(context, signUp: true), child: Text(tr('create_account', L))),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }
        final synced = a.syncedAt;
        return Card(
          margin: const EdgeInsets.only(top: 12),
          elevation: 0,
          color: cs.surfaceContainerLow,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              ListTile(
                contentPadding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
                leading: CircleAvatar(
                  radius: 22,
                  backgroundColor: a.isAdmin ? Brand.gold : Brand.navy2,
                  foregroundColor: a.isAdmin ? Brand.ink : Colors.white,
                  child: Text(
                    a.initials,
                    style: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w800),
                  ),
                ),
                title: Text(
                  a.email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      if (a.isAdmin) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(color: Brand.gold, borderRadius: BorderRadius.circular(20)),
                          child: Text(
                            tr('admin', L),
                            style: const TextStyle(color: Brand.ink, fontWeight: FontWeight.w800, fontSize: 11.5),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Flexible(
                        child: Text(
                          a.syncing
                              ? tr('syncing', L)
                              : synced == null
                              ? '${AppState.I.saved.length} ${tr('bookmarks', L)}'
                              : '${AppState.I.saved.length} ${tr('bookmarks', L)} · ${tr('synced', L)} ${timeAgo(synced, L)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5),
                        ),
                      ),
                    ],
                  ),
                ),
                trailing: a.syncing
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2)),
                      )
                    : IconButton(tooltip: tr('sync_now', L), icon: const Icon(Icons.sync_rounded), onPressed: () => syncNow(context)),
              ),
              if (a.isAdmin) ...[
                Divider(height: 1, color: cs.outlineVariant),
                ListTile(
                  leading: const Icon(Icons.admin_panel_settings_outlined, color: Brand.gold),
                  title: Text(tr('admin_panel', L), style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(tr('admin_panel_hint', L)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AdminPage())),
                ),
              ],
              if (!a.isAdmin) ...[
                Divider(height: 1, color: cs.outlineVariant),
                ListTile(
                  leading: Icon(Icons.person_remove_outlined, color: cs.onSurfaceVariant),
                  title: Text(tr('delete_account', L)),
                  subtitle: Text(tr('delete_account_hint', L)),
                  onTap: () => confirmDeleteAccount(context),
                ),
              ],
              Divider(height: 1, color: cs.outlineVariant),
              ListTile(
                leading: Icon(Icons.logout_rounded, color: cs.error),
                title: Text(
                  tr('sign_out', L),
                  style: TextStyle(color: cs.error, fontWeight: FontWeight.w600),
                ),
                onTap: () async {
                  final yes = await showDialog<bool>(
                    context: context,
                    builder: (d) => AlertDialog(
                      title: Text(tr('sign_out', L)),
                      content: Text(tr('sign_out_confirm', L)),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('cancel', L))),
                        FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr('sign_out', L))),
                      ],
                    ),
                  );
                  if (yes == true) {
                    await Account.I.signOut();
                    if (context.mounted) _snack(context, tr('signed_out', L));
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Spinner + what is happening ("Verifying you're human…").
class _BusyLabel extends StatelessWidget {
  const _BusyLabel();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: Account.I.stage,
    builder: (context, st, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)),
        if (st == 'verifying') ...[
          const SizedBox(width: 12),
          Flexible(
            child: Text(tr('captcha_verifying', L), style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ],
    ),
  );
}

Widget _errorBox(BuildContext context, String msg) {
  final cs = Theme.of(context).colorScheme;
  return Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: cs.errorContainer, borderRadius: BorderRadius.circular(12)),
    child: Row(
      children: [
        Icon(Icons.error_outline_rounded, color: cs.onErrorContainer),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            msg,
            style: TextStyle(color: cs.onErrorContainer, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

/// Forgot-password flow: email → 8-digit code + new password. Returns true when signed in.
Future<bool> showPasswordResetSheet(BuildContext context, {String email = ''}) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _ResetSheet(initialEmail: email),
  );
  return ok == true;
}

class _ResetSheet extends StatefulWidget {
  final String initialEmail;
  const _ResetSheet({required this.initialEmail});
  @override
  State<_ResetSheet> createState() => _ResetSheetState();
}

class _ResetSheetState extends State<_ResetSheet> {
  late final email = TextEditingController(text: widget.initialEmail.trim());
  final code = TextEditingController(), pass = TextEditingController();
  final form = GlobalKey<FormState>();
  bool sent = false, busy = false, hide = true;
  String? error;

  @override
  void dispose() {
    email.dispose();
    code.dispose();
    pass.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f) async {
    if (busy) return;
    setState(() => error = null);
    if (!(form.currentState?.validate() ?? false)) return;
    setState(() => busy = true);
    try {
      await f();
    } on AuthException catch (e) {
      if (mounted) setState(() => error = tr(e.key, L));
    } catch (_) {
      if (mounted) setState(() => error = tr('auth_err_generic', L));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(22, 0, 22, 22 + bottom),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('reset_password', L), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(tr(sent ? 'reset_sent' : 'reset_intro', L), style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13.5, height: 1.45)),
                const SizedBox(height: 18),
                TextFormField(
                  controller: email,
                  enabled: !busy && !sent,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: tr('email', L),
                    prefixIcon: const Icon(Icons.alternate_email_rounded),
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) => Account.validEmail(v ?? '') ? null : tr('auth_err_email', L),
                ),
                if (sent) ...[
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: code,
                    enabled: !busy,
                    keyboardType: TextInputType.number,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    maxLength: 10,
                    decoration: InputDecoration(
                      labelText: tr('reset_code', L),
                      prefixIcon: const Icon(Icons.pin_outlined),
                      border: const OutlineInputBorder(),
                      counterText: '',
                    ),
                    validator: (v) => RegExp(r'^[0-9]{6,10}$').hasMatch((v ?? '').replaceAll(' ', '')) ? null : tr('auth_err_code', L),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: pass,
                    enabled: !busy,
                    obscureText: hide,
                    autofillHints: const [AutofillHints.newPassword],
                    decoration: InputDecoration(
                      labelText: tr('new_password', L),
                      prefixIcon: const Icon(Icons.lock_outline_rounded),
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        tooltip: tr(hide ? 'show_password' : 'hide_password', L),
                        icon: Icon(hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                        onPressed: () => setState(() => hide = !hide),
                      ),
                    ),
                    validator: (v) => (v ?? '').length >= 8 ? null : tr('auth_err_weak', L),
                  ),
                ],
                if (error != null) ...[const SizedBox(height: 14), _errorBox(context, error!)],
                const SizedBox(height: 20),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: Brand.red, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(52)),
                  onPressed: busy
                      ? null
                      : () => _run(() async {
                          if (!sent) {
                            await Account.I.requestPasswordReset(email.text);
                            if (mounted) setState(() => sent = true);
                          } else {
                            await Account.I.confirmPasswordReset(email.text, code.text, pass.text);
                            if (mounted) Navigator.of(this.context).pop(true);
                          }
                        }),
                  child: busy
                      ? const _BusyLabel()
                      : Text(tr(sent ? 'reset_save' : 'reset_send', L), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                ),
                if (sent) TextButton(onPressed: busy ? null : () => setState(() => sent = false), child: Text(tr('reset_again', L))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks the user to type DELETE, then permanently deletes the account.
Future<void> confirmDeleteAccount(BuildContext context) async {
  final ctl = TextEditingController();
  final yes = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) {
        final ok = ctl.text.trim().toUpperCase() == 'DELETE';
        return AlertDialog(
          icon: Icon(Icons.warning_amber_rounded, color: Theme.of(d).colorScheme.error),
          title: Text(tr('delete_account', L)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('delete_account_body', L), style: const TextStyle(height: 1.5)),
              const SizedBox(height: 14),
              TextField(
                controller: ctl,
                autofocus: true,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(labelText: tr('delete_type', L), hintText: 'DELETE', border: const OutlineInputBorder()),
                onChanged: (_) => set(() {}),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('cancel', L))),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Theme.of(d).colorScheme.error, foregroundColor: Theme.of(d).colorScheme.onError),
              onPressed: ok ? () => Navigator.pop(d, true) : null,
              child: Text(tr('delete_forever', L)),
            ),
          ],
        );
      },
    ),
  );
  // (The controller is left to the GC: the dialog may still be animating out.)
  if (yes != true || !context.mounted) return;
  try {
    await Account.I.deleteAccount();
    if (context.mounted) _snack(context, tr('account_deleted', L));
  } on AuthException catch (e) {
    if (context.mounted) _snack(context, tr(e.key, L));
  } catch (_) {
    if (context.mounted) _snack(context, tr('auth_err_generic', L));
  }
}
