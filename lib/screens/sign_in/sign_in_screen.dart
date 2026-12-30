import 'package:flutter/material.dart';

// Import Third Party Packages
import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Import App Files
import '../../common/config.dart';
import '../../routes/router.gr.dart';
import '../../providers/system_provider.dart';
import '../../widgets/divider_text.dart';
import '../../widgets/language_selection_dialog.dart';
import '../../utilities/functions.dart';
import '../../widgets/auth_field.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/google_sign_in_button.dart';
import '../../widgets/social_login_button.dart';
import '../../utilities/google_auth.dart' show googleSignInReady;
import 'components/sign_in_form.dart';
import '../../utilities/feature_switches.dart';

@RoutePage()
class SignInScreen extends StatelessWidget {
  static const routeName = '/signin';

  const SignInScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      /* no title here: the wordmark and the heading already say which screen this is, and a third
         "Sign In" in the bar reads like a mistake */
      appBar: AppBar(
        actions: [
          const ThemeToggleButton(),
          IconButton(
            onPressed: () {
              showDialog(
                context: context,
                builder: (_) => const LanguageSelectionDialog(),
              );
            },
            icon: const Icon(Icons.translate),
          ),
        ],
      ),
      body: _Body(),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final $system = ref.watch(systemProvider);
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight - 24),
          child: IntrinsicHeight(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(height: 20),
            /* the same wordmark the feed header, the splash and the loading screen draw, which is
               generated from the site's own logo file */
            const BrandLogo(height: 64),
            const SizedBox(height: 18),
            Text(
              tr("Sign In to your Account"),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              tr("Welcome back! please enter your details"),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                height: 1.4,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            /* the form sits on its own surface so the two paths, the fields and the button read as
               one thing instead of floating on the page background */
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Theme(
                data: Theme.of(context).copyWith(inputDecorationTheme: authInputDecorationTheme()),
                child: SignInForm(),
              ),
            ),
            /* The Google door sits straight under the form, which is where the site puts it
               inside the same sign-in block. It follows the site's own google_login_enabled
               switch and nothing else: the site draws it with social_login_enabled off, so
               gating it behind the social block (and behind a config flag that was never set)
               is what kept a finished flow off the screen. */
            if (isTrue($system['google_login_enabled']) && googleSignInReady) ...[
              const SizedBox(height: 12),
              const GoogleSignInButton(),
            ],
            const SizedBox(height: 12),
            (socialLoginEnabled &&
                    isTrue($system['social_login_enabled']) &&
                    (isTrue($system['facebook_login_enabled']) ||
                        (isTrue($system['google_login_enabled']) && googleSignInReady) ||
                        isTrue($system['twitter_login_enabled']) ||
                        isTrue($system['linkedin_login_enabled']) ||
                        isTrue($system['vk_login_enabled']) ||
                        isTrue($system['wordpress_login_enabled'])))
                /* The five social buttons drew whenever the site's flags were on, and every one of
                   them had an empty onTap: a member tapped "Sign in with Facebook" and nothing
                   happened. A control that does nothing is hidden until it does something. */
                ? (kSocialLoginShipped
                    ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      DividerText(tr("OR")),
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          // Facebook login
                          (isTrue($system['facebook_login_enabled']))
                              ? Column(
                                  children: [
                                    SocialLoginButton(
                                      text: tr('Sign in with Facebook'),
                                      image: 'assets/images/icons/social/facebook.svg',
                                      onTap: () {},
                                    ),
                                    SizedBox(height: 15),
                                  ],
                                )
                              : const SizedBox(height: 0),
                          // Twitter login
                          (isTrue($system['twitter_login_enabled']))
                              ? Column(
                                  children: [
                                    SocialLoginButton(
                                      text: tr('Sign in with X'),
                                      image: 'assets/images/icons/social/twitter.svg',
                                      onTap: () {},
                                    ),
                                    SizedBox(height: 15),
                                  ],
                                )
                              : const SizedBox(height: 0),
                          // LinkedIn login
                          (isTrue($system['linkedin_login_enabled']))
                              ? Column(
                                  children: [
                                    SocialLoginButton(
                                      text: tr('Sign in with LinkedIn'),
                                      image: 'assets/images/icons/social/linkedin.svg',
                                      onTap: () {},
                                    ),
                                    SizedBox(height: 15),
                                  ],
                                )
                              : const SizedBox(height: 0),
                          // VK login
                          (isTrue($system['vk_login_enabled']))
                              ? Column(
                                  children: [
                                    SocialLoginButton(
                                      text: tr('Sign in with VK'),
                                      image: 'assets/images/icons/social/vk.svg',
                                      onTap: () {},
                                    ),
                                    SizedBox(height: 15),
                                  ],
                                )
                              : const SizedBox(height: 0),
                          // WordPress login
                          (isTrue($system['wordpress_login_enabled']))
                              ? Column(
                                  children: [
                                    SocialLoginButton(
                                      text: tr('Sign in with WordPress'),
                                      image: 'assets/images/icons/social/wordpress.svg',
                                      onTap: () {},
                                    ),
                                    SizedBox(height: 15),
                                  ],
                                )
                              : const SizedBox(height: 0),
                        ],
                      ),
                    ],
                  )
                    : const SizedBox(height: 0))
                : const SizedBox(height: 0),
            (isTrue($system['registration_enabled']))
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(tr("Don't have an account?")),
                      TextButton(
                        onPressed: () {
                          context.router.push(const SignUpRoute());
                        },
                        child: Text(tr("Sign Up!")),
                      ),
                    ],
                  )
                : const SizedBox(height: 0),
            const SizedBox(height: 12),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }
}
