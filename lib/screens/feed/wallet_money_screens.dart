import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../utilities/functions.dart';
import 'ad_campaign_screens.dart'
    show
        AdsPost,
        defaultAdsPost,
        adsErrorText,
        capBlockedRefreshing,
        showUnavailable;
import 'wallet_actions.dart' show normalizePin, parseWalletAmount;
import '../../utilities/pay_route.dart';
import '../../utilities/money_text.dart';

String _s(dynamic v) => v == null ? '' : v.toString();
String _plainNum(double v) => (v - v.roundToDouble()).abs() < 1e-9
    ? v.round().toString()
    : v.toStringAsFixed(2);

/// Picks and uploads one image as a pending upload. Replaceable in tests.
typedef ImageUploader = Future<String?> Function(
    BuildContext context, void Function(bool) busy);

Future<String?> defaultReceiptUploader(
    BuildContext context, void Function(bool) busy) async {
  final x = await ImagePicker().pickImage(source: ImageSource.gallery);
  if (x == null || !context.mounted) return null;
  return uploadImage(
      context: context,
      file: x,
      handle: 'x-image',
      multiple: false,
      setUploadingState: busy);
}

/// Private ID upload for the wallet PIN reset. The photo never goes through the generic public
/// data/upload route: it is sent as multipart to POST feed/wallet/pin/reset/upload and the server
/// answers with an opaque token owned by the caller (data.token), which the reset request submits as id_document.
/// CONTRACT ASSUMPTION (to be confirmed with the server owner): route, multipart field 'file', response data.token.
Future<Map<String, dynamic>> Function(String path) pinIdUploadSend = (path) =>
    sendAPIRequest('feed/wallet/pin/reset/upload',
        method: 'UPLOAD',
        body: <String, String>{'name': path.split('/').last, 'guid': getGUID()},
        files: [path]);
Future<String?> Function() pinIdPicker = () async =>
    (await ImagePicker().pickImage(source: ImageSource.gallery))?.path;

/// Returns the token, or null (cancel or failure; failure shows an error snackbar, never a file name or URL).
Future<String?> defaultPinIdUploader(
    BuildContext context, void Function(bool) busy) async {
  void say(String m) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  String? path;
  try {
    path = await pinIdPicker();
  } catch (_) {
    say(tr('Could not open your photos. Check the photo permission in Settings.'));
    return null;
  }
  if (path == null || !context.mounted) return null;
  busy(true);
  String? token;
  String? why; // the server's own reason, when it gave one
  try {
    final r = await pinIdUploadSend(path);
    final b = r['body'];
    final d = b is Map ? b['data'] : null;
    final t = d is Map ? d['token'] : null;
    if (r['statusCode'] == 200 && t is String && t.isNotEmpty) {
      token = t;
    } else if (b is Map && b['message'] is String) {
      final m = (b['message'] as String).trim();
      if (m.isNotEmpty && m.length <= 200) why = m;
    }
  } catch (_) {}
  busy(false);
  if (token == null) say(why ?? tr('Could not upload the ID photo. Try again.'));
  return token;
}

/// Review dialog shared by the money screens. Returns true only on an explicit confirm.
/// Amount, one non-breaking space, then the site's symbol, each side LRM-guarded so it reads the
/// same in Arabic and English. The symbol comes from the site's own string, dots and all.
String _sep(String sample, double v) =>
    '\u200E${v.toStringAsFixed(2)}\u200E\u00A0${MoneyFormat.learn(sample)}';

Future<bool> _review(BuildContext context, List<String> lines) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      key: const ValueKey('money-review'),
      title: Text(tr('Review before sending')),
      content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final l in lines)
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(l))
          ]),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr('Cancel'))),
        FilledButton(
            key: const ValueKey('money-confirm'),
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('Confirm'))),
      ],
    ),
  );
  return ok == true;
}

/// A new key whenever the entered values change: one key per user intent.
class _IntentKey {
  String _fp = '', key = '';
  String forFingerprint(String fp) {
    if (fp != _fp || key.isEmpty) {
      _fp = fp;
      key = getGUID();
    }
    return key;
  }
}

/// Bank-transfer recharge: shows the site's bank details, takes an amount and a receipt photo,
/// asks for a review, then submits. Needs the server flag topup_bank to be true.
class RechargeBankScreen extends StatefulWidget {
  final Map recharge;
  final String balanceLabel;
  final AdsPost post;
  final ImageUploader uploader;
  const RechargeBankScreen(
      {super.key,
      required this.recharge,
      required this.balanceLabel,
      this.post = defaultAdsPost,
      this.uploader = defaultReceiptUploader});
  @override
  State<RechargeBankScreen> createState() => _RechargeBankScreenState();
}

