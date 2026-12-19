import 'functions.dart' show sendAPIRequest;

/// The site's market cart, its address book and its checkout, as the site itself calls them.
///
/// Two rules hold everywhere in here:
/// * the price is the site's. Every row carries `price_formatted` and the cart carries
///   `total_formatted`, and the app prints those strings - it never adds up a total of its own,
///   because the site prices the cart with the same call its own page uses.
/// * a refusal is the site's words. `message` goes to the screen unchanged; inventing a sentence
///   for a refusal is how a person is told the wrong thing.

/// One line of the cart, exactly as the site sends it.
class CartLine {
  final String postId;
  final String name;
  final String priceFormatted;
  final int quantity;
  final String lineTotalFormatted;
  final int stock;
  final bool available;
  final bool isDigital;
  final String condition;
  final String sellerId;
  final String currency;
  final String currencySymbol;
  final String photo;
  final String url;

  const CartLine({
    required this.postId,
    required this.name,
    required this.priceFormatted,
    required this.quantity,
    required this.lineTotalFormatted,
    required this.stock,
    required this.available,
    required this.isDigital,
    required this.condition,
    required this.sellerId,
    required this.currency,
    required this.currencySymbol,
    required this.photo,
    required this.url,
  });

  factory CartLine.from(Map m) => CartLine(
        postId: _s(m['post_id']),
        name: _s(m['name']),
        priceFormatted: _s(m['price_formatted']),
        quantity: _i(m['quantity']),
        lineTotalFormatted: _s(m['line_total_formatted']),
        stock: _i(m['stock']),
        available: m['available'] != false,
        isDigital: _b(m['is_digital']),
        condition: _s(m['condition']),
        sellerId: _s(m['seller_id']),
        currency: _s(m['currency']),
        currencySymbol: _s(m['currency_symbol']),
        photo: _s(m['photo']),
        url: _s(m['url']),
      );

  bool get canIncrease => available && (stock <= 0 || quantity < stock);
  bool get canDecrease => quantity > 1;
}

/// The whole cart: its lines, the count the dock shows and the total the site priced.
class Cart {
  final List<CartLine> lines;
  final int count;
  final String totalFormatted;

  const Cart({required this.lines, required this.count, required this.totalFormatted});

  factory Cart.from(Map data) => Cart(
        lines: [
          for (final r in (data['items'] as List? ?? const []))
            if (r is Map) CartLine.from(r)
        ],
        count: _i(data['count']),
        totalFormatted: _s(data['total_formatted']),
      );

  bool get isEmpty => lines.isEmpty;
}

/// One saved address, with the six fields the site's form posts.
class MarketAddress {
  final String id;
  final String title;

  /// The country as the site prints it - «مصر», not «EG».
  final String country;

  /// The ISO code the site stores and an edit posts back.
  final String countryCode;
  final String city;
  final String zipCode;
  final String phone;
  final String address;

  const MarketAddress({
    required this.id,
    required this.title,
    required this.country,
    required this.countryCode,
    required this.city,
    required this.zipCode,
    required this.phone,
    required this.address,
  });

  /// The site answers an address with the street under `details` and the country as the Arabic
  /// name, with the ISO code beside it in `country_raw`. Both are read the way the site sends them,
  /// and the code is what an edit posts back - posting the Arabic name would be a different value.
  factory MarketAddress.from(Map m) => MarketAddress(
        id: _s(m['address_id'] ?? m['id']),
        title: _s(m['title']),
        /* the site sends the Arabic name in `country` and the code in `country_raw`; a person
           reads the name, and an edit sends the code back */
        country: _s(m['country']),
        countryCode: _s(m['country_raw'] ?? m['country']),
        city: _s(m['city']),
        zipCode: _s(m['zip_code']),
        phone: _s(m['phone']),
        address: _s(m['details'] ?? m['address']),
      );

  /// What a person reads under the title: the street, the city, the country.
  String get line => [address, city, country].where((p) => p.trim().isNotEmpty).join(' - ');

  Map<String, String> get fields => {
        'title': title,
        'country': countryCode,
        'city': city,
        'zip_code': zipCode,
        'phone': phone,
        'address': address,
      };
}

/// What the checkout answered: the orders it made and whether money is still owed.
class CheckoutResult {
  final String collectionId;
  final List<String> orderIds;
  final String totalFormatted;
  final bool paymentRequired;
  final Map payment;

  const CheckoutResult({
    required this.collectionId,
    required this.orderIds,
    required this.totalFormatted,
    required this.paymentRequired,
    required this.payment,
  });

  factory CheckoutResult.from(Map data) => CheckoutResult(
        collectionId: _s(data['orders_collection_id']),
        orderIds: [
          for (final id in (data['order_ids'] as List? ?? const [])) _s(id)
        ],
        totalFormatted: _s(data['total_formatted']),
        paymentRequired: _b(data['payment_required']),
        payment: data['payment'] is Map ? data['payment'] as Map : const {},
      );
}

/// Paying a collection from the wallet: the site debits the balance and marks the orders paid in
/// one call, and answers with the numbers it actually moved.
class WalletPayment {
  final String collectionId;
  final List<String> orderIds;
  final String paidFormatted;
  final String balanceFormatted;

