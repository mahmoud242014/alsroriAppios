import 'package:easy_localization/easy_localization.dart' show tr;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../screens/feed/wallet_actions.dart' show normalizePin, validPin;
import '../utilities/gift_pin.dart';

/// Asks for the wallet PIN the site wants before it charges the first gift in this room or call.
///
/// The PIN lives in this field for as long as the sheet is open: it is normalised, handed back to
/// the caller, and the field is cleared on the way out. Nothing here writes it anywhere, keeps it
/// after the answer, or decides that the session is now authorised.
Future<String?> showGiftPinPrompt(
  BuildContext context, {
  GiftPinChallenge? challenge,
  String title = '',
  /* a caller that is not a gift says what it is paying for; the gift wording stays the default */
  String submitLabel = '',
  String explainer = '',
}) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => GiftPinPrompt(
          challenge: challenge, title: title, submitLabel: submitLabel, explainer: explainer),
    );

class GiftPinPrompt extends StatefulWidget {
  const GiftPinPrompt({super.key, this.challenge, this.title = '', this.submitLabel = '', this.explainer = ''});

  final GiftPinChallenge? challenge;
  final String title;
  final String submitLabel;
  final String explainer;

  @override
  State<GiftPinPrompt> createState() => _GiftPinPromptState();
}

class _GiftPinPromptState extends State<GiftPinPrompt> {
  final TextEditingController _pin = TextEditingController();
  String? _error;

  @override
  void dispose() {
    /* the PIN does not outlive the sheet, not even in a controller nobody reads */
    _pin.clear();
    _pin.dispose();
    super.dispose();
  }

  void _submit() {
    final pin = normalizePin(_pin.text);
    if (!validPin(pin)) {
      setState(() => _error = tr('Enter your 8-digit wallet PIN.'));
      return;
    }
    _pin.clear();
    Navigator.of(context).pop(pin);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final said = widget.challenge?.message ?? '';
    final invalid = widget.challenge?.kind == GiftPinKind.invalid;
    final left = widget.challenge?.attemptsLeft ?? 0;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            16, 4, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.title.isEmpty ? tr('Wallet PIN') : widget.title,
                  key: const ValueKey('gift_pin_title'),
                  style: theme.textTheme.titleLarge),
              const SizedBox(height: 6),
              Text(
                invalid
                    ? tr('That PIN did not match. Try again.')
                    : (widget.explainer.isNotEmpty
                        ? widget.explainer
                        : tr(
                            'The site asks for your wallet PIN once in this room. After the first gift, the rest of this room go through without it.')),
                key: const ValueKey('gift_pin_explainer'),
                style: theme.textTheme.bodySmall,
              ),
              if (said.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(said,
                      key: const ValueKey('gift_pin_message'),
                      style: TextStyle(color: theme.colorScheme.error)),
                ),
              if (left > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('${tr('Tries left')}: $left',
                      key: const ValueKey('gift_pin_attempts'),
                      style: theme.textTheme.bodySmall),
                ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('gift_pin_field'),
                controller: _pin,
                obscureText: true,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(8)
                ],
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                    labelText: tr('Wallet PIN'),
                    border: const OutlineInputBorder()),
                onSubmitted: (_) => _submit(),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error!,
                      key: const ValueKey('gift_pin_error'),
                      style: TextStyle(color: theme.colorScheme.error)),
                ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('gift_pin_cancel'),
                    onPressed: () {
                      _pin.clear();
                      Navigator.of(context).pop();
                    },
                    child: Text(tr('Cancel')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('gift_pin_submit'),
                    onPressed: _submit,
                    child: Text(widget.submitLabel.isEmpty ? tr('Send the gift') : widget.submitLabel),
                  ),
                ),
              ]),
            ]),
      ),
    );
  }
}