class _RechargeBankScreenState extends State<RechargeBankScreen> {
  final _price = TextEditingController();
  final _intent = _IntentKey();
  String? _receipt, _err;
  bool _busy = false, _uploading = false;

  Future<void> _pick() async {
    final r = await widget.uploader(context, (v) {
      if (mounted) setState(() => _uploading = v);
    });
    if (r != null && mounted) setState(() => _receipt = r);
  }

  Future<void> _submit() async {
    final amount = parseWalletAmount(_price.text);
    if (amount == null)
      return setState(() => _err = tr('Enter an amount above zero.'));
    if (_receipt == null)
      return setState(() => _err = tr('Attach your bank receipt.'));
    setState(() => _err = null);
    if (await capBlockedRefreshing('topup_bank')) {
      if (!mounted) return;
      await showUnavailable(context, 'topup_bank');
      return;
    }
    if (!mounted) return;
    final bank = widget.recharge['bank'] is Map
        ? widget.recharge['bank'] as Map
        : const {};
    final ok = await _review(context, [
      '${tr('Amount')}: ${_sep(widget.balanceLabel, amount)}',
      '${tr('Bank')}: ${_s(bank['name'])}',
      tr('Your wallet is credited only after the admin accepts the receipt.'),
    ]);
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final key =
        _intent.forFingerprint('${amount.toStringAsFixed(2)}|$_receipt');
    final r = await widget.post('feed/wallet/topup/bank', {
      'price': amount.toStringAsFixed(2),
      'bank_receipt': _receipt!,
      'idempotency_key': key
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (r['statusCode'] == 200) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('Sent. The admin will review your receipt.'))));
      Navigator.of(context).pop(true);
    } else {
      setState(() => _err = adsErrorText(r));
    }
  }

  @override
  Widget build(BuildContext context) {
    final bank = widget.recharge['bank'] is Map
        ? widget.recharge['bank'] as Map
        : const {};
    final enabled = widget.recharge['bank_enabled'] == true;
    Widget line(String l, dynamic v) => _s(v).isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                  width: 120,
                  child: Text(l, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))),
              Expanded(
                  child: SelectableText(_s(v),
                      textDirection: ui.TextDirection.ltr))
            ]));
    return Scaffold(
      appBar: AppBar(title: Text(tr('Recharge Wallet'))),
      body: !enabled
          ? Center(
              key: const Key('recharge_off'),
              child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(tr('Bank transfer is turned off by the site.'))))
          : ListView(padding: const EdgeInsets.all(16), children: [
              Text(tr('Bank details'),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              line(tr('Bank'), bank['name']),
              line(tr('Account number'), bank['account_number']),
              line(tr('Account name'), bank['account_name']),
              line(tr('Routing'), bank['routing']),
              line(tr('Country'), bank['country']),
              line(tr('Note'), bank['note']),
              const SizedBox(height: 16),
              TextField(
                  key: const Key('recharge_price'),
                  controller: _price,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration:
                      InputDecoration(labelText: tr('Amount you transferred'))),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                  key: const Key('recharge_receipt'),
                  onPressed: _uploading ? null : _pick,
                  icon: const Icon(Icons.upload_file),
                  label: Text(_receipt == null
                      ? tr('Attach receipt photo')
                      : tr('Receipt attached'))),
              if (_err != null)
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_err!,
                        key: const Key('money_error'),
                        style: const TextStyle(color: Colors.red))),
              const SizedBox(height: 16),
              FilledButton(
                  key: const Key('recharge_submit'),
                  onPressed: _busy || _uploading ? null : _submit,
                  child: Text(tr('Review and send'))),
            ]),
    );
  }
}

/// Withdrawal request for the wallet or for points. The PIN is entered here, obscured, never stored.
class WithdrawScreen extends StatefulWidget {
  final bool points;
  final Map
      withdraw; // GET feed/wallet 'withdraw': enabled, min, min_formatted, methods
  final double
      available; // money available (for points: money value of the points)
  final String moneyLabel; // formatted sample for the currency symbol
  final double pointsPerUnit; // points only
  final AdsPost post;
  const WithdrawScreen(
      {super.key,
      required this.points,
      required this.withdraw,
      required this.available,
      required this.moneyLabel,
      this.pointsPerUnit = 0,
      this.post = defaultAdsPost});
  @override
  State<WithdrawScreen> createState() => _WithdrawScreenState();
}

class _WithdrawScreenState extends State<WithdrawScreen> {
  final _amount = TextEditingController(),
      _dest = TextEditingController(),
      _pin = TextEditingController();
  final _intent = _IntentKey();
  String? _method, _err;
  bool _busy = false;

