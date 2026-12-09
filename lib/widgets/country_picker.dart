import 'dart:ui' as ui show TextDirection;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../utilities/countries.dart';
import '../utilities/language_flag.dart';

/// The site's flag images, the same 24x16 PNGs its own country picker draws.
const String kSiteFlagBase = 'https://flagcdn.com/w40';

/// The site's flag image for a country code.
String siteFlagUrl(String code) => '$kSiteFlagBase/${code.trim().toLowerCase()}.png';

/// How a country's flag image is drawn. The app always draws the site's image; a render
/// test swaps in a fixed stand-in so its golden never depends on the network.
Widget Function(String url, double width, double height) countryFlagImage = siteFlagImage;

/// The site's flag image, drawn the way its own picker draws it.
Widget siteFlagImage(String url, double width, double height) => CachedNetworkImage(
      imageUrl: url,
      width: width,
      height: height,
      fit: BoxFit.cover,
      fadeInDuration: Duration.zero,
      placeholder: (_, __) => flagPlaceholder(width, height),
      errorWidget: (_, __, ___) => flagPlaceholder(width, height),
    );

/// The flag for a country, drawn the way the site draws it: Egypt from the bundled
/// vector so it never waits on the network, and every other country from the site's own
/// flag image.
///
/// The phone's emoji font is deliberately not used: on a stock Android phone it carries
/// no flag glyphs and draws two letters where a flag belongs.
Widget countryFlag(String code, {double width = 24, double height = 16}) {
  final c = code.trim().toUpperCase();
  if (c == 'EG') {
    return SvgPicture.asset(
      arabicFlagAsset,
      width: width,
      height: height,
      key: const Key('country_flag_EG'),
      semanticsLabel: 'Egypt',
    );
  }
  final image = countryFlagImage(siteFlagUrl(c), width, height);
  return KeyedSubtree(key: Key('country_flag_$c'), child: image);
}

/// What a flag slot shows before its image arrives, and if it never does: an empty slot,
/// never a substitute made of letters.
Widget flagPlaceholder(double width, double height) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: const Color(0x1A000000),
        borderRadius: BorderRadius.circular(2),
      ),
    );

/// The dial code chip the signup screen shows next to the phone field: flag and code
/// ready without touching anything, and a tap to change it.
class CountryPickerButton extends StatelessWidget {
  const CountryPickerButton({
    super.key,
    required this.country,
    required this.onChanged,
    this.countries = kPhoneCountries,
  });

  final AppCountry country;
  final List<AppCountry> countries;
  final ValueChanged<AppCountry> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: '${tr('Country')} ${country.dial}',
      child: InkWell(
        key: const Key('signup_country'),
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final picked = await showCountryPicker(context, country, countries: countries);
          if (picked != null && picked.code != country.code) onChanged(picked);
        },
        child: Container(
          height: 56,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            border: Border.all(color: theme.dividerColor),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              countryFlag(country.code),
              const SizedBox(width: 8),
              /* a dial code is always written left to right, even in Arabic */
              Directionality(
                textDirection: ui.TextDirection.ltr,
                child: Text(country.dial, style: theme.textTheme.bodyLarge),
              ),
              const Icon(Icons.arrow_drop_down, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

/// The site's own country list, in a sheet, with the current one marked.
Future<AppCountry?> showCountryPicker(BuildContext context, AppCountry current,
    {List<AppCountry> countries = kPhoneCountries}) {
  final arabic = Localizations.localeOf(context).languageCode == 'ar';
  return showModalBottomSheet<AppCountry>(
    context: context,
    isScrollControlled: true,
    builder: (context) {
      final theme = Theme.of(context);
      return SafeArea(
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.7,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Row(
                  children: [
                    Text(tr('Country'), style: theme.textTheme.titleMedium),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  key: const Key('country_picker_list'),
                  itemCount: countries.length,
                  itemBuilder: (context, i) {
                    final country = countries[i];
                    final selected = country.code == current.code;
                    return ListTile(
                      key: Key('country_row_${country.code}'),
                      leading: countryFlag(country.code),
                      title: Text(country.name(arabic)),
                      trailing: Directionality(
                        textDirection: ui.TextDirection.ltr,
                        child: Text(
                          country.dial,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                      selected: selected,
                      onTap: () => Navigator.of(context).pop(country),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
