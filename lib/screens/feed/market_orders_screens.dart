import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';

import '../../utilities/functions.dart';
import '../../utilities/money_text.dart';
import '../../utilities/status_text.dart';
import '../../widgets/acting_page_bar.dart';

/// The viewer's own orders and sales, read from the site API instead of the site's page in a
/// WebView: a WebView cannot establish a session there, so the old rows sat on the splash screen.
///
/// Seams for tests, so a fixture can stand in for the network.
Future<Map<String, dynamic>> Function(Map<String, String> query)? marketOrdersFetcher;
Future<Map<String, dynamic>> Function(Map<String, String> query)? marketSalesFetcher;
Future<Map<String, dynamic>> Function(String id)? marketOrderFetcher;

Map<String, dynamic> _bodyOf(Map<String, dynamic> response) {
  final b = response['body'];
  return b is Map ? Map<String, dynamic>.from(b) : <String, dynamic>{};
}

String _s(dynamic v) => v == null ? '' : v.toString();

/// One row of an order list. Field names are read defensively: the row is the site's own order
/// record, and a line whose field is absent is hidden rather than printed with a wrong label.
class MarketOrderRow {
  final String id;
  final String title;
  final String thumbnail;
  final String status;
  final String date;
  final String total;
  final String currency;
  final String otherParty;
  final bool isSale;

  /// The site's row as it arrived: the owner label reads `page_name` from it.
  final Map raw;

  const MarketOrderRow({
    required this.id,
    required this.title,
    required this.thumbnail,
    required this.status,
    required this.date,
    required this.total,
    required this.currency,
    required this.otherParty,
    required this.isSale,
    this.raw = const {},
  });

  static String _first(Map m, List<String> keys) {
    for (final k in keys) {
      final v = _s(m[k]).trim();
      if (v.isNotEmpty) return v;
    }
    return '';
  }

  /// The site's own order record (get_orders / get_order). The keys below are the ones the
  /// site actually sends; two of them are still unconfirmed and are read defensively:
  /// the thumbnail, which lives somewhere in items[0].post's photo data, and the status a
  /// brand-new order starts with.
  factory MarketOrderRow.from(Map m, {required bool isSale, String currency = ''}) {
    final items = (m['items'] as List? ?? const []).whereType<Map>().toList();
    final firstItem = items.isEmpty ? const <String, dynamic>{} : items.first;
    final post = firstItem['post'] is Map ? firstItem['post'] as Map : const {};
    final product = post['product'] is Map ? post['product'] as Map : const {};

    var title = _first(post, ['text', 'text_plain']);
    if (title.isEmpty) title = _first(product, ['name', 'title']);
    if (title.isEmpty) title = _first(m, ['title', 'name']);

    /* the buyer paid sub_total; the seller nets final_price after the site's commission */
    final money = isSale
        ? _first(m, ['final_price', 'sub_total'])
        : _first(m, ['sub_total', 'final_price']);

    final buyerName = _first(m, ['buyer_fullname']);
    final sellerName = _first(m, ['seller_fullname', 'seller']);
    final sellerId = _first(m, ['seller_id']);
    final buyerId = _first(m, ['buyer_id']);

    return MarketOrderRow(
      id: _first(m, ['order_id', 'id']),
      title: title,
      thumbnail: _first(post, ['thumbnail', 'image', 'picture']),
      status: _first(m, ['status', 'order_status']),
      date: _first(m, ['insert_time', 'update_time']),
      total: money,
      currency: currency,
      otherParty: isSale
          ? (buyerName.isNotEmpty ? buyerName : buyerId)
          : (sellerName.isNotEmpty ? sellerName : sellerId),
      isSale: isSale,
      /* the row as the site sent it: page_name/owner_type live at the top level */
      raw: Map<String, dynamic>.from(m),
    );
  }

