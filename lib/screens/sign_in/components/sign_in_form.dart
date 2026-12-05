import 'dart:io' show Platform;
import 'package:flutter/material.dart';

// Import Third Party Packages
import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Import App Files
import '../../../routes/router.gr.dart';
import '../../../utilities/accounts.dart';
import '../../../utilities/signin_outcome.dart';
import '../../../widgets/lockout_notice.dart';
import '../../../providers/user_provider.dart';
import '../../../utilities/functions.dart';
import '../../../widgets/snackbar.dart';

class SignInForm extends ConsumerStatefulWidget {
  const SignInForm({super.key});

  @override
  ConsumerState<SignInForm> createState() => _SignInFormState();
}

class _SignInFormState extends ConsumerState<SignInForm> {
  final formKey = GlobalKey<FormState>();
  final usernameEmailController = TextEditingController();
  final passwordController = TextEditingController();
  bool isPasswordObscure = true;
  bool isSubmitLoading = false;
  // set only when the site says the account is locked out; the button waits it out
  Duration? lockout;
  String lockoutMessage = '';

  @override
  void dispose() {
    super.dispose();
    usernameEmailController.dispose();
    passwordController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: formKey,
      child: Column(
        children: [
          // Username or Email
          TextFormField(
            controller: usernameEmailController,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(
              labelText: tr("Email or Username"),
            ),
            validator: (value) {
              if (value == null || value.isEmpty) {
                return tr("Enter valid email or username");
              }
              return null;
            },
          ),
          const SizedBox(height: 20),
          // Password
          TextFormField(
            controller: passwordController,
            obscureText: isPasswordObscure,
            decoration: InputDecoration(
              labelText: tr("Password"),
              suffixIcon: IconButton(
                onPressed: () {
                  setState(() {
                    isPasswordObscure = !isPasswordObscure;
                  });
                },
                icon: Icon((isPasswordObscure) ? Icons.visibility : Icons.visibility_off),
              ),
            ),
            validator: (value) {
              if (value == null || value.isEmpty) {
                return tr("Enter valid password");
              }
              return null;
            },
          ),
          const SizedBox(height: 10),
          // Forget Password
          TextButton(
            onPressed: () {
              context.router.push(const ForgetPasswordRoute());
            },
            child: Text(tr("Forgotten password?")),
          ),
          const SizedBox(height: 10),
          // A locked-out account waits here instead of hammering the sign-in route
          if (lockout != null)
            LockoutNotice(
              remaining: lockout!,
              message: lockoutMessage,
              onFinished: () {
                if (mounted) setState(() => lockout = null);
              },
            ),
          // Submit
          ElevatedButton(
            onPressed: (lockout != null)
                ? null
                : () async {
              if (isSubmitLoading) return;
              if (formKey.currentState!.validate()) {
                setState(() {
                  isSubmitLoading = true;
                });
                // connect to the server
                var deviceInfo = await getDeviceInfo();
                final response = await sendAPIRequest(
                  'auth/signin',
                  method: 'POST',
                  body: {
                    "username_email": usernameEmailController.text,
                    "password": passwordController.text,
                    "device_name": deviceInfo['name'],
                    "device_type": (Platform.isAndroid) ? "A" : "I",
                    "device_os_version": deviceInfo['systemVersion'],
                  },
                );
                setState(() {
                  isSubmitLoading = false;
                });
                final outcome = readSignInOutcome(response['statusCode'], response['body']);
                switch (outcome.kind) {
                  case SignInKind.ok:
                    // save the account; another signed-in account keeps its own token
                    await addAccount(
                      user: Map<String, dynamic>.from(response['body']['data']['user']),
                      token: response['body']['data']['token'],
                    );
                    ref.read(userProvider.notifier).set(response['body']['data']['user']);
                    goHome(ref, context: context);
                    break;
                  case SignInKind.twoFactor:
                    context.router.push(
                      TwoFactorAuthRoute(
                        userId: response['body']['data']['user_id'],
                        method: response['body']['data']['method'],
                      ),
                    );
                    break;
                  case SignInKind.lockedOut:
                    // the site said the account is locked out. Hold the button for as long as it
                    // named (a short backoff when it named nothing) and count it down visibly;
                    // when it says the lockout is already over, only its message is worth showing.
                    if (outcome.holdOff <= Duration.zero) {
                      ScaffoldMessenger.of(context)
                        ..removeCurrentSnackBar()
                        ..showSnackBar(snackBarError(outcome.message));
                    } else {
                      setState(() {
                        lockout = outcome.holdOff;
                        lockoutMessage = outcome.message;
                      });
                    }
                    break;
                  case SignInKind.invalidCredentials:
                  case SignInKind.other:
                    ScaffoldMessenger.of(context)
                      ..removeCurrentSnackBar()
                      ..showSnackBar(
                        snackBarError(outcome.message),
                      );
                    break;
                }
              }
            },
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
            ),
            child: (isSubmitLoading)
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(color: Colors.white),
                  )
                : Text(tr("Sign In")),
          ),
        ],
      ),
    );
  }
}
