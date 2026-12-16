import 'package:flutter/material.dart';

import '../../utilities/user_identity.dart';

/// The public handle screen: what a member sees and what they can do about it.
///
/// Four states, one widget: not verified, a request under review, an approved handle (which stays
/// visible even while a new request is reviewed), and ready to ask (which is also the state after a
/// rejection). Arabic first, right to left, because that is the app's language.
class HandleRequestView extends StatefulWidget {
  const HandleRequestView({
    super.key,
    required this.state,
    this.onSubmit,
    this.saving = false,
    this.error,
  });

  final HandleState state;
  final Future<void> Function(String requested)? onSubmit;
  final bool saving;
  final String? error;

  @override
  State<HandleRequestView> createState() => _HandleRequestViewState();
}

class _HandleRequestViewState extends State<HandleRequestView> {
  final _controller = TextEditingController();
  String? _localError;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _valid => RegExp(r'^[a-zA-Z0-9._]{3,24}$').hasMatch(_controller.text.trim());

  Future<void> _submit() async {
    final value = _controller.text.trim();
    if (!_valid) {
      setState(() => _localError = 'من 3 إلى 24 حرفًا إنجليزيًا أو رقمًا أو نقطة أو شرطة سفلية');
      return;
    }
    setState(() => _localError = null);
    await widget.onSubmit?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('اسم المستخدم العلني')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            const Text(
              'اسمك الظاهر للناس هو اسمك الكامل. الاسم العلني اختياري، وللمتحققين فقط بعد موافقة الإدارة.',
              style: TextStyle(fontSize: 13, height: 1.6),
            ),
            const SizedBox(height: 20),
            if (s.visibleHandle != null) _card('اسمك العلني الحالي', '@${s.visibleHandle}', true),
            if (s.hasPending) ...[
              const SizedBox(height: 12),
              _card(
                'طلب قيد المراجعة',
                '@${s.pendingHandle}',
                false,
                /* the timestamp is Latin digits and a dash: it needs its own LTR isolate inside
                   the Arabic sentence, or it flips */
                note: s.pendingTime == null ? null : 'أُرسل في \u2066${s.pendingTime}\u2069',
              ),
            ],
            if (!s.verified) ...[
              const SizedBox(height: 12),
              _card('غير متاح بعد', 'التوثيق مطلوب', false,
                  note: 'الاسم العلني متاح للحسابات الموثقة فقط.'),
            ],
            if (s.verified && s.canRequest) ...[
              const SizedBox(height: 20),
              const Text('اطلب اسمًا علنيًا', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              TextField(
                controller: _controller,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  /* the @ is part of the field, not a hint: it is always visible, and it is
                     isolated so it keeps its place beside a right-to-left label */
                  prefixIcon: const Padding(
                    padding: EdgeInsetsDirectional.only(start: 14, end: 4),
                    child: Text('\u2066@\u2069', style: TextStyle(fontSize: 16)),
                  ),
                  prefixIconConstraints: const BoxConstraints(minWidth: 32),
                  hintText: 'mahmoud_ali',
                  border: const OutlineInputBorder(),
                  errorText: _localError ?? widget.error,
                ),
                onChanged: (_) => setState(() => _localError = null),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: widget.saving ? null : _submit,
                child: widget.saving
                    ? const SizedBox(
                        width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('إرسال الطلب'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _card(String label, String value, bool approved, {String? note}) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF242526)
              : const Color(0xFFF2F2F2),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: approved ? const Color(0xFF5e72e4) : const Color(0xFF3E4042),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 6),
            Text(value,
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            if (note != null) ...[
              const SizedBox(height: 6),
              Text(note, style: const TextStyle(fontSize: 12)),
            ],
          ],
        ),
      );
}