  String get totalLine {
    if (total.isEmpty) return '';
    /* the site's order: the amount, a non-breaking space, then the currency. The local symbol is
       the one the site printed elsewhere in this session, never a symbol typed into this screen. */
    return moneyAmount(total, currency: currency);
  }
}

/// The seller's tracking number for an order, or the site's «لا يوجد» when there is none.
///
/// The field names are read defensively: the order record has carried a tracking number under a
/// couple of different keys, and a missing key must read as "none", never as an empty line.
String _trackingNumber(Map order) {
  for (final k in const [
    'tracking_number',
    'tracking_no',
    'tracking_code',
    'tracking',
    'shipment_tracking',
  ]) {
    final v = _s(order[k]).trim();
    if (v.isNotEmpty) return v;
  }
  return tr('Not available');
}

/// The carrier's tracking address for an order, or «لا يوجد».
String _trackingLink(Map order) {
  for (final k in const [
    'tracking_link',
    'tracking_url',
    'shipment_link',
    'shipping_link',
  ]) {
    final v = _s(order[k]).trim();
    if (v.isNotEmpty) return v;
  }
  return tr('Not available');
}

class MarketOrderPage {
  final List<MarketOrderRow> rows;
  final int? count;
  final bool hasMore;
  final String monthlySales;

  const MarketOrderPage({
    required this.rows,
    required this.count,
    required this.hasMore,
    required this.monthlySales,
  });

  factory MarketOrderPage.from(Map<String, dynamic> response, {required bool isSale}) {
    final body = _bodyOf(response);
    final raw = body['data'];
    final count = body['count'];
    /* the site now sends the system currency next to data, so every row is priced in it */
    final currency = _s(body['currency']);
    final priced = <MarketOrderRow>[
      for (final r in (raw is List ? raw : const []))
        if (r is Map) MarketOrderRow.from(r, isSale: isSale, currency: currency)
    ];
    return MarketOrderPage(
      rows: priced,
      count: count is int ? count : int.tryParse(_s(count)),
      hasMore: body['has_more'] == true || body['has_more'] == 1,
      monthlySales: _s(body['monthly_sales']),
    );
  }
}

/// Shared list body for orders and sales: first page, then one page per scroll to the end.
class MarketOrderList extends StatefulWidget {
  final bool isSale;
  final String emptyLabel;
  final String title;
  final Map<String, String> query;

  const MarketOrderList({
    super.key,
    required this.isSale,
    required this.title,
    required this.emptyLabel,
    this.query = const {},
  });

  @override
  State<MarketOrderList> createState() => _MarketOrderListState();
}

