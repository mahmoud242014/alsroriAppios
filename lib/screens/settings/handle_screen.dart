import 'package:flutter/material.dart';

import '../../utilities/user_identity.dart';
import 'handle_request_view.dart';
import 'handle_service.dart';

/// The routed screen: reads the member's handle state, then hands it to the view.
///
/// Every answer the service can give is handled here - missing endpoint, denied, nothing back -
/// and a submit cannot be started twice while one is in flight.
class HandleScreen extends StatefulWidget {
  const HandleScreen({super.key, this.service});

  final HandleService? service;

  @override
  State<HandleScreen> createState() => _HandleScreenState();
}

class _HandleScreenState extends State<HandleScreen> {
  HandleService get _service => widget.service ?? handleService;
  HandleState? _state;
  bool _loading = true;
  bool _saving = false;
  bool _missing = false;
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
      _missing = false;
    });
    final result = await _service.read();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _missing = result.missingEndpoint;
      _error = result.error;
      _state = result.state ?? _state;
    });
  }

  Future<void> _submit(String handle) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final result = await _service.request(handle);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _missing = result.missingEndpoint;
      _error = result.error;
      if (result.state != null) _state = result.state;
    });
    /* only refetch when the submit came back without a state: a submit that answered with the new
       state would otherwise be overwritten by an older read */
    if (result.error == null && !result.missingEndpoint && result.state == null) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_missing) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('اسم المستخدم العلني')),
          body: const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('الخدمة غير متاحة الآن. حاول مرة أخرى بعد قليل.', textAlign: TextAlign.center),
            ),
          ),
        ),
      );
    }
    return HandleRequestView(
      state: _state ?? const HandleState(),
      saving: _saving,
      error: _error,
      onSubmit: _submit,
    );
  }
}