  List<String> get _methods => (widget.withdraw['methods'] as List? ?? const [])
      .map((e) => _s(e))
      .where((e) => e.isNotEmpty)
      .toList();

  Future<void> _submit() async {
    final amount = parseWalletAmount(_amount.text);
    final min = widget.withdraw['min'] is num
        ? (widget.withdraw['min'] as num).toDouble()
        : 0.0;
    final pin = normalizePin(_pin.text);
    if (_method == null)
      return setState(() => _err = tr('Choose a withdrawal method.'));
    if (_dest.text.trim().isEmpty)
      return setState(() => _err = tr('Enter where to send the money.'));
    if (amount == null)
      return setState(() => _err = tr('Enter an amount above zero.'));
    if (amount < min)
      return setState(() => _err =
          '${tr('Minimum withdrawal is')} ${_sep(widget.moneyLabel, min)}');
    if (amount > widget.available + 1e-9)
      return setState(() => _err = tr('The amount is above your balance.'));
    if (!RegExp(r'^[0-9]{8}$').hasMatch(pin))
      return setState(() => _err = tr('Enter your 8-digit wallet PIN.'));
    setState(() => _err = null);
    final flag = widget.points ? 'points_withdraw' : 'withdraw';
    if (await capBlockedRefreshing(flag)) {
      if (!mounted) return;
      await showUnavailable(context, flag);
      return;
    }
    if (!mounted) return;
    final lines = [
      if (widget.points) ...[
        '${tr('Points deducted now')}: ${_plainNum(amount * widget.pointsPerUnit)}',
        '${tr('Cash payout after approval')}: ${_sep(widget.moneyLabel, amount)}',
      ] else
        '${tr('Deducted from wallet now')}: ${_sep(widget.moneyLabel, amount)}',
      '${tr('Method')}: $_method',
      '${tr('Send to')}: ${_dest.text.trim()}',
      tr(widget.points
          ? 'If the admin declines, the points are returned to you. Nothing is paid out.'
          : 'If the admin declines, the money is returned to your wallet.'),
    ];
    if (!await _review(context, lines) || !mounted) return;
    setState(() => _busy = true);
    final key = _intent.forFingerprint(
        '${amount.toStringAsFixed(2)}|$_method|${_dest.text.trim()}');
    final r = await widget
        .post(widget.points ? 'feed/points/withdraw' : 'feed/wallet/withdraw', {
      'amount': amount.toStringAsFixed(2),
      'method': _method!,
      'method_value': _dest.text.trim(),
      'wallet_pin': pin,
      /* the site's idempotency key for this route is event_id: 8-64 of A-Za-z0-9_-
         and the same one on a retry returns the stored result instead of paying twice */
      'event_id': key,
    });
    if (!mounted) return;
    setState(() => _busy = false);
    final msg = r['body'] is Map ? '${(r['body'] as Map)['message'] ?? ''}' : '';
    if (msg.contains('||NO_PIN')) {
      /* the site's marker for an account with no wallet PIN: set it, do not retry */
      setState(() => _err = tr('Set your wallet PIN first'));
    } else if (r['statusCode'] == 200) {
      /* status 0 means the request is PENDING admin approval, not that money moved */
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('Request sent. The admin will review it.'))));
      Navigator.of(context).pop(true);
    } else {
      setState(() => _err = adsErrorText(r));
    }
  }

  @override
  Widget build(BuildContext context) {
    /* withdrawal is absent from the Play build: Play counts paying out to a bank as a financial service */
    if (!kWalletTransferEnabled) return const Scaffold(body: SizedBox.shrink());
    final enabled = widget.withdraw['enabled'] == true && _methods.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Withdraw Funds'))),
      body: !enabled
          ? Center(
              key: const Key('withdraw_off'),
              child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(tr('Withdrawals are turned off by the site.'))))
          : ListView(padding: const EdgeInsets.all(16), children: [
              Text(
                  '${tr('Available')}: ${_sep(widget.moneyLabel, widget.available)}',
                  key: const Key('withdraw_available')),
              Text(
                  '${tr('Min Withdrawal:')} ${_sep(widget.moneyLabel, widget.withdraw['min'] is num ? (widget.withdraw['min'] as num).toDouble() : 0)}',
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                  key: const Key('withdraw_method'),
                  value: _method,
                  decoration: InputDecoration(labelText: tr('Method')),
                  items: [
                    for (final m in _methods)
                      DropdownMenuItem(value: m, child: Text(m))
                  ],
                  onChanged: (v) => setState(() => _method = v)),
              TextField(
                  key: const Key('withdraw_dest'),
                  controller: _dest,
                  decoration: InputDecoration(
                      labelText: tr('Account or email to receive the money'))),
              TextField(
                  key: const Key('withdraw_amount'),
                  controller: _amount,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: tr('Amount'))),
              TextField(
                  key: const Key('withdraw_pin'),
                  controller: _pin,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  keyboardType: TextInputType.number,
                  inputFormatters: [LengthLimitingTextInputFormatter(16)],
                  decoration:
                      InputDecoration(labelText: tr('8-digit wallet PIN'))),
              if (_err != null)
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_err!,
                        key: const Key('money_error'),
                        style: const TextStyle(color: Colors.red))),
              const SizedBox(height: 16),
              FilledButton(
                  key: const Key('withdraw_submit'),
                  onPressed: _busy ? null : _submit,
                  child: Text(tr('Review and send'))),
            ]),
    );
  }
}