  const WalletPayment({
    required this.collectionId,
    required this.orderIds,
    required this.paidFormatted,
    required this.balanceFormatted,
  });

  factory WalletPayment.from(Map data) => WalletPayment(
        collectionId: _s(data['orders_collection_id']),
        orderIds: [for (final id in (data['order_ids'] as List? ?? const [])) _s(id)],
        paidFormatted: _s(data['paid_formatted']),
        balanceFormatted: _s(data['balance_formatted']),
      );
}

/// A refusal from the site, in its own words. [status] is the HTTP code when there was one.
class MarketRefused implements Exception {
  final String message;
  final int status;
  const MarketRefused(this.message, {this.status = 0});
  @override
  String toString() => message;
}

/// One request to the site. Injected so every screen can be tested without a network.
typedef MarketCall = Future<Map<String, dynamic>> Function(
  String path, {
  Map<String, dynamic>? body,
});

Future<Map<String, dynamic>> marketCall(String path, {Map<String, dynamic>? body}) =>
    sendAPIRequest('market/$path',
        method: body == null ? 'GET' : 'POST', body: body);

/// The site's answer, or its refusal in words.
///
/// The address routes answer `data` as a bare list, the cart and checkout as an object, so both
/// shapes are accepted here rather than each caller guessing.
dynamic _payloadOf(Map<String, dynamic> answer) {
  final code = answer['statusCode'];
  final body = answer['body'];
  final said = body is Map
      ? (body['message'] ?? body['error'] ?? '').toString().trim()
      : '';
  if (code is int && code != 200) {
    throw MarketRefused(said.isEmpty ? 'HTTP $code' : said, status: code);
  }
  if (body is! Map) throw const MarketRefused('');
  final data = body['data'];
  if (data is Map || data is List) return data;
  throw MarketRefused(said);
}

Map<String, dynamic> _dataOf(Map<String, dynamic> answer) {
  final code = answer['statusCode'];
  final body = answer['body'];
  final said = body is Map
      ? (body['message'] ?? body['error'] ?? '').toString().trim()
      : '';
  final data = _payloadOf(answer);
  if (data is Map) return Map<String, dynamic>.from(data);
  /* a list where the cart expects an object: wrap it so the row readers still work */
  if (data is List) return <String, dynamic>{'items': data};
  throw MarketRefused(said);
}

class MarketCartApi {
  MarketCartApi({MarketCall? call, Future<Map<String, dynamic>> Function()? wallet})
      : _call = call ?? marketCall,
        _wallet = wallet ?? _walletCall;
  final MarketCall _call;
  final Future<Map<String, dynamic>> Function() _wallet;

  Future<Cart> cart() async => Cart.from(_dataOf(await _call('cart')));

  Future<Cart> add(String postId) async =>
      Cart.from(_dataOf(await _call('cart/add', body: {'post_id': postId})));

  Future<Cart> update(String postId, int quantity) async => Cart.from(
      _dataOf(await _call('cart/update', body: {'post_id': postId, 'quantity': '$quantity'})));

  Future<Cart> remove(String postId) async =>
      Cart.from(_dataOf(await _call('cart/remove', body: {'post_id': postId})));

  Future<List<MarketAddress>> addresses() async => _addresses(_payloadOf(await _call('addresses')));

  Future<List<MarketAddress>> insertAddress(Map<String, String> fields) async =>
      _addresses(_payloadOf(await _call('address/insert', body: fields)));

  Future<List<MarketAddress>> updateAddress(String id, Map<String, String> fields) async =>
      _addresses(_payloadOf(await _call('address/update', body: {'address_id': id, ...fields})));

  Future<List<MarketAddress>> deleteAddress(String id) async =>
      _addresses(_payloadOf(await _call('address/delete', body: {'address_id': id})));

  Future<CheckoutResult> checkout(String addressId) async =>
      CheckoutResult.from(_dataOf(await _call('checkout', body: {'address_id': addressId})));

  /// Pays the collection from the wallet. The site moves the money and marks the orders paid.
  Future<WalletPayment> payWithWallet(String collectionId) async => WalletPayment.from(
      _dataOf(await _call('pay-with-wallet', body: {'orders_collection_id': collectionId})));

  /// The buyer's balance as the site prints it, for the screen that asks them to pay.
  Future<String> balance() async {
    final answer = await _wallet();
    final body = answer['body'];
    if (body is! Map) return '';
    final data = body['data'];
    if (data is! Map) return '';
    final wallet = data['wallet'];
    if (wallet is Map) return _s(wallet['balance_formatted']);
    return _s(data['balance_formatted']);
  }

  List<MarketAddress> _addresses(dynamic data) {
    final raw = data is List
        ? data
        : data is Map
            ? (data['addresses'] ?? data['items'] ?? data['data'] ?? const [])
            : const [];
    return [
      for (final a in (raw is List ? raw : const []))
        if (a is Map) MarketAddress.from(a)
    ];
  }
}

String _s(dynamic v) => v == null ? '' : v.toString();
int _i(dynamic v) => v is num ? v.toInt() : (int.tryParse('$v'.trim()) ?? 0);
bool _b(dynamic v) => v == true || v == 1 || v == '1';

Future<Map<String, dynamic>> _walletCall() => sendAPIRequest('feed/wallet');
