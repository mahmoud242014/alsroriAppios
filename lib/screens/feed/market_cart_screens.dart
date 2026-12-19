import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/countries.dart' show kPhoneCountries, countryByCode;
import '../../utilities/country_detect.dart' show deviceRegionCountry;
import '../../widgets/snackbar.dart' show snackBarError;
import '../../utilities/market_cart_api.dart';
import 'market_orders_screens.dart' show OrderDetailScreen;

/// Where a brand-new address starts when the phone cannot say: the country the site's own account
/// and currency belong to.
const String kEgyptianPoundCountry = 'EG';

/// A short message at the bottom of the screen, in the app's own colours for a refusal.
void _snack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..removeCurrentSnackBar()
    ..showSnackBar(snackBarError(message));
}

/// The market's cart, checkout, address book and confirmation.
///
/// The prices on these screens are the site's own strings (`price_formatted`,
/// `total_formatted`): the app shows what the site priced and never adds a total of its own, so a
/// coupon, a commission rule or a currency change on the site reaches the app without a build.

class CartScreen extends StatefulWidget {
  const CartScreen({super.key, this.api, this.onChanged});
  final MarketCartApi? api;

  /// Called after the cart changes, so a badge elsewhere can follow it.
  final void Function(Cart)? onChanged;

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  late final MarketCartApi _api = widget.api ?? MarketCartApi();
  Cart? _cart;
  bool _loading = true;
  String? _error;
  String? _busy; // the post id being changed, so its row shows it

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
      final cart = await _api.cart();
      if (!mounted) return;
      setState(() {
        _cart = cart;
        _loading = false;
      });
      widget.onChanged?.call(cart);
    } on MarketRefused catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message.isEmpty ? tr('Could not load the cart') : e.message;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = tr('Could not load the cart');
          _loading = false;
        });
      }
    }
  }

  Future<void> _change(String postId, Future<Cart> Function() run) async {
    setState(() => _busy = postId);
    try {
      final cart = await run();
      if (!mounted) return;
      setState(() {
        _cart = cart;
        _busy = null;
        _error = null;
      });
      widget.onChanged?.call(cart);
    } on MarketRefused catch (e) {
      /* the site's own words: «الكمية التي أدخلتها غير متوفرة» and the like */
      if (mounted) {
        setState(() => _busy = null);
        _snack(context, e.message.isEmpty ? tr('Could not change the cart') : e.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _busy = null);
        _snack(context, tr('Could not change the cart'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = _cart;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Cart'))),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_error != null) {
          return Center(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(_error!, key: const Key('cart_error'), textAlign: TextAlign.center),
              ),
              const SizedBox(height: 12),
              FilledButton.tonal(
                  key: const Key('cart_retry'), onPressed: _load, child: Text(tr('Retry'))),
            ]),
          );
        }
        if (cart == null || cart.isEmpty) {
          return Center(
            child: Text(tr('Your cart is empty'), key: const Key('cart_empty')),
          );
        }
        return Column(children: [
          Expanded(
            child: ListView.separated(
              itemCount: cart.lines.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final line = cart.lines[i];
                final busy = _busy == line.postId;
                return ListTile(
                  key: ValueKey('cart_line_${line.postId}'),
                  leading: line.photo.isEmpty
                      ? const Icon(Icons.shopping_bag_outlined)
                      : SizedBox(
                          width: 48,
                          height: 48,
                          child: Image.network(line.photo,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) =>
                                  const Icon(Icons.shopping_bag_outlined)),
                        ),
                  title: Text(line.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(line.priceFormatted, key: ValueKey('cart_price_${line.postId}')),
                    if (!line.available)
                      Text(tr('Out of stock'),
                          key: ValueKey('cart_out_${line.postId}'),
                          style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ]),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      key: ValueKey('cart_minus_${line.postId}'),
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: busy || !line.canDecrease
                          ? null
                          : () => _change(line.postId,
                              () => _api.update(line.postId, line.quantity - 1)),
                    ),
                    Text('${line.quantity}', key: ValueKey('cart_qty_${line.postId}')),
                    IconButton(
                      key: ValueKey('cart_plus_${line.postId}'),
                      icon: const Icon(Icons.add_circle_outline),
                      onPressed: busy || !line.canIncrease
                          ? null
                          : () => _change(line.postId,
                              () => _api.update(line.postId, line.quantity + 1)),
                    ),
                    IconButton(
                      key: ValueKey('cart_remove_${line.postId}'),
                      icon: const Icon(Icons.delete_outline),
                      onPressed: busy ? null : () => _change(line.postId, () => _api.remove(line.postId)),
                    ),
                  ]),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Expanded(
                  child: Text(cart.totalFormatted,
                      key: const Key('cart_total'),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                ),
                FilledButton(
                  key: const Key('cart_checkout'),
                  onPressed: () => _checkout(cart),
                  child: Text(tr('Checkout')),
                ),
              ]),
            ),
          ),
        ]);
      }),
    );
  }

  Future<void> _checkout(Cart cart) async {
    final done = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => CheckoutScreen(cart: cart, api: widget.api)));
    if (done == true) await _load();
  }
}