class _MarketOrderListState extends State<MarketOrderList> {
  final List<MarketOrderRow> _rows = [];
  int? _count;
  String _monthlySales = '';
  bool _loading = false;
  bool _more = true;
  bool _started = false;
  String? _error;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool retry = false}) async {
    if (_loading || (!_more && !retry)) return;
    setState(() {
      _loading = true;
      if (retry) {
        _error = null;
        _page = 0;
        _rows.clear();
        _more = true;
      }
    });
    try {
      final fetcher = widget.isSale ? marketSalesFetcher : marketOrdersFetcher;
      final query = <String, String>{...widget.query, 'offset': '$_page'};
      final response = fetcher != null
          ? await fetcher(query)
          : await sendAPIRequest(widget.isSale ? 'market/sales' : 'market/orders', queryParameters: query);
      if (!mounted) return;
      if (response['statusCode'] != null && response['statusCode'] != 200) {
        throw Exception('status ${response['statusCode']}');
      }
      final page = MarketOrderPage.from(response, isSale: widget.isSale);
      setState(() {
        _rows.addAll(page.rows);
        _count = page.count ?? _count;
        if (page.monthlySales.isNotEmpty) _monthlySales = page.monthlySales;
        /* a page that brings no row is the end, whatever the flag says */
        _more = page.hasMore && page.rows.isNotEmpty;
        _page += 1;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = _rows.isEmpty ? tr('Could not load. Try again later.') : null;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
      if (mounted) _started = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(children: [
        const ActingPageBar(),
        Expanded(child: RefreshIndicator(
        onRefresh: () => _load(retry: true),
        child: Builder(builder: (context) {
          if (!_started && _loading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (_error != null) {
            return ListView(children: [
              Padding(
                padding: const EdgeInsets.all(32),
                child: Column(children: [
                  Text(_error!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    key: const ValueKey('market_retry'),
                    onPressed: () => _load(retry: true),
                    child: Text(tr('Retry')),
                  ),
                ]),
              ),
            ]);
          }
          if (_rows.isEmpty) {
            return ListView(children: [
              Padding(
                padding: const EdgeInsets.all(40),
                child: Center(
                  key: const ValueKey('market_empty'),
                  child: Text(widget.emptyLabel, textAlign: TextAlign.center),
                ),
              ),
            ]);
          }
          return NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.pixels >= n.metrics.maxScrollExtent - 240) _load();
              return false;
            },
            child: ListView.separated(
              itemCount: _rows.length + 1,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(
                        widget.isSale ? tr('Sales') : tr('Orders'),
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      if (_count != null)
                        Text('$_count', style: theme.textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                      if (widget.isSale && _monthlySales.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text('${tr('This month')}: $_monthlySales',
                              style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                        ),
                    ]),
                  );
                }
                final row = _rows[i - 1];
                return _OrderTile(row: row);
              },
            ),
          );
        }),
        )),
      ]),
    );
  }
}

class _OrderTile extends StatelessWidget {
  final MarketOrderRow row;
  const _OrderTile({required this.row});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bits = [
      ownerLabel(row.raw),
      if (row.status.isNotEmpty) row.status,
      if (row.otherParty.isNotEmpty) row.otherParty,
      if (row.date.isNotEmpty) row.date,
    ];
    return ListTile(
      key: ValueKey('market_order_${row.id}'),
      onTap: row.id.isEmpty
          ? null
          : () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => OrderDetailScreen(orderId: row.id, isSale: row.isSale),
              )),
      leading: SizedBox(
        width: 48,
        height: 48,
        child: row.thumbnail.isEmpty
            ? Container(color: theme.colorScheme.surfaceContainerHighest, child: const Icon(Icons.inventory_2_outlined, size: 22))
            : ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(row.thumbnail, fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        Container(color: theme.colorScheme.surfaceContainerHighest, child: const Icon(Icons.inventory_2_outlined, size: 22))),
              ),
      ),
      title: Text(row.title.isEmpty ? tr('Order') : row.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: bits.isEmpty ? null : Text(bits.join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: row.totalLine.isEmpty
          ? null
          : Text(row.isSale ? '${tr('Net')} ${row.totalLine}' : row.totalLine,
              style: const TextStyle(fontWeight: FontWeight.w700)),
    );
  }
}

/// GET market/orders: what the viewer bought.
class MyOrdersScreen extends StatelessWidget {
  final Map<String, String> query;
  const MyOrdersScreen({super.key, this.query = const {}});

  @override
  Widget build(BuildContext context) => MarketOrderList(
        isSale: false,
        title: tr('My orders'),
        emptyLabel: tr('No orders yet.'),
        query: query,
      );
}

/// GET market/sales: what the viewer sold, with the month's total.
class MySalesScreen extends StatelessWidget {
  const MySalesScreen({super.key});

  @override
  Widget build(BuildContext context) => MarketOrderList(
        isSale: true,
        title: tr('My sales'),
        emptyLabel: tr('No sales yet.'),
      );
}

/// One status change the person looking at the order is allowed to make, with the consequence
/// stated in plain words before the tap. The site's own update_order decides what is legal; these
/// rules only decide what to offer, so a wrong guess here is refused by the site, never obeyed.
class OrderAction {
  /// The status sent to POST market/order/status.
  final String status;

