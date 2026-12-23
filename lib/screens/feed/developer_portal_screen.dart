import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// The site's developer portal, carried as its own pages rather than rebuilt as a screen.
///
/// `/developers`, `/developers/apps`, `/developers/new`, `/developers/edit/<app_auth_id>` and
/// `/developers/share` hold API keys, secrets and OAuth settings. There is no JSON route behind
/// them, and a rebuilt screen would have to keep a copy of every secret field the site adds. So the
/// app opens the site's own pages, the way it already opens a game's page.
///
/// The webview keeps its own session: the first visit asks for the site's login, and the cookie it
/// sets then carries the portal until it expires. The app's own token is not shared with it.
String developerPortalUrl(String path) {
  final clean = path.trim().isEmpty ? '/developers' : path.trim();
  final withSlash = clean.startsWith('/') ? clean : '/$clean';
  return 'https://alsrori.com$withSlash';
}

class DeveloperPortalScreen extends StatefulWidget {
  final String path;
  final String? title;
  const DeveloperPortalScreen({super.key, this.path = '/developers', this.title});

  @override
  State<DeveloperPortalScreen> createState() => _DeveloperPortalScreenState();
}

class _DeveloperPortalScreenState extends State<DeveloperPortalScreen> {
  late final WebViewController _web = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setNavigationDelegate(NavigationDelegate(
      onPageStarted: (_) {
        if (mounted) setState(() => _loading = true);
      },
      onPageFinished: (_) {
        if (mounted) setState(() => _loading = false);
      },
    ))
    ..loadRequest(Uri.parse(developerPortalUrl(widget.path)));

  bool _loading = true;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title ?? tr('Developer portal')),
        actions: [
          IconButton(
            key: const ValueKey('developer_portal_reload'),
            tooltip: tr('Reload'),
            icon: const Icon(Icons.refresh),
            onPressed: () => _web.reload(),
          ),
        ],
      ),
      body: Stack(children: [
        WebViewWidget(key: const ValueKey('developer_portal_web'), controller: _web),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
      ]),
    );
  }
}