/// Request to reset a forgotten wallet PIN: the site lets the user send an identity document for
/// admin review. One pending request per user. Needs the server flag pin_reset to be true.
class PinResetRequestScreen extends StatefulWidget {
  final AdsPost post;
  final ImageUploader uploader;
  const PinResetRequestScreen(
      {super.key,
      this.post = defaultAdsPost,
      this.uploader = defaultPinIdUploader});
  @override
  State<PinResetRequestScreen> createState() => _PinResetRequestScreenState();
}

class _PinResetRequestScreenState extends State<PinResetRequestScreen> {
  final _name = TextEditingController(),
      _phone = TextEditingController(),
      _wa = TextEditingController(),
      _notes = TextEditingController();
  final _intent = _IntentKey();
  String? _doc, _err;
  bool _busy = false, _uploading = false;

  Future<void> _pick() async {
    final r = await widget.uploader(context, (v) {
      if (mounted) setState(() => _uploading = v);
    });
    if (r != null && mounted) setState(() => _doc = r);
  }

  Future<void> _submit() async {
    if (_name.text.trim().isEmpty ||
        _phone.text.trim().isEmpty ||
        _wa.text.trim().isEmpty)
      return setState(
          () => _err = tr('Enter your full name, phone and WhatsApp number.'));
    if (_doc == null)
      return setState(() => _err = tr('Attach a photo of your ID.'));
    setState(() => _err = null);
    if (await capBlockedRefreshing('pin_reset')) {
      if (!mounted) return;
      await showUnavailable(context, 'pin_reset');
      return;
    }
    if (!mounted) return;
    final ok = await _review(context, [
      '${tr('Name')}: ${_name.text.trim()}',
      '${tr('Phone')}: ${_phone.text.trim()}',
      tr('An admin reviews your ID. If approved, your PIN is cleared and you can set a new one.'),
    ]);
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final key = _intent
        .forFingerprint('${_name.text.trim()}|${_phone.text.trim()}|$_doc');
    final r = await widget.post('feed/wallet/pin/reset', {
      'full_name': _name.text.trim(),
      'phone': _phone.text.trim(),
      'whatsapp': _wa.text.trim(),
      'notes': _notes.text.trim(),
      'id_document': _doc!,
      'idempotency_key': key
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (r['statusCode'] == 200) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('Request sent. An admin will review it.'))));
      Navigator.of(context).pop(true);
    } else {
      setState(() => _err = adsErrorText(r));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Reset wallet PIN'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          TextField(
              key: const Key('reset_name'),
              controller: _name,
              decoration: InputDecoration(labelText: tr('Full name'))),
          TextField(
              key: const Key('reset_phone'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(labelText: tr('Phone'))),
          TextField(
              key: const Key('reset_wa'),
              controller: _wa,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(labelText: tr('WhatsApp'))),
          TextField(
              key: const Key('reset_notes'),
              controller: _notes,
              maxLines: 3,
              decoration: InputDecoration(labelText: tr('Notes (optional)'))),
          const SizedBox(height: 12),
          OutlinedButton.icon(
              key: const Key('reset_doc'),
              onPressed: _uploading ? null : _pick,
              icon: const Icon(Icons.badge_outlined),
              label: Text(
                  _doc == null ? tr('Attach ID photo') : tr('ID attached'))),
          if (_err != null)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_err!,
                    key: const Key('money_error'),
                    style: const TextStyle(color: Colors.red))),
          const SizedBox(height: 16),
          FilledButton(
              key: const Key('reset_submit'),
              onPressed: _busy || _uploading ? null : _submit,
              child: Text(tr('Review and send'))),
        ]),
      );
}