/// The address book: the six fields the site's own form posts, nothing more.
class AddressesScreen extends StatefulWidget {
  const AddressesScreen({super.key, this.api, this.pickable = false});
  final MarketCartApi? api;

  /// When true the screen answers with the chosen address id instead of only managing the list.
  final bool pickable;

  @override
  State<AddressesScreen> createState() => _AddressesScreenState();
}

class _AddressesScreenState extends State<AddressesScreen> {
  late final MarketCartApi _api = widget.api ?? MarketCartApi();
  List<MarketAddress> _list = const [];
  bool _loading = true;
  String? _error;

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
      final list = await _api.addresses();
      if (!mounted) return;
      setState(() {
        _list = list;
        _loading = false;
      });
    } on MarketRefused catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message.isEmpty ? tr('Could not load your addresses') : e.message;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = tr('Could not load your addresses');
          _loading = false;
        });
      }
    }
  }

  Future<void> _edit([MarketAddress? existing]) async {
    final fields = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _AddressForm(existing: existing),
    );
    if (fields == null || !mounted) return;
    try {
      final list = existing == null
          ? await _api.insertAddress(fields)
          : await _api.updateAddress(existing.id, fields);
      if (!mounted) return;
      setState(() => _list = list);
    } on MarketRefused catch (e) {
      if (mounted) {
        _snack(context, e.message.isEmpty ? tr('Could not save the address') : e.message);
      }
    } catch (_) {
      if (mounted) _snack(context, tr('Could not save the address'));
    }
  }

  Future<void> _delete(MarketAddress a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(tr('Delete this address?')),
        actions: [
          TextButton(
              key: const ValueKey('addr_delete_no'),
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('Cancel'))),
          FilledButton(
              key: const ValueKey('addr_delete_yes'),
              onPressed: () => Navigator.pop(c, true),
              child: Text(tr('Delete'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final list = await _api.deleteAddress(a.id);
      if (mounted) setState(() => _list = list);
    } on MarketRefused catch (e) {
      if (mounted) {
        _snack(context, e.message.isEmpty ? tr('Could not delete the address') : e.message);
      }
    } catch (_) {
      if (mounted) _snack(context, tr('Could not delete the address'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Addresses'))),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('addr_add'),
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: Text(tr('Add an address')),
      ),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_error != null) {
          return Center(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(_error!, key: const Key('addr_error'), textAlign: TextAlign.center),
              ),
              const SizedBox(height: 12),
              FilledButton.tonal(
                  key: const Key('addr_retry'), onPressed: _load, child: Text(tr('Retry'))),
            ]),
          );
        }
        if (_list.isEmpty) {
          return Center(child: Text(tr('No addresses yet'), key: const Key('addr_empty')));
        }
        return ListView.separated(
          itemCount: _list.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (context, i) {
            final a = _list[i];
            return ListTile(
              key: ValueKey('addr_${a.id}'),
              title: Text(a.title),
              subtitle: Text(a.line),
              onTap: widget.pickable ? () => Navigator.pop(context, a.id) : null,
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                    key: ValueKey('addr_edit_${a.id}'),
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _edit(a)),
                IconButton(
                    key: ValueKey('addr_delete_${a.id}'),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _delete(a)),
              ]),
            );
          },
        );
      }),
    );
  }
}

/// The six fields, in a dialog. Country is chosen from the app's own list, which carries the
/// Arabic name, so the address never shows a bare code.
class _AddressForm extends StatefulWidget {
  const _AddressForm({this.existing});
  final MarketAddress? existing;

  @override
  State<_AddressForm> createState() => _AddressFormState();
}

