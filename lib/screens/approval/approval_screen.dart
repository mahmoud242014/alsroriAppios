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

class _ApprovalScreenState extends ConsumerState<ApprovalScreen> {
  bool _leaving = false;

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
      body: _Body(onSignOut: _leaving ? null : _leave, leaving: _leaving),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({this.onSignOut, this.leaving = false});

  final VoidCallback? onSignOut;
  final bool leaving;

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
                tr("Your account is pending approval"),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                tr("Your account is pending approval. You will receive a notification once your account is approved"),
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
