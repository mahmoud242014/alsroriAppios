import 'functions.dart';

/// One row of the site's own country list (GET app/countries), the list the site's ad form uses.
///
/// The ids are strings on the wire ("62" for Egypt) and are sent back the same way in
/// `audience_countries`; comparing them as numbers would drop the leading zero some of them carry.
class AdsCountry {
  final String id;
  final String name;
  final String nameAr;
  final int order;
  const AdsCountry({required this.id, required this.name, required this.nameAr, required this.order});

  String label(bool arabic) => arabic && nameAr.isNotEmpty ? nameAr : name;
}

/// Test seam. Replaceable in tests.
Future<Map<String, dynamic>> Function(String path) adsCountriesFetcher = (path) => sendAPIRequest(path, isAuth: false);

/// Reads the list: only the rows the site marks enabled, in the site's own order.
Future<List<AdsCountry>> fetchAdsCountries() async {
  final response = await adsCountriesFetcher('app/countries');
  final body = response['body'];
  final data = body is Map ? body['data'] : null;
  final rows = data is List ? data : (data is Map && data['countries'] is List ? data['countries'] as List : const []);
  final out = <AdsCountry>[];
  for (final row in rows) {
    if (row is! Map) continue;
    final enabled = row['enabled'];
    if (enabled != null && '$enabled' != '1' && '$enabled' != 'true') continue;
    final id = '${row['country_id'] ?? row['id'] ?? ''}'.trim();
    if (id.isEmpty) continue;
    final name = '${row['country_name'] ?? row['name'] ?? row['country_code'] ?? id}'.trim();
    final nameAr = '${row['country_name_ar'] ?? row['name_ar'] ?? ''}'.trim();
    final order = int.tryParse('${row['country_order'] ?? row['order'] ?? 0}') ?? 0;
    out.add(AdsCountry(id: id, name: name, nameAr: nameAr, order: order));
  }
  out.sort((a, b) => a.order.compareTo(b.order));
  return out;
}
