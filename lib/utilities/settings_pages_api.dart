import 'functions.dart';

/// The three settings pages the site keeps as its own forms and the app had no screen for:
/// membership, market and funding.
///
/// Each is one route under `feed/settings/`. The shape the site answers with is read here as
/// key/value rows instead of being guessed per page: a settings page is a list of labelled values,
/// and the site's own labels are what a member should read. Nothing here writes. A settings page
/// whose fields the app has not been given by the site is shown, not edited: a wrong write to the
/// membership page is a wrong write to money.
class SettingsPage {
  const SettingsPage({required this.route, required this.title});

  final String route;

  /// The key this page's title is translated from.
  final String title;

  static const membership = SettingsPage(route: 'feed/settings/membership', title: 'Membership');
  static const market = SettingsPage(route: 'feed/settings/market', title: 'Market');
  static const funding = SettingsPage(route: 'feed/settings/funding', title: 'Funding');

  static const all = <SettingsPage>[membership, market, funding];
}

/// One line on the page: the site's own label and what it says.
class SettingsRow {
  const SettingsRow(this.label, this.value);

  final String label;
  final String value;

  bool get isBlank => label.trim().isEmpty && value.trim().isEmpty;
}

/// A titled group of rows.
class SettingsSection {
  const SettingsSection(this.title, this.rows);

  final String title;
  final List<SettingsRow> rows;

  bool get isEmpty => rows.every((r) => r.isBlank);
}

/// Replaceable in tests: the GET behind every one of these pages.
Future<Map<String, dynamic>> Function(String path, Map<String, String> query) settingsPageGet =
    (path, query) => sendAPIRequest(path, queryParameters: query);

/// The page's payload, or null when the site refused or answered nothing usable.
Map<String, dynamic>? settingsPageData(Map<String, dynamic> response) {
  if (response['statusCode'] != 200) return null;
  final body = response['body'];
  if (body is! Map) return null;
  final map = Map<String, dynamic>.from(body);
  if ('${map['status'] ?? ''}'.toLowerCase() == 'error') return null;
  final data = map['data'];
  return data is Map ? Map<String, dynamic>.from(data) : null;
}

/// The site's refusal in its own words, when it gave one.
String settingsPageRefusal(Map<String, dynamic> response) {
  final body = response['body'];
  if (body is! Map) return '';
  return '${body['message'] ?? ''}'.trim();
}

String _human(String key) => key
    .replaceAll(RegExp(r'[_\-]+'), ' ')
    .replaceAllMapped(RegExp(r'^([a-z])'), (m) => m.group(1)!.toUpperCase());

/// A row's own name, when the site gives it one.
String _labelOf(Map item, String fallback) {
  for (final key in const ['name', 'title', 'label']) {
    final value = item[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
  }
  return fallback;
}

/// Everything else a row carries, on one line.
String _restOf(Map item) => item.entries
    .where((e) => e.value is! Map && e.value is! List && !const ['name', 'title', 'label'].contains('${e.key}'))
    .map((e) => _value(e.value))
    .where((v) => v.isNotEmpty)
    .join(' · ');

String _value(Object? raw) {
  if (raw == null) return '';
  if (raw is bool) return raw ? '✓' : '—';
  if (raw is num) return raw.toString();
  if (raw is String) return raw;
  if (raw is List) {
    return raw.map(_value).where((v) => v.isNotEmpty).join(' · ');
  }
  return '';
}

/// The payload as sections of rows, without inventing a shape per page.
///
/// A map of scalars becomes one section; a list of maps becomes a section whose rows are the
/// values that list carries; a nested map becomes its own section. Anything the app cannot read as
/// a row is left out rather than drawn as a broken line.
List<SettingsSection> settingsPageSections(Map<String, dynamic> data) {
  final sections = <SettingsSection>[];

  void addMap(String title, Map map) {
    final rows = <SettingsRow>[];
    for (final entry in map.entries) {
      final key = entry.key.toString();
      final value = entry.value;
      if (value is Map) {
        addMap(_human(key), value);
        continue;
      }
      if (value is List && value.isNotEmpty && value.first is Map) {
        for (final item in value.whereType<Map>()) {
          rows.add(SettingsRow(_human(_labelOf(item, key)), _restOf(item)));
        }
        continue;
      }
      final text = _value(value);
      if (text.isEmpty) continue;
      rows.add(SettingsRow(_human(key), text));
    }
    if (rows.any((r) => !r.isBlank)) sections.add(SettingsSection(title, rows));
  }

  for (final entry in data.entries) {
    final key = entry.key.toString();
    final value = entry.value;
    if (value is Map) {
      addMap(_human(key), value);
    } else if (value is List && value.isNotEmpty && value.first is Map) {
      final rows = <SettingsRow>[];
      for (final item in value.whereType<Map>()) {
        rows.add(SettingsRow(_human(_labelOf(item, key)), _restOf(item)));
      }
      if (rows.any((r) => !r.isBlank)) sections.add(SettingsSection(_human(key), rows));
    } else {
      final text = _value(value);
      if (text.isNotEmpty) sections.add(SettingsSection(_human(key), [SettingsRow(_human(key), text)]));
    }
  }
  return sections;
}

/// Read one page. The caller shows the refusal in the site's own words.
Future<({List<SettingsSection> sections, String? said})> loadSettingsPage(SettingsPage page) async {
  final response = await settingsPageGet(page.route, const {});
  final data = settingsPageData(response);
  if (data == null) {
    final said = settingsPageRefusal(response);
    return (sections: const <SettingsSection>[], said: said.isEmpty ? null : said);
  }
  return (sections: settingsPageSections(data), said: null);
}
