import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Import Third Party Packages
import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_svg/svg.dart';

// Import App Files
import '../../providers/user_provider.dart';
import '../../routes/router.gr.dart' show SignInRoute;
import '../../utilities/accounts.dart';
import '../../utilities/push/push_service.dart';
import '../../utilities/functions.dart';
import '../../widgets/language_selection_dialog.dart';

/// GET app/settings returns data.user, the same user object login returns, with
/// user_approved "0" pending, "1" approved, "2" rejected. Replaceable in tests.
Future<Map<String, dynamic>> Function() approvalStateApi = () =>
    sendAPIRequest('app/settings');

/// POST auth/signout. Replaceable in tests; no test may reach the live host.
Future<Map<String, dynamic>> Function() approvalSignOutApi = () =>
    sendAPIRequest('auth/signout', method: 'POST');

/// Leaves the pending-approval state: asks the site to end the session, then drops the account
/// from this phone whatever the site answers, so a pending account can never trap the app.
/// True when the local session is gone, which is what lets the screen go back to sign-in.
Future<bool> leavePendingApproval() async {
  try {
    await approvalSignOutApi();
  } catch (_) {}
  /* Leaving the account also detaches this device from its push. */
  await pushService.signOut();
  final id = await activeAccount().then((a) => a?.userId);
  if (id == null) {
    await clearAccounts();
  } else {
    await removeAccount(id);
  }
  final left = await activeAccount();
  return left == null;
}

@RoutePage()
class ApprovalScreen extends ConsumerStatefulWidget {
  static const routeName = '/approval';

  const ApprovalScreen({super.key});

  @override
  ConsumerState<ApprovalScreen> createState() => _ApprovalScreenState();
}

class _ApprovalScreenState extends ConsumerState<ApprovalScreen>
    with WidgetsBindingObserver {
  bool _leaving = false;

  /* The screen used to sit still until the app was closed and reopened. It now
     asks the site for the account state on its own: 10 seconds at first, then
     1.5x each quiet round up to a 60 second ceiling, and back to 10 seconds the
     moment the state changes. No request is made while the screen is not the
     visible route (TickerMode off) or the app is in the background. */
  Timer? _poll;
  Duration _wait = const Duration(seconds: 10);
  bool _foreground = true;
  String? _rejectionReason;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _schedule();
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) _schedule(const Duration(seconds: 10));
  }

  void _schedule([Duration? after]) {
    _poll?.cancel();
    _poll = Timer(after ?? _wait, _tick);
  }

  bool get _onScreen => mounted && TickerMode.of(context);

  Future<void> _tick() async {
    if (!mounted) return;
    if (!_foreground || !_onScreen) {
      /* hidden: no request, just look again later */
      _schedule();
      return;
    }
    Map<String, dynamic>? user;
    try {
      final r = await approvalStateApi();
      final b = r['body'];
      if (r['statusCode'] == 200 && b is Map && b['status'] == 'success' && b['data'] is Map) {
        final u = (b['data'] as Map)['user'];
        if (u is Map) user = Map<String, dynamic>.from(u);
      }
    } catch (_) {}
    if (!mounted) return;
    final found = user;
    final current = ref.read(userProvider);
    final changed =
        found != null && '${found['user_approved']}' != '${current['user_approved']}';
    if (found != null && changed) {
      _wait = const Duration(seconds: 10);
      ref.read(userProvider.notifier).set(found);
      if ('${found['user_approved']}' == '1') {
        /* approved: the same guard the app runs at launch takes it from here */
        goHome(ref, context: context);
        return;
      }
      if ('${found['user_approved']}' == '2') {
        setState(() => _rejectionReason = '${found['user_rejection_reason'] ?? ''}');
        return;
      }
    } else {
      final next = (_wait.inMilliseconds * 1.5).round();
      _wait = Duration(milliseconds: math.min(next, 60000));
    }
    _schedule();
  }

  Future<void> _leave() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    final gone = await leavePendingApproval();
    if (!mounted) return;
    setState(() => _leaving = false);
    if (!gone) return;
    ref.read(userProvider.notifier).set({});
    context.router.replaceAll([const SignInRoute()]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr("Pending Approval")),
        actions: [
          IconButton(
            onPressed: () {
              showDialog(
                context: context,
                builder: (_) => const LanguageSelectionDialog(),
              );
            },
            icon: const Icon(Icons.translate),
          ),
          IconButton(
            key: const Key('approval_sign_out'),
            tooltip: tr('Sign Out'),
            onPressed: _leaving ? null : _leave,
            icon: _leaving
                ? const SizedBox(
                    height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.logout),
          ),
        ],
      ),
      body: _Body(
          onSignOut: _leaving ? null : _leave,
          leaving: _leaving,
          rejectionReason: _rejectionReason),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({this.onSignOut, this.leaving = false, this.rejectionReason});

  final VoidCallback? onSignOut;
  final bool leaving;
  final String? rejectionReason;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(height: 150),
              SvgPicture.asset(
                'assets/images/approval.svg',
                height: 150,
                width: 150,
              ),
              const SizedBox(height: 60),
              Text(
                rejectionReason == null
                    ? tr("Your account is pending approval")
                    : tr("Your account was not approved"),
                key: const Key('approval_headline'),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                rejectionReason == null
                    ? tr("Your account is pending approval. You will receive a notification once your account is approved")
                    : (rejectionReason!.isEmpty
                        ? tr("The site did not give a reason.")
                        : rejectionReason!),
                key: const Key('approval_body'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 28),
              /* the way out: a pending account can sign out and come back with another one */
              OutlinedButton.icon(
                key: const Key('approval_sign_out_button'),
                onPressed: onSignOut,
                icon: leaving
                    ? const SizedBox(
                        height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.logout),
                label: Text(tr('Sign Out')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