class _AddressFormState extends State<_AddressForm> {
  late final Map<String, TextEditingController> _c = {
    'title': TextEditingController(text: widget.existing?.title ?? ''),
    'city': TextEditingController(text: widget.existing?.city ?? ''),
    'zip_code': TextEditingController(text: widget.existing?.zipCode ?? ''),
    'phone': TextEditingController(text: widget.existing?.phone ?? ''),
    'address': TextEditingController(text: widget.existing?.address ?? ''),
  };
  String? _country;

  @override
  void initState() {
    super.initState();
    final code = (widget.existing?.country ?? '').trim().toUpperCase();
    /* the country the address already has, else the phone's own, else Egypt: a new address starts
       somewhere sensible instead of on an empty field the person must hunt through */
    _country = countryByCode(code)?.code ??
        (code.isEmpty ? null : code) ??
        deviceRegionCountry()?.code ??
        kEgyptianPoundCountry;
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _tf(String k, String label, {int lines = 1}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          key: ValueKey('addr_field_$k'),
          controller: _c[k],
          minLines: lines,
          maxLines: lines,
          decoration: InputDecoration(labelText: tr(label), border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final countries = {
      for (final c in kPhoneCountries)
        c.code: c.name(Localizations.localeOf(context).languageCode == 'ar'),
    };
    return AlertDialog(
      title: Text(tr(widget.existing == null ? 'Add an address' : 'Edit the address')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _tf('title', 'Title'),
          DropdownButtonFormField<String>(
            key: const ValueKey('addr_field_country'),
            initialValue: _country,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Country'), border: const OutlineInputBorder()),
            items: [
              for (final e in countries.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value))
            ],
            onChanged: (v) => setState(() => _country = v),
          ),
          const SizedBox(height: 10),
          _tf('city', 'City'),
          _tf('zip_code', 'Zip code'),
          _tf('phone', 'Phone'),
          _tf('address', 'Address', lines: 3),
        ]),
      ),
      actions: [
        TextButton(
            key: const ValueKey('addr_cancel'),
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel'))),
        FilledButton(
          key: const ValueKey('addr_save'),
          onPressed: () {
            final country = _country;
            if (country == null) return;
            Navigator.pop(context, {
              for (final e in _c.entries) e.key: e.value.text.trim(),
              'country': country,
            });
          },
          child: Text(tr('Save')),
        ),
      ],
    );
  }
}

