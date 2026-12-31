import 'dart:math';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';

/// Replaceable in tests. Real calls go through sendAPIRequest.
Future<Map<String, dynamic>> Function(String endpoint, {String method, Map<String, dynamic>? body, Map<String, dynamic>? query}) verificationApi =
    (endpoint, {method = 'GET', body, query}) => sendAPIRequest(endpoint, method: method, body: body, queryParameters: query);

/// Replaceable in tests: picks and uploads one document image through data/upload (x-image handle),
/// returns the server path. Real pick uses the app's own sheet.
Future<String?> Function(BuildContext context, void Function(bool) setUploading) verificationPickUpload =
    (context, setUploading) => showImageUploadOptions(context: context, handle: 'x-image', multiple: false, setUploadingState: setUploading);

/// Test hook: --dart-define=FX_COVER=<source> skips the picker (fixture only; empty in normal builds).
const _fxDoc = String.fromEnvironment('FX_COVER');

String _s(dynamic v) => v == null ? '' : '$v';

/// event_id for a write: 8-64 of [A-Za-z0-9_-]. A retry after a rejected or unknown outcome
/// reuses the same id so the server returns the stored result.
String _eid() {
  const c = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-';
  final r = Random.secure();
  return 'vf_${DateTime.now().millisecondsSinceEpoch}_${List.generate(10, (_) => c[r.nextInt(c.length)]).join()}';
}

/// Verification requests (GET/POST feed/settings/verification). For a user: VerificationScreen().
/// For a page: VerificationScreen(type: 'page', id: pageId) - the site also wants the page's
/// business website and address. One pending request at a time; a pending state shows no form.
/// An unknown answer is never re-sent: the status is re-read and the same event_id is kept.
class VerificationScreen extends StatefulWidget {
  final String type;
  final String? id;
  const VerificationScreen({super.key, this.type = 'user', this.id});
  @override
  State<VerificationScreen> createState() => _VerificationScreenState();
}

