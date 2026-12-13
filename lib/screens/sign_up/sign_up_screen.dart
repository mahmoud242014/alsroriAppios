import 'package:flutter/material.dart';

// Import Third Party Packages
import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';

// Import App Files
import '../../routes/router.gr.dart';
import '../../widgets/auth_field.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/language_selection_dialog.dart';
import 'components/sign_up_form.dart';

@RoutePage()
class SignUpScreen extends StatelessWidget {
  static const routeName = '/signup';

  const SignUpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      /* no title here: the wordmark and the heading already say which screen this is */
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

class _Body extends StatelessWidget {
  const _Body();

  @override
  Widget build(BuildContext context) {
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
            const SizedBox(height: 12),
            /* the same wordmark the sign-in page carries: the two screens are the same first
               impression, so one of them must not open bare */
            const BrandLogo(height: 56),
            const SizedBox(height: 14),
            Text(
              tr("Create a new account"),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              tr("It takes a minute and it is free"),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                height: 1.4,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 22),
            Theme(
              data: Theme.of(context).copyWith(inputDecorationTheme: authInputDecorationTheme()),
              child: SignUpForm(),
            ),
            /* and the way back, for someone who landed here and already has an account */
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(tr('Already have an account?')),
                TextButton(
                  key: const Key('signup_to_signin'),
                  onPressed: () => context.router.push(const SignInRoute()),
                  child: Text(tr('Sign In!')),
                ),
              ],
            ),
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