  /// Button label.
  final String label;

  /// What the tap will do, shown in the confirmation before anything is sent.
  final String consequence;

  /// Destructive actions (money moving back) are drawn in red and never pre-selected.
  final bool destructive;

  const OrderAction({
    required this.status,
    required this.label,
    required this.consequence,
    this.destructive = false,
  });
}

/// The actions to offer for an order in [status], seen by its buyer or its seller.
///
/// A seller cannot mark an order delivered: only the buyer can say it arrived. A buyer's cancel
/// returns the money to their wallet, which is why it is destructive and always confirmed.
List<OrderAction> orderActionsFor({required bool isSale, required String status}) {
  final s = status.trim().toLowerCase();
  final open = s.isEmpty || s == 'pending' || s == 'processing' || s == 'placed';
  final shipped = s == 'shipped' || s == 'in_transit';
  if (isSale) {
    if (open) {
      return const [
        OrderAction(
          status: 'shipped',
          label: 'Mark as shipped',
          consequence: 'The buyer is told the order shipped, and can add nothing back to it.',
        ),
      ];
    }
    return const [];
  }
  if (open) {
    return const [
      OrderAction(
        status: 'canceled',
        label: 'Cancel the order',
        consequence: 'The money goes back to your wallet and the seller is told the order was canceled.',
        destructive: true,
      ),
    ];
  }
  if (shipped) {
    return const [
      OrderAction(
        status: 'delivered',
        label: 'Confirm it arrived',
        consequence: 'This closes the order as delivered and releases the seller\'s money. It cannot be undone.',
      ),
    ];
  }
  return const [];
}

/// Sends one status change. Seam for tests.
Future<Map<String, dynamic>> Function(String id, Map<String, String> body)? marketOrderStatusPoster;

Future<Map<String, dynamic>> postOrderStatus(String id, Map<String, String> body) {
  final poster = marketOrderStatusPoster;
  if (poster != null) return poster(id, body);
  return sendAPIRequest('market/order/status',
      method: 'POST', form: true, body: <String, dynamic>{'id': id, ...body});
}

