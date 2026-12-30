import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/user_provider.dart';
import '../utilities/accounts.dart';
import '../utilities/functions.dart';

/// Signs one account out on the server. Replaceable in tests, which never reach the network.
/// The request carries the token of the account being signed out, so a different account is put
/// in use first; that is the same switch the sheet does for a tap.
Future<bool> Function(AccountSession account) accountSignOut = (account) async {
  final active = await activeAccount();
  if (active?.userId != account.userId) {
    final switched = await switchAccount(account.userId);
    if (switched == null) return false;
  }
  try {
    await sendAPIRequest('auth/signout', method: 'POST');
  } catch (_) {
    /* best effort: the account still leaves this phone below */
  }
  return true;
};

/// The list of signed-in accounts: which one is in use, switch to another, add another, or sign
/// one out. Signing out drops that account only; when it was the one in use, another takes over.
class AccountSwitcherSheet extends ConsumerStatefulWidget {
  const AccountSwitcherSheet({super.key, this.onAddAccount, this.onSwitched, this.onSignedOut});

  /// Opens the sign-in screen for another account.
  final VoidCallback? onAddAccount;

  /// Called after a successful switch, with the account now in use.
  final void Function(AccountSession account)? onSwitched;

  /// Called after a sign-out, with the account that took over, or null when none is left.
  final void Function(AccountSession? left)? onSignedOut;

  @override
  ConsumerState<AccountSwitcherSheet> createState() => _AccountSwitcherSheetState();
}

class _AccountSwitcherSheetState extends ConsumerState<AccountSwitcherSheet> {
  List<AccountSession>? _accounts;
  int? _activeId;
  int? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final accounts = await readAccounts();
    final active = await activeAccount();
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _activeId = active?.userId;
    });
  }

  Future<void> _switch(AccountSession account) async {
    if (_busyId != null || account.userId == _activeId) return;
    setState(() => _busyId = account.userId);
    final switched = await switchAccount(account.userId);
    if (!mounted) return;
    setState(() => _busyId = null);
    if (switched == null) return;
    ref.read(userProvider.notifier).set(switched.user);
    widget.onSwitched?.call(switched);
  }

  Future<void> _signOut(AccountSession account) async {
    if (_busyId != null) return;
    setState(() => _busyId = account.userId);
    final done = await accountSignOut(account);
    if (!mounted) return;
    if (!done) {
      setState(() => _busyId = null);
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('Could not sign this account out'))));
      return;
    }
    final left = await removeAccount(account.userId);
    if (!mounted) return;
    setState(() => _busyId = null);
    if (left != null) ref.read(userProvider.notifier).set(left.user);
    await _load();
    if (!mounted) return;
    widget.onSignedOut?.call(left);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accounts = _accounts;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                tr('Accounts'),
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (accounts == null)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: CircularProgressIndicator(key: Key('accounts_loading'))),
              )
            else if (accounts.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Text(tr('No account is signed in'), key: const Key('accounts_empty')),
              )
            else
              for (final account in accounts)
                ListTile(
                  key: Key('account_${account.userId}'),
                  leading: _Avatar(account: account),
                  title: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: Text(account.label, maxLines: 1, overflow: TextOverflow.ellipsis)),
                      if (account.userId == _activeId) ...[
                        const SizedBox(width: 6),
                        Icon(Icons.check_circle, size: 16, color: theme.colorScheme.primary,
                            key: const Key('account_active_check')),
                      ],
                    ],
                  ),
                  subtitle: account.userId == _activeId ? Text(tr('Signed in')) : null,
                  trailing: _busyId == account.userId
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : IconButton(
                          key: Key('account_signout_${account.userId}'),
                          tooltip: tr('Sign out'),
                          icon: const Icon(Icons.logout),
                          onPressed: _busyId == null ? () => _signOut(account) : null,
                        ),
                  onTap: _busyId == null ? () => _switch(account) : null,
                ),
            if (widget.onAddAccount != null) ...[
              const Divider(height: 20),
              ListTile(
                key: const Key('add_account'),
                leading: const Icon(Icons.person_add_alt_1),
                title: Text(tr('Add account')),
                onTap: widget.onAddAccount,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.account});

  final AccountSession account;

  @override
  Widget build(BuildContext context) {
    final picture = account.picture;
    final initial = account.label.isEmpty ? "?" : account.label.substring(0, 1).toUpperCase();
    if (picture == null) {
      return CircleAvatar(child: Text(initial));
    }
    return CircleAvatar(
      foregroundImage: NetworkImage(picture),
      onForegroundImageError: (_, __) {},
      child: Text(initial),
    );
  }
}

/// Opens the account list from anywhere.
Future<void> showAccountSwitcher(
  BuildContext context, {
  VoidCallback? onAddAccount,
  void Function(AccountSession account)? onSwitched,
  void Function(AccountSession? left)? onSignedOut,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => AccountSwitcherSheet(
      onAddAccount: onAddAccount,
      onSwitched: onSwitched,
      onSignedOut: onSignedOut,
    ),
  );
}
