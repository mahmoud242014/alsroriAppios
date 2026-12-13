import 'package:flutter/material.dart';

// Import Third Party Packages
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter_svg/flutter_svg.dart';

// Import App Files
import '../../providers/app_provider.dart';
import '../../utilities/functions.dart';

@RoutePage()
class PackagesScreen extends StatelessWidget {
  static const routeName = '/packages';

  const PackagesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr("Pro Packages")),
      ),
      body: _Body(),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(height: 100),
            SvgPicture.asset(
              "assets/images/packages.svg",
              width: 300,
            ),
            SizedBox(height: 40),
            Text(
              tr("Choose the Plan That's Right for You"),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            SizedBox(height: 40),
            /* nothing to sell yet, so nothing to tap: the site has no plans configured, and a
               button that leaves the app to show an empty page is worse than saying so here */
            Container(
              key: const ValueKey('packages-empty'),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(children: [
                Icon(Icons.workspace_premium_outlined,
                    size: 34, color: Theme.of(context).colorScheme.outline),
                const SizedBox(height: 10),
                Text(
                  tr('No plans are available at the moment.'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 15),
                ),
              ]),
            ),
            SizedBox(height: 14),
            // refersh button
            TextButton(
              onPressed: () async {
                // ignore: unused_result
                await ref.refresh(appProvider.future);
                goHome(ref, context: context);
              },
              child: Text(tr("I updated my plan")),
            ),
          ],
        ),
      ),
    );
  }
}