/// Checkout: the address, the total the site priced, and the site's own payment step.
class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key, required this.cart, this.api});
  final Cart cart;
  final MarketCartApi? api;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  late final MarketCartApi _api = widget.api ?? MarketCartApi();
  List<MarketAddress> _list = const [];
  String? _picked;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String _balance = '';

  /// The collection waiting to be paid, once the site said money is owed.
  String? _owing;
  String _owingTotal = '';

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
      final list = await _api.addresses();
      /* the balance is shown next to the pay button; a balance that cannot be read must not stop
         a checkout, so its failure is swallowed and the line simply says nothing */
      var balance = '';
      try {
        balance = await _api.balance();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _list = list;
        _balance = balance;
        _picked = list.isEmpty ? null : (list.first.id);
        _loading = false;
      });
    } on MarketRefused catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message.isEmpty ? tr('Could not load your addresses') : e.message;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = tr('Could not load your addresses');
          _loading = false;
        });
      }
    }
  }

  Future<void> _pickAddress() async {
    final id = await Navigator.of(context).push<String>(MaterialPageRoute(
        builder: (_) => AddressesScreen(api: widget.api, pickable: true)));
    if (id != null && mounted) setState(() => _picked = id);
    await _load();
  }

  Future<void> _place() async {
    final address = _picked;
    if (address == null) return;
    setState(() => _busy = true);
    try {
      final result = await _api.checkout(address);
      if (!mounted) return;
      setState(() => _busy = false);
      if (!result.paymentRequired) {
        await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => OrderConfirmationScreen(result: result)));
        if (mounted) Navigator.pop(context, true);
        return;
      }
      /* money is owed: the site pays the collection from the wallet in one call, so the app shows
         the total and the balance and offers exactly that one button. No card form, no gateway,
         no Play billing for a physical order. */
      setState(() {
        _owing = result.collectionId;
        _owingTotal = result.totalFormatted;
      });
    } on MarketRefused catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        /* «الكمية التي أدخلتها غير متوفرة», «غير مصرح لك بتنفيذ هذا الإجراء»: the site's words */
        _snack(context, e.message.isEmpty ? tr('Could not place the order') : e.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        _snack(context, tr('Could not place the order'));
      }
    }
  }

  Future<void> _payFromWallet() async {
    final collection = _owing;
    if (collection == null) return;
    setState(() => _busy = true);
    try {
      final paid = await _api.payWithWallet(collection);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _balance = paid.balanceFormatted.isEmpty ? _balance : paid.balanceFormatted;
      });
      await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => OrderConfirmationScreen(
                result: CheckoutResult(
                  collectionId: paid.collectionId,
                  orderIds: paid.orderIds,
                  totalFormatted: paid.paidFormatted.isEmpty ? _owingTotal : paid.paidFormatted,
                  paymentRequired: false,
                  payment: const {},
                ),
              )));
      if (mounted) Navigator.pop(context, true);
    } on MarketRefused catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      /* «رصيد محفظتك غير كافٍ», «لقد دفعت لهذا الطلب بالفعل», «غير مصرح لك بتنفيذ هذا الإجراء»:
         the site's own sentence, and the cart is left exactly as it was */
      final said = e.message.isEmpty ? tr('Could not pay') : e.message;
      /* a short balance is the one refusal the app can add to: on Android there is nowhere in the
         app to top up, so the sentence says where */
      _snack(
          context,
          e.message.contains('رصيد')
              ? '$said - ${tr('Your balance is short. Top it up on the website for now.')}'
              : said);
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        _snack(context, tr('Could not pay'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Checkout'))),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_error != null) {
          return Center(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(_error!, key: const Key('checkout_error'), textAlign: TextAlign.center),
              ),
              const SizedBox(height: 12),
              FilledButton.tonal(
                  key: const Key('checkout_retry'), onPressed: _load, child: Text(tr('Retry'))),
            ]),
          );
        }
        return ListView(padding: const EdgeInsets.all(16), children: [
          Text(tr('Deliver to'), style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          if (_list.isEmpty)
            OutlinedButton(
                key: const Key('checkout_add_address'),
                onPressed: _pickAddress,
                child: Text(tr('Add an address')))
          else
            for (final a in _list)
              RadioListTile<String>(
                key: ValueKey('checkout_addr_${a.id}'),
                value: a.id,
                // ignore: deprecated_member_use
                groupValue: _picked,
                // ignore: deprecated_member_use
                onChanged: (v) => setState(() => _picked = v),
                title: Text(a.title),
                subtitle: Text(a.line),
              ),
          if (_list.isNotEmpty)
            TextButton(
                key: const Key('checkout_manage_addresses'),
                onPressed: _pickAddress,
                child: Text(tr('Addresses'))),
          const Divider(),
          Row(children: [
            Expanded(child: Text(tr('Total'), style: const TextStyle(fontSize: 16))),
            Text(widget.cart.totalFormatted,
                key: const Key('checkout_total'),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ]),
          if (_owing != null) ...[
            const Divider(),
            Row(children: [
              Expanded(child: Text(tr('Wallet balance'))),
              Text(_balance.isEmpty ? tr('Not available') : _balance,
                  key: const Key('checkout_balance'),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 6),
            Text(tr('Payment from the wallet'),
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            /* the app cannot top up a wallet on Android, so a short balance is said plainly
               rather than hidden behind a button that would fail */
            Text(tr('The balance has to be topped up on the website for now.'),
                key: const Key('checkout_topup_note'),
                style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12)),
            const SizedBox(height: 10),
            FilledButton(
              key: const Key('checkout_pay'),
              onPressed: _busy ? null : _payFromWallet,
              child: Text(_busy ? tr('Paying') : tr('Pay from the wallet')),
            ),
          ] else
            FilledButton(
              key: const Key('checkout_place'),
              onPressed: _busy || _picked == null ? null : _place,
              child: Text(_busy ? tr('Placing the order') : tr('Place the order')),
            ),
        ]);
      }),
    );
  }
}

/// What the order turned into, once the site made it.
class OrderConfirmationScreen extends StatelessWidget {
  const OrderConfirmationScreen({super.key, required this.result});
  final CheckoutResult result;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('The order is placed'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text(tr('Your order is with the seller'),
              key: const Key('confirmation_done'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: Text(tr('Total'))),
            Text(result.totalFormatted,
                key: const Key('confirmation_total'),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 16),
          for (final id in result.orderIds)
            ListTile(
              key: ValueKey('confirmation_order_$id'),
              leading: const Icon(Icons.receipt_long_outlined),
              title: Text('${tr('Order')} $id'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => OrderDetailScreen(orderId: id))),
            ),
        ]),
      );
}
