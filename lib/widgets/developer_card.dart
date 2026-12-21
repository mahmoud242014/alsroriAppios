import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../utilities/external_link.dart';

/// The developer entry in the account menu: his photo in the row, and a small card behind it.
///
/// The card is the whole point of the row: it says who made the app and taps through to his own
/// Instagram. The link leaves the app on purpose, so it opens in the browser and the app is still
/// there when he comes back. There is no site page for this and never will be.
const String developerName = 'Developer Mahmoud Ali';
const String developerInstagram = 'https://www.instagram.com/mahm0ud_3li';

const String developerIconAsset = 'assets/images/developer/developer_icon.png';
const String developerCardAsset = 'assets/images/developer/developer_card.png';

Future<void> showDeveloperCard(BuildContext context) => showDialog<void>(
      context: context,
      barrierColor: const Color(0x8C0F172A),
      builder: (c) => const _DeveloperCard(),
    );

class _DeveloperCard extends StatelessWidget {
  const _DeveloperCard();

  Future<void> _open() async {
    final uri = Uri.parse(developerInstagram);
    /* the launcher is the app's one way out, and a phone with no browser is the only failure that
       leaves the card sitting there */
    await externalLauncher(uri);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 48),
      child: GestureDetector(
        key: const ValueKey('developer_card'),
        onTap: _open,
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
          decoration: BoxDecoration(
            color: const Color(0xFF242526),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF3A3B3C)),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.asset(
                developerCardAsset,
                width: 92,
                height: 92,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.medium,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              developerName,
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: Color(0xFFE4E6EB), fontSize: 15, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.camera_alt_outlined, color: Color(0xFFB0B3B8), size: 15),
              const SizedBox(width: 6),
              Text(
                tr('Instagram'),
                style: const TextStyle(color: Color(0xFFB0B3B8), fontSize: 12.5),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
