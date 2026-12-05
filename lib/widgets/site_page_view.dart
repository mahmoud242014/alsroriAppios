import 'dart:ui' as ui;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../common/config.dart' show apiURL;
import '../utilities/functions.dart' show getSharedPref;

/// Read-only in-app view of a page on the site itself.
///
/// Some things exist only on the website (market orders, event attendees, the admin panel and
/// support tickets). Instead of guessing their payloads or parsing their HTML, the app shows the
/// site's own page in a viewer: no system browser, no new tab, and navigation is kept inside the
/// site so the viewer cannot be used to wander off to arbitrary links.

/// Session token sent with the page request and set as a cookie for the site's domain.
/// Replaceable in tests.
Future<String> Function() sitePageToken = () async => (await getSharedPref('x-auth-token')) ?? '';

/// Absolute site URL for [path], or '' when the path is not a plain site path.
String sitePageUrl(String path) {
  var p = path.trim();
  if (p.isEmpty || p.startsWith('//')) return '';
  if (p.startsWith('/')) p = p.substring(1);
  if (p.isEmpty || p.startsWith('/')) return '';
  /* only a plain relative path: no scheme, no host, no traversal, no backslashes */
  if (p.contains(':') || p.contains('..') || p.contains('\\')) return '';
  return '$apiURL/$p';
}

/// True for the site's own pages, including the www host.
bool isSiteTarget(String url) {
  final u = Uri.tryParse(url.trim());
  if (u == null || (u.scheme != 'http' && u.scheme != 'https')) return false;
  return u.host == 'alsrori.com' || u.host == 'www.alsrori.com';
}

/// Opens one site page inside the app. Returns false when there is nothing to open.
Future<bool> openSitePage(BuildContext? context, String path, {String? title}) async {
  final url = sitePageUrl(path);
  if (context == null || url.isEmpty) return false;
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SitePageScreen(url: url, title: title)));
  return true;
}

class SitePageScreen extends StatefulWidget {
  final String url;
  final String? title;
  const SitePageScreen({super.key, required this.url, this.title});

  @override
  State<SitePageScreen> createState() => _SitePageScreenState();
}

class _SitePageScreenState extends State<SitePageScreen> {
  WebViewController? _c;
  int _progress = 0;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    String token = '';
    try {
      token = await sitePageToken();
    } catch (_) {
      token = '';
    }
    /* the site's own web session is cookie based: hand it the app's token as a cookie too,
       best effort - an older or unknown cookie API must not break the viewer */
    if (token.isNotEmpty) {
      try {
        await WebViewCookieManager().setCookie(WebViewCookie(
          name: 'x-auth-token',
          value: token,
          domain: 'alsrori.com',
          path: '/',
        ));
      } catch (_) {/* cookie unavailable: the header below still goes with the request */}
    }
    if (!mounted) return;
    try {
      final c = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setNavigationDelegate(NavigationDelegate(
          onProgress: (p) => mounted ? setState(() => _progress = p) : null,
          onNavigationRequest: (r) => isSiteTarget(r.url) ? NavigationDecision.navigate : NavigationDecision.prevent,
        ));
      await c.loadRequest(Uri.parse(widget.url), headers: token.isEmpty ? const {} : {'x-auth-token': token});
      if (mounted) setState(() => _c = c);
    } catch (_) {
      if (mounted) setState(() => _c = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title ?? tr('On the site'),
            textDirection: ui.TextDirection.ltr, style: const TextStyle(fontSize: 15)),
        leading: IconButton(
            key: const ValueKey('site-page-close'),
            icon: const Icon(Icons.close),
            tooltip: tr('Close'),
            onPressed: () => Navigator.of(context).maybePop()),
        bottom: _progress > 0 && _progress < 100
            ? PreferredSize(
                preferredSize: const Size.fromHeight(2),
                child: LinearProgressIndicator(value: _progress / 100))
            : null,
      ),
      body: _c == null
          ? Center(
              key: const ValueKey('site-page-unavailable'),
              child: Text(tr('This page cannot be shown here.')))
          : WebViewWidget(controller: _c!),
    );
  }
}
