import 'package:easy_localization/easy_localization.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../utilities/family_state.dart';
import '../../widgets/snackbar.dart' show snackBarError, snackBarSuccess;
import '../../widgets/family_badge.dart';

/// The family verification screen: what the site says, in the site's own words, and the form when
/// the site allows a request. Nothing is guessed here; every state is drawn from the route.
class FamilyScreen extends ConsumerStatefulWidget {
  /// Replaceable in tests.
  final FamilyClient client;
  final Future<String?> Function()? pickDocument;

  /// The size and type guard for the chosen file. Replaceable in tests, where the picked file
  /// is not read from a real disk.
  final Future<String?> Function(String path)? checkDocument;

  const FamilyScreen(
      {super.key,
      this.client = const FamilyClient(),
      this.pickDocument,
      this.checkDocument});

  @override
  ConsumerState<FamilyScreen> createState() => _FamilyScreenState();
}

class _FamilyScreenState extends ConsumerState<FamilyScreen> {
  FamilyState? _state;
  bool _loading = true;
  bool _busy = false;
  bool _failed = false;
  String? _filePath;
  final _name = TextEditingController();
  final _message = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    final s = await widget.client.state();
    if (!mounted) return;
    setState(() {
      _state = s;
      _loading = false;
      _failed = s == null;
    });
  }

  Future<void> _pick() async {
    String? path;
    if (widget.pickDocument != null) {
      path = await widget.pickDocument!.call();
    } else {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: kFamilyIdExtensions,
        withData: false,
      );
      path = picked?.files.single.path;
    }
    if (path == null || !mounted) return;
    final problem = await (widget.checkDocument ?? familyIdProblem)(path);
    if (!mounted) return;
    if (problem != null) {
      ScaffoldMessenger.of(context).showSnackBar(snackBarError(problem));
      return;
    }
    setState(() => _filePath = path);
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_name.text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(snackBarError(tr('Enter your full name')));
      return;
    }
    if (_filePath == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(snackBarError(tr('Attach your ID document')));
      return;
    }
    setState(() => _busy = true);
    final r = await widget.client.request(
      fullName: _name.text,
      filePath: _filePath!,
      message: _message.text,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
        r.ok ? snackBarSuccess(r.message) : snackBarError(r.message));
    if (r.ok) {
      setState(() {
        _filePath = null;
        _message.clear();
      });
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Al-Sorori family verification'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _failed
              ? _failedBody()
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    ..._stateBody(_state ?? FamilyState.unknown),
                    if ((_state ?? FamilyState.unknown).canOpenForm) ..._formBody(),
                  ],
                ),
    );
  }

  Widget _failedBody() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr('The site did not answer. Try again.'),
                textAlign: TextAlign.center),
            const SizedBox(height: 12),
            TextButton(
                key: const Key('family_retry'),
                onPressed: _load,
                child: Text(tr('Try again'))),
          ]),
        ),
      );

  List<Widget> _stateBody(FamilyState s) {
    final when = (DateTime? d) =>
        d == null ? '' : DateFormat('d MMM yyyy, HH:mm').format(d);
    switch (s.status) {
      case FamilyStatus.approved:
        return [
          Row(children: [
            const FamilyBadge(size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Text(tr('Your Al-Sorori family membership is verified'),
                  key: const Key('family_approved'),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ]),
          if (s.decidedAt != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('${tr('Verified on')} ${when(s.decidedAt)}'),
            ),
        ];
      case FamilyStatus.pending:
        return [
          Text(tr('Your request is with the family administrators'),
              key: const Key('family_pending'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          if (s.requestedAt != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('${tr('Sent on')} ${when(s.requestedAt)}'),
            ),
        ];
      case FamilyStatus.rejected:
      case FamilyStatus.revoked:
        return [
          Text(
              s.status == FamilyStatus.revoked
                  ? tr('Your family membership was withdrawn')
                  : tr('Your family request was not approved'),
              key: const Key('family_refused'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          if (s.reason.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Container(
                key: const Key('family_reason'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                /* the site's sentence, word for word: it is the only place the reason exists */
                child: Text(s.reason),
              ),
            ),
          if (!s.canRequest && s.nextRequestAt != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                  '${tr('You can ask again on')} ${when(s.nextRequestAt)}',
                  key: const Key('family_next_request')),
            ),
        ];
      default:
        return [
          Text(tr('Al-Sorori family verification'),
              key: const Key('family_none'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(tr(
              'Send your full name and a photo of your ID. The family administrators review it.')),
        ];
    }
  }

  List<Widget> _formBody() => [
        const SizedBox(height: 18),
        TextField(
          key: const Key('family_name'),
          controller: _name,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
              labelText: tr('Full name'), border: const OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const Key('family_pick'),
          onPressed: _busy ? null : _pick,
          icon: const Icon(Icons.attach_file),
          label: Text(_filePath == null
              ? tr('Attach your ID document')
              : _filePath!.split(RegExp(r'[/\\]')).last),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('family_message'),
          controller: _message,
          maxLines: 3,
          decoration: InputDecoration(
              labelText: tr('Message (optional)'),
              border: const OutlineInputBorder()),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('family_submit'),
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : Text(tr('Send the request')),
        ),
      ];
}