/// One order with its items, its two people and the delivery countdown (GET market/order?id=).
class OrderDetailScreen extends StatefulWidget {
  final String orderId;
  final bool isSale;
  const OrderDetailScreen({super.key, required this.orderId, this.isSale = false});

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen> {
  Map<String, dynamic>? _order;
  bool _loading = true;
  String? _error;
  String _status = '';
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final fetcher = marketOrderFetcher;
      final response = fetcher != null
          ? await fetcher(widget.orderId)
          : await sendAPIRequest('market/order', queryParameters: {'id': widget.orderId});
      if (!mounted) return;
      final body = _bodyOf(response);
      /* the site answers an order it will not hand over (unpaid, or someone else's) with an error
         in words; those words are what the person needs, not a generic sentence */
      final said = _s(body['message'] ?? body['error']).trim();
      if (response['statusCode'] != 200) {
        throw said.isEmpty ? Exception('status') : said;
      }
      if (body['data'] is! Map) {
        throw said.isEmpty ? Exception('no order') : said;
      }
      final order = Map<String, dynamic>.from(body['data'] as Map);
      setState(() {
        _order = order;
        _status = _s(order['status'] ?? order['order_status']);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e is String && e.trim().isNotEmpty
              ? e.trim()
              : tr('Could not load. Try again later.');
          _loading = false;
        });
      }
    }
  }

  Future<void> _run(OrderAction action) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr(action.label)),
        content: Text(tr(action.consequence)),
        actions: [
          TextButton(key: const ValueKey('order_action_cancel'), onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
          FilledButton(
            key: const ValueKey('order_action_confirm'),
            style: action.destructive ? FilledButton.styleFrom(backgroundColor: Colors.red) : null,
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr(action.label)),
          ),
        ],
      ),
    );
    if (confirmed != true || _sending) return;
    setState(() => _sending = true);
    try {
      final response = await postOrderStatus(widget.orderId, {'status': action.status});
      if (!mounted) return;
      final ok = response['statusCode'] == 200;
      final body = _bodyOf(response);
      final message = _s(body['message']);
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(message.isNotEmpty
              ? message
              : ok
                  ? tr('Done. The order is updated.')
                  : tr('The site refused the change.')),
        ));
      if (ok) await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..removeCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(tr('The change was not confirmed. Check the order before trying again.'))));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = _order;
    final actions = order == null ? const <OrderAction>[] : orderActionsFor(isSale: widget.isSale, status: _status);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Order'))),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_error != null || order == null) {
          return Center(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(_error ?? tr('Could not load. Try again later.')),
              const SizedBox(height: 12),
              FilledButton.tonal(key: const ValueKey('order_retry'), onPressed: _load, child: Text(tr('Retry'))),
            ]),
          );
        }
        final items = (order['items'] as List? ?? const []).whereType<Map>().toList();
        final buyer = order['buyer'] is Map ? order['buyer'] as Map : const {};
        final seller = order['seller'] is Map ? order['seller'] as Map : const {};
        final countdown = _s(order['delivery_countdown'] ?? order['countdown']);
        return ListView(padding: const EdgeInsets.all(16), children: [
          if (_status.isNotEmpty)
            Chip(
              key: const ValueKey('order_status'),
              label: Text(orderStatusText(_status)),
            ),
          const SizedBox(height: 8),
          if (items.isEmpty)
            ListTile(title: Text(_s(order['post_title'] ?? order['item_title'] ?? tr('Order'))) )
          else
            for (final it in items)
              ListTile(
                leading: const Icon(Icons.inventory_2_outlined),
                title: Text(_s(it['title'] ?? it['name'] ?? it['post_title'])),
                subtitle: _s(it['price']).isEmpty
                    ? null
                    : Text(moneyAmount(_s(it['price']))),
              ),
          const Divider(),
          if (_s(order['insert_time'] ?? order['date']).isNotEmpty)
            ListTile(
              key: const ValueKey('order_placed_at'),
              leading: const Icon(Icons.event_outlined),
              title: Text(tr('Order placed at')),
              subtitle: Text(_s(order['insert_time'] ?? order['date'])),
            ),
          /* the site prints both tracking lines on every order: the number and the link, with
             «لا يوجد» when the seller has not filled them in yet */
          ListTile(
            key: const ValueKey('order_tracking_number'),
            leading: const Icon(Icons.local_shipping_outlined),
            title: Text(tr('Tracking number')),
            subtitle: Text(_trackingNumber(order)),
          ),
          ListTile(
            key: const ValueKey('order_tracking_link'),
            leading: const Icon(Icons.link_outlined),
            title: Text(tr('Tracking link')),
            subtitle: Text(_trackingLink(order)),
          ),
          ListTile(leading: const Icon(Icons.person_outline), title: Text(tr('Buyer')), subtitle: Text(_s(buyer['name'] ?? buyer['user_name']))),
          ListTile(leading: const Icon(Icons.storefront_outlined), title: Text(tr('Seller')), subtitle: Text(_s(seller['name'] ?? seller['user_name']))),
          if (countdown.isNotEmpty)
            ListTile(leading: const Icon(Icons.timer_outlined), title: Text(tr('Delivery')), subtitle: Text(countdown)),
          const SizedBox(height: 12),
          for (final a in actions)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: FilledButton.tonal(
                key: ValueKey('order_action_${a.status}'),
                style: a.destructive ? FilledButton.styleFrom(foregroundColor: Colors.red) : null,
                onPressed: _sending ? null : () => _run(a),
                child: Text(tr(a.label)),
              ),
            ),
        ]);
      }),
    );
  }
}
