import 'dart:async';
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

/// Lets a page inside the viewer use the camera and the microphone.
///
/// A page asks the WebView for the device, the WebView asks the app, and the app has to answer:
/// with no answer `getUserMedia` is refused and a call page inside the viewer shows nothing but a
/// black rectangle. Only camera and microphone are granted; anything else the page asks for is
/// refused. The app's own runtime permission still has to be held before this helps.
Future<void> allowSiteMedia(WebViewController controller) async {
  try {
    await controller.platform.setOnPlatformPermissionRequest((request) async {
      final wantsDevice = request.types.contains(WebViewPermissionResourceType.camera) ||
          request.types.contains(WebViewPermissionResourceType.microphone);
      if (wantsDevice) {
        await request.grant();
      } else {
        await request.deny();
      }
    });
  } catch (_) {
    /* a platform without the hook keeps refusing, exactly as it did before */
  }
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
  String? _problem;
  Timer? _watchdog;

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
          onProgress: (p) {
            if (!mounted) return;
            setState(() => _progress = p);
            if (p >= 100) _watchdog?.cancel();
          },
          onWebResourceError: (e) {
            /* the page never arrived: say so instead of leaving the bar moving forever */
            if (!mounted || e.isForMainFrame != true) return;
            setState(() => _problem = e.description.isEmpty
                ? tr('The site did not answer.')
                : '${tr('The site did not answer.')} (${e.description})');
          },
          onNavigationRequest: (r) => isSiteTarget(r.url) ? NavigationDecision.navigate : NavigationDecision.prevent,
        ));
      /* a call page inside the viewer needs the camera: answer its request before it loads */
      await allowSiteMedia(c);
      await c.loadRequest(Uri.parse(widget.url), headers: token.isEmpty ? const {} : {'x-auth-token': token});
      if (mounted) setState(() => _c = c);
      /* A page that never reaches 100 is the failure he actually sees: the site's own splash sits
         there and the bar creeps forever. After this long, stop pretending and offer a retry. */
      _watchdog?.cancel();
      _watchdog = Timer(const Duration(seconds: 25), () {
        if (!mounted || _progress >= 100) return;
        setState(() => _problem = tr('The site did not finish loading this page.'));
      });
    } catch (_) {
      if (mounted) setState(() => _c = null);
    }
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    super.dispose();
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
      body: _problem != null
          ? Center(
              key: const ValueKey('site-page-problem'),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_problem!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(
                    key: const ValueKey('site-page-retry'),
                    onPressed: () {
                      setState(() {
                        _problem = null;
                        _progress = 0;
                        _c = null;
                      });
                      _open();
                    },
                    child: Text(tr('Try again')),
                  ),
                ]),
              ))
          : _c == null
              ? Center(
                  key: const ValueKey('site-page-unavailable'),
                  child: Text(tr('This page cannot be shown here.')))
              : WebViewWidget(controller: _c!),
    );
  }
}
