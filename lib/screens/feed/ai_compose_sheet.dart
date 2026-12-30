import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/ai_api.dart';
import '../../widgets/purchases_soon.dart';

/// The composer's AI writing sheet: one prompt in, one text out, inserted where the cursor was.
///
/// The site decides everything else. Its balance line is what the sheet shows, and its own
/// sentence is what appears when it refuses - «رصيد الذكاء الاصطناعي غير كافٍ» is the answer an
/// account with no credit gets, and inventing a friendlier line would hide the real reason.
class AiComposeSheet extends StatefulWidget {
  const AiComposeSheet({super.key});

  @override
  State<AiComposeSheet> createState() => _AiComposeSheetState();
}

class _AiComposeSheetState extends State<AiComposeSheet> {
  final _prompt = TextEditingController();
  AiOptions? _options;
  String _written = '';
  String? _error;
  bool _busy = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _prompt.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final o = await fetchAiOptions();
      if (!mounted) return;
      setState(() {
        _options = o;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is AiRefused ? e.message : tr('The site did not answer. Try again.');
        _loading = false;
      });
    }
  }

  Future<void> _write() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _written = '';
    });
    try {
      final text = await generateAiText(_prompt.text);
      if (!mounted) return;
      setState(() {
        _written = text;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is AiRefused ? e.message : tr('The site did not write it. Try again.');
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final o = _options;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                const Icon(Icons.auto_awesome, size: 20, color: Color(0xFF7C4DFF)),
                const SizedBox(width: 8),
                Text(tr('Write with AI'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const Spacer(),
              ]),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('ai_prompt'),
                controller: _prompt,
                enabled: !_busy,
                minLines: 2,
                maxLines: 4,
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  hintText: tr('What should the text be about?'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              if (o != null && o.canWrite)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(children: [
                    Icon(Icons.info_outline, size: 14, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                    /* what one generation costs, before it is charged: the balance moves the moment
                       «اكتب» is pressed, and a person is owed that number first */
                    Flexible(
                      child: Text(
                        tr('%1 credits a word · %2 words left')
                            .replaceFirst('%1', '${o.creditsPerWord}')
                            .replaceFirst('%2', '${o.wordsLeft}'),
                        key: const ValueKey('ai_cost_line'),
                        style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ]),
                ),
              if (o != null && o.canWrite && o.wordsLeft < o.minimumGeneration)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(tr('رصيد الذكاء الاصطناعي غير كافٍ'),
                        key: const ValueKey('ai_no_credit'),
                        style: TextStyle(color: scheme.error, fontSize: 12.5)),
                    const SizedBox(height: 8),
                    /* the buy button is the same disabled one every other purchase uses: credits
                       are bought through the same route the app cannot take yet */
                    PurchasesSoon(label: tr('Buy credits'), name: 'ai_buy'),
                  ]),
                ),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_error!,
                      key: const ValueKey('ai_error'),
                      style: TextStyle(color: scheme.error, fontSize: 12.5)),
                ),
              if (_written.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  key: const ValueKey('ai_written'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(_written, style: const TextStyle(fontSize: 14, height: 1.5)),
                ),
              ],
              const SizedBox(height: 14),
              Row(children: [
                if (_written.isNotEmpty)
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('ai_insert'),
                      onPressed: () => Navigator.of(context).pop(_written),
                      child: Text(tr('Add to the post')),
                    ),
                  ),
                if (_written.isNotEmpty) const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonal(
                    key: const ValueKey('ai_write'),
                    style: FilledButton.styleFrom(
                      disabledBackgroundColor: scheme.surfaceContainerHighest,
                      disabledForegroundColor: scheme.onSurfaceVariant,
                    ),
                    onPressed: (_busy || _loading || (o != null && o.canWrite && o.wordsLeft < o.minimumGeneration))
                        ? null
                        : _write,
                    child: _busy
                        ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(_written.isEmpty ? tr('Write it') : tr('Write another')),
                  ),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