class _VerificationScreenState extends State<VerificationScreen> {
  Map<String, dynamic> _data = {};
  bool _loading = true, _busy = false, _uploading = false;
  String? _error, _note, _eventId;
  final _msg = TextEditingController();
  final _website = TextEditingController();
  final _address = TextEditingController();
  String? _photo, _passport;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _msg.dispose();
    _website.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    String? err;
    try {
      final r = await verificationApi('feed/settings/verification', query: {'type': widget.type, if (widget.id != null) 'id': widget.id});
      final b = r['body'];
      if (r['statusCode'] == 200 && b is Map && b['status'] == 'success' && b['data'] is Map) {
        _data = Map<String, dynamic>.from(b['data'] as Map);
      } else if (r['statusCode'] == 404) {
        err = tr('This service is not available right now.');
      } else {
        err = tr('Could not load. Try again later.');
      }
    } catch (_) {
      err = tr('Could not load. Try again later.');
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = err;
    });
  }

  /// The site's data.fields is a list of objects ({name, required, kind}), not a
  /// list of names, so a plain contains() never matched and the form rendered with
  /// no message box and no document rows. This reads the entry's name instead.
  Map? _field(String f) {
    final l = _data['fields'];
    if (l is! List) return null;
    for (final e in l) {
      if (e is Map && '${e['name']}' == f) return e;
    }
    return null;
  }

  bool _hasField(String f) => _field(f) != null;

  Future<void> _pick(bool passport) async {
    if (_uploading) return;
    if (_fxDoc.isNotEmpty) {
      setState(() {
        if (passport) {
          _passport = '$_fxDoc-p';
        } else {
          _photo = _fxDoc;
        }
      });
      return;
    }
    final src = await verificationPickUpload(context, (v) {
      if (mounted) setState(() => _uploading = v);
    });
    if (src != null && mounted) setState(() => passport ? _passport = src : _photo = src);
  }

  Future<void> _submit() async {
    if (_busy || _uploading) return;
    if (_hasField('message') && _msg.text.trim().isEmpty) {
      setState(() => _note = tr('Write a short message first.'));
      return;
    }
    if (isTrue(_data['docs_required']) && _hasField('photo') && _photo == null && _passport == null) {
      setState(() => _note = tr('Documents are required for this request.'));
      return;
    }
    setState(() {
      _busy = true;
      _note = null;
    });
    final eid = _eventId ??= _eid();
    final body = <String, dynamic>{
      'type': widget.type,
      if (widget.id != null) 'id': widget.id,
      if (_hasField('message')) 'message': _msg.text.trim(),
      if (_hasField('photo') && _photo != null) 'photo': _photo,
      if (_hasField('passport') && _passport != null) 'passport': _passport,
      'event_id': eid,
    };
    if (widget.type == 'page') {
      body['business_website'] = _website.text.trim();
      body['business_address'] = _address.text.trim();
    }
    String? note;
    var reload = false;
    try {
      final r = await verificationApi('feed/settings/verification', method: 'POST', body: body);
      final b = r['body'];
      final c = r['statusCode'];
      if (c == 200 && b is Map && b['status'] == 'success') {
        _eventId = null;
        note = tr('Request sent.');
        reload = true;
      } else if (c is int && c >= 400 && c < 500 && b is Map && b['message'] != null) {
        note = '${b['message']}';
      } else {
        note = tr('Could not confirm. The status was re-read.');
        reload = true;
      }
    } catch (_) {
      note = tr('Could not confirm. The status was re-read.');
      reload = true;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _note = note;
    });
    if (reload) _load();
  }

  Widget _docRow({required String label, required String? path, required Key pickKey, required Key nameKey, required bool passport}) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      subtitle: path == null ? null : Text(path, key: nameKey, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: TextButton(key: pickKey, onPressed: _uploading ? null : () => _pick(passport), child: Text(tr(path == null ? 'Attach a photo' : 'Change'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null) {
      body = Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(_error!, key: const ValueKey('vf-error')),
        TextButton(key: const ValueKey('vf-retry'), onPressed: _load, child: Text(tr('Retry'))),
      ]));
    } else {
      final status = _s(_data['status']);
      final canSubmit = isTrue(_data['can_submit']);
      final children = <Widget>[
        if (_note != null)
          Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_note!, key: const ValueKey('vf-note'), style: TextStyle(color: Theme.of(context).colorScheme.error))),
      ];
      if (status == 'verified') {
        children.add(ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.verified, color: Theme.of(context).colorScheme.primary),
          title: Text(tr('You are verified.'), key: const ValueKey('vf-status')),
        ));
      } else if (status == 'pending') {
        children.add(ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.hourglass_top),
          title: Text(tr('Your request is pending review.'), key: const ValueKey('vf-status')),
          subtitle: _s(_data['last_request_time']).isEmpty ? null : Text(_s(_data['last_request_time'])),
        ));
      } else {
        if (status == 'declined') {
          children.add(Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(tr('Your request was declined.'), key: const ValueKey('vf-status'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ));
        }
        if (canSubmit) {
          if (isTrue(_data['docs_required'])) {
            children.add(Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(tr('Documents are required for this request.'))));
          }
          if (_hasField('message')) {
            children.add(TextField(
              key: const ValueKey('vf-msg'),
              controller: _msg,
              maxLines: 4,
              decoration: InputDecoration(labelText: tr('Message'), hintText: tr('Tell the site why you should be verified'), border: const OutlineInputBorder()),
            ));
            children.add(const SizedBox(height: 8));
          }
          if (_hasField('photo')) {
            children.add(_docRow(label: tr('Photo ID'), path: _photo, pickKey: const ValueKey('vf-photo'), nameKey: const ValueKey('vf-photo-name'), passport: false));
          }
          if (_hasField('passport')) {
            children.add(_docRow(label: tr('Passport'), path: _passport, pickKey: const ValueKey('vf-passport'), nameKey: const ValueKey('vf-passport-name'), passport: true));
          }
          if (widget.type == 'page') {
            children.add(TextField(key: const ValueKey('vf-website'), controller: _website, decoration: InputDecoration(labelText: tr('Business website'), border: const OutlineInputBorder())));
            children.add(const SizedBox(height: 8));
            children.add(TextField(key: const ValueKey('vf-address'), controller: _address, decoration: InputDecoration(labelText: tr('Business address'), border: const OutlineInputBorder())));
            children.add(const SizedBox(height: 8));
          }
          children.add(const SizedBox(height: 8));
          children.add(FilledButton(
            key: const ValueKey('vf-submit'),
            onPressed: _busy || _uploading ? null : _submit,
            child: Text(tr('Submit request')),
          ));
        } else {
          children.add(Text(tr('Nothing to show here.'), key: const ValueKey('vf-empty')));
        }
      }
      body = ListView(padding: const EdgeInsets.all(16), children: children);
    }
    return Scaffold(appBar: AppBar(title: Text(tr('Verification'))), body: body);
  }
}
