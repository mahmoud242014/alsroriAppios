import 'dart:io' show Platform;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

// Import Third Party Packages
import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Import App Files
import '../../../routes/router.gr.dart';
import '../../../utilities/accounts.dart';
import '../../../utilities/signin_outcome.dart';
import '../../../utilities/countries.dart';
import '../../../utilities/phone_number.dart';
import '../../../widgets/auth_field.dart';
import '../../../widgets/country_picker.dart';
import '../../../widgets/lockout_notice.dart';
import '../../../widgets/sign_in_attempts_hint.dart';
import '../../../providers/user_provider.dart';
import '../../../utilities/functions.dart';
import '../../../widgets/snackbar.dart';

/// The sign-in call itself, replaceable in tests so the form can be driven without the network.
Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> body) signInRequest =
    (path, body) => sendAPIRequest(path, method: 'POST', body: body);

/// The device details the site records with a sign-in. Replaceable in tests, where the device
/// plugins are not present.
Future<Map<String, dynamic>> Function() signInDeviceInfo = getDeviceInfo;

class SignInForm extends ConsumerStatefulWidget {
  const SignInForm({super.key});

  @override
  ConsumerState<SignInForm> createState() => _SignInFormState();
}

class _SignInFormState extends ConsumerState<SignInForm> {
  final formKey = GlobalKey<FormState>();
  final usernameEmailController = TextEditingController();
  final passwordController = TextEditingController();
  final phoneController = TextEditingController();
  /* The country is a picker, not a typed dial code: the box shows the flag and the code, and a
     tap opens the same list the signup screen uses. Egypt is the default. */
  AppCountry signinCountry = kDefaultCountry;
  /* which path he is on: the account he was given, or his phone number */
  bool byPhone = false;
  bool isPasswordObscure = true;
  bool isSubmitLoading = false;
  // set only when the site says the account is locked out; the button waits it out
  Duration? lockout;
  String lockoutMessage = '';
  // the site counts wrong passwords and locks the account after the fifth one; this only mirrors
  // that count to warn before it happens, and a successful sign-in clears it
  int wrongAttempts = 0;
  /* The site answers a bad credential in English, and a snackbar is gone before it is read. This is
     the same refusal in the app's own Arabic, kept on the screen until the next attempt. */
  String? inlineError;

  String get _wrongCredentialMessage {
    if (byPhone) {
      return tr('The password or the phone number is incorrect. Check both and try again.');
    }
    return tr('The password, or the email or username, is incorrect. Check both and try again.');
  }

  @override
  void dispose() {
    super.dispose();
    usernameEmailController.dispose();
    passwordController.dispose();
    phoneController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: formKey,
      child: Column(
        children: [
          /* The site has its own phone path: a number that matches no account is
             refused there rather than retried as a username, so the app offers
             the two as separate paths instead of guessing from what he typed. */
          SegmentedButton<bool>(
            key: const Key('signin_mode'),
            segments: [
              ButtonSegment(
                value: false,
                icon: const Icon(Icons.person_outline, size: 18),
                label: Text(tr('Account'), key: const Key('signin_mode_account')),
              ),
              ButtonSegment(
                value: true,
                icon: const Icon(Icons.phone_iphone, size: 18),
                label: Text(tr('Phone'), key: const Key('signin_mode_phone')),
              ),
            ],
            selected: {byPhone},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => byPhone = s.first),
          ),
          const SizedBox(height: 16),
          if (!byPhone)
            // Username or Email
            TextFormField(
              controller: usernameEmailController,
              keyboardType: TextInputType.emailAddress,
              decoration: authFieldDecoration(tr("Email or Username")),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return tr("Enter valid email or username");
                }
                return null;
              },
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CountryPickerButton(
                  key: const Key('signin_dial_code'),
                  country: signinCountry,
                  onChanged: (country) => setState(() => signinCountry = country),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    key: const Key('signin_phone'),
                    controller: phoneController,
                    keyboardType: TextInputType.phone,
                    textDirection: ui.TextDirection.ltr,
                    decoration: authFieldDecoration(tr('Phone number')),
                    validator: (value) {
                      final national = nationalDigits(value ?? '',
                          dialCode: signinCountry.dial);
                      if (national.length < 7) {
                        return tr("Enter a valid phone number");
                      }
                      return null;
                    },
                  ),
                ),
              ],
            ),
          const SizedBox(height: 20),
          // Password
          TextFormField(
            controller: passwordController,
            obscureText: isPasswordObscure,
            decoration: authFieldDecoration(
              tr("Password"),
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
          // Tries left before the site locks the account out
          if (wrongAttempts >= 2 && lockout == null)
            SignInAttemptsHint(triesLeft: 5 - wrongAttempts),
          // A locked-out account waits here instead of hammering the sign-in route
          if (lockout != null)
            LockoutNotice(
              remaining: lockout!,
              message: lockoutMessage,
              onFinished: () {
                if (mounted) setState(() => lockout = null);
              },
            ),
          // The refusal, in Arabic, where it stays until the next attempt
          if (inlineError != null)
            Container(
              key: const Key('signin_inline_error'),
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(children: [
                Icon(Icons.error_outline,
                    size: 18, color: Theme.of(context).colorScheme.onErrorContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(inlineError!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.onErrorContainer)),
                ),
              ]),
            ),
          // Submit
          ElevatedButton(
            key: const Key('signin_submit'),
            onPressed: (lockout != null)
                ? null
                : () async {
              if (isSubmitLoading) return;
              if (formKey.currentState!.validate()) {
                setState(() {
                  isSubmitLoading = true;
                  inlineError = null;
                });
                // connect to the server
                final deviceInfo = await signInDeviceInfo();
                final response = await signInRequest(
                  'auth/signin',
                  {
                    /* The site's sign-in reads username_email and password, nothing else: it finds
                       a phone inside username_email itself (digits with an optional + or 00, 7 to
                       16 digits) and drops a leading 0. So the phone tab sends the number in
                       international shape, +<dial><national>, and no separate dial-code,
                       national-number or login_by_phone field, which that route never reads. */
                    "username_email": byPhone
                        ? signupPhoneFields(signinCountry, phoneController.text)['phone'] ?? ''
                        : usernameEmailController.text,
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
                    wrongAttempts = 0;
                    // save the account; another signed-in account keeps its own token
                    await addAccount(
                      user: Map<String, dynamic>.from(response['body']['data']['user']),
                      token: response['body']['data']['token'],
                    );
                    ref.read(userProvider.notifier).set(response['body']['data']['user']);
                    goHome(ref, context: context);
                    break;
                  case SignInKind.twoFactor:
                    wrongAttempts = 0;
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
                    // the site counts these; the fifth one starts the lockout, so warn before it
                    setState(() {
                      wrongAttempts += 1;
                      inlineError = _wrongCredentialMessage;
                    });
                    break;
                  case SignInKind.other:
                    setState(() => inlineError = tr(
                        'Could not sign you in. Check your connection and try again.'));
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
