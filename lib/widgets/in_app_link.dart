import 'dart:ui' as ui;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// True for the only targets the app will load: plain http(s) with a host.
bool isWebTarget(String url) {
  final u = Uri.tryParse(url.trim());
  return u != null && (u.scheme == 'http' || u.scheme == 'https') && u.host.isNotEmpty;
}

/// Opens ONE link inside the app (never the system browser). It is a single-page
/// viewer with a visible host, a back/close bar and a block on non-http(s) schemes,
/// not a replacement for any native screen.
Future<bool> openInApp(BuildContext? context, String url) async {
  if (context == null || !isWebTarget(url)) return false;
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => InAppLinkScreen(url: url.trim())));
  return true;
}

class InAppLinkScreen extends StatefulWidget {
  final String url;
  const InAppLinkScreen({super.key, required this.url});
  @override
  State<InAppLinkScreen> createState() => _InAppLinkScreenState();
}

class _InAppLinkScreenState extends State<InAppLinkScreen> {
  WebViewController? _c;
  int _progress = 0;
  String _host = '';

  @override
  void initState() {
    super.initState();
    _host = Uri.parse(widget.url).host;
    try {
      _c = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setNavigationDelegate(NavigationDelegate(
          onProgress: (p) => mounted ? setState(() => _progress = p) : null,
          onPageStarted: (u) {
            final h = Uri.tryParse(u)?.host ?? '';
            if (mounted && h.isNotEmpty) setState(() => _host = h);
          },
          onNavigationRequest: (r) => isWebTarget(r.url) ? NavigationDecision.navigate : NavigationDecision.prevent,
        ))
        ..loadRequest(Uri.parse(widget.url));
    } catch (_) {
      _c = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_host, textDirection: ui.TextDirection.ltr, style: const TextStyle(fontSize: 14)),
        leading: IconButton(key: const ValueKey('link-close'), icon: const Icon(Icons.close), tooltip: tr('Close'), onPressed: () => Navigator.of(context).maybePop()),
        bottom: _progress > 0 && _progress < 100 ? PreferredSize(preferredSize: const Size.fromHeight(2), child: LinearProgressIndicator(value: _progress / 100)) : null,
      ),
      body: _c == null ? Center(child: Text(tr('This page cannot be shown here.'))) : WebViewWidget(controller: _c!),
    );
  }
}
