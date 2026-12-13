import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'widgets/site_page_view.dart' show allowSiteMedia;

/// Throwaway entry point for one question: can a page inside the app's WebView reach the camera?
///
/// Build with `-t lib/probe_main.dart`. It asks for the app's own camera and microphone
/// permission, then loads a page that calls `getUserMedia` and shows the result of the call, so
/// the answer is a line of text on the screen instead of a guess about a black rectangle.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _ProbeApp());
}

/// A page that asks the browser for the camera and draws what it gets. Public, no login.
const probePage = 'https://webrtc.github.io/samples/src/content/getusermedia/gum/';

class _ProbeApp extends StatelessWidget {
  const _ProbeApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Camera probe',
      debugShowCheckedModeBanner: false,
      home: const _ProbeScreen(),
    );
  }
}

class _ProbeScreen extends StatefulWidget {
  const _ProbeScreen();

  @override
  State<_ProbeScreen> createState() => _ProbeScreenState();
}

class _ProbeScreenState extends State<_ProbeScreen> {
  WebViewController? _web;
  Timer? _tick;
  String _permissions = 'not asked yet';
  String _report = 'waiting for the page';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _report = 'waiting for the page';
    });
    /* the app has to hold the device permissions itself: granting the page's request inside the
       WebView is not enough on either platform */
    var camera = await Permission.camera.status;
    if (!camera.isGranted) camera = await Permission.camera.request();
    var microphone = await Permission.microphone.status;
    if (!microphone.isGranted) microphone = await Permission.microphone.request();
    if (!mounted) return;
    setState(() {
      _permissions = 'app permission: camera ${camera.name}, microphone ${microphone.name}';
    });

    late final WebViewController controller;
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) => _read(controller),
        onWebResourceError: (e) {
          if (!mounted || e.isForMainFrame != true) return;
          setState(() => _report = 'page failed: ${e.description}');
        },
      ));
    await allowSiteMedia(controller);
    try {
      await controller.loadRequest(Uri.parse(probePage));
    } catch (e) {
      if (mounted) setState(() => _report = 'load failed: $e');
    }
    if (!mounted) return;
    setState(() {
      _web = controller;
      _busy = false;
    });
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(milliseconds: 1500), (_) => _read(controller));
  }

  /// What the page itself says: the size of the picture it is showing, or the error it hit.
  Future<void> _read(WebViewController controller) async {
    try {
      final raw = await controller.runJavaScriptReturningResult('''
(function () {
  var v = document.querySelector('video');
  var body = document.body ? document.body.innerText : '';
  var picture = v ? (v.videoWidth + 'x' + v.videoHeight + ' ready' + v.readyState) : 'no video element';
  return picture + ' | page: ' + body.replace(/\\s+/g, ' ').slice(0, 160);
})()
''');
      var text = raw.toString();
      if (text.length > 1 && text.startsWith('"') && text.endsWith('"')) {
        text = text.substring(1, text.length - 1);
      }
      if (mounted) setState(() => _report = text);
    } catch (e) {
      if (mounted) setState(() => _report = 'javascript failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final web = _web;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(children: [
          Container(
            width: double.infinity,
            color: const Color(0xFF14213D),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Camera inside the WebView',
                  key: Key('probe_title'),
                  style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(_permissions,
                  key: const Key('probe_permissions'),
                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
              const SizedBox(height: 6),
              Text(_report,
                  key: const Key('probe_report'),
                  style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.35)),
              const SizedBox(height: 6),
              Row(children: [
                TextButton(
                  key: const Key('probe_retry'),
                  onPressed: _busy ? null : _start,
                  child: const Text('Ask again and reload'),
                ),
              ]),
            ]),
          ),
          Expanded(
            child: web == null
                ? const Center(child: CircularProgressIndicator())
                : WebViewWidget(controller: web),
          ),
        ]),
      ),
    );
  }
}
