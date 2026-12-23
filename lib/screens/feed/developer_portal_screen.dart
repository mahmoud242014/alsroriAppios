import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../providers/user_provider.dart';
import '../../utilities/accounts.dart' show accountIdOf;
import '../../utilities/functions.dart' show sendAPIRequest;
import '../../utilities/webview_session.dart' as session;

/// The site's developer portal, carried as its own pages rather than rebuilt as a screen.
///
/// `/developers`, `/developers/apps`, `/developers/new`, `/developers/edit/<app_auth_id>` and
/// `/developers/share` hold API keys, secrets and OAuth settings. There is no JSON route behind
/// them, and a rebuilt screen would have to keep a copy of every secret field the site adds. So the
/// app opens the site's own pages, the way it already opens a game's page.
///
/// The app's own token never travels in a URL. `POST feed/sso/token` mints a 64-hex nonce that is
/// good for one use and sixty seconds, and the site answers with the page already signed in; the
/// cookie it sets carries the rest of the visit. A nonce is asked for once, when the screen opens —
/// never on every navigation — and again only if the site sends the webview back to its sign-in.
Future<Map<String, dynamic>> Function(String path) ssoTokenRequest =
    (path) async => await sendAPIRequest('feed/sso/token', method: 'POST', body: {'path': path});

String developerPortalUrl(String path) {
  final clean = path.trim().isEmpty ? '/developers' : path.trim();
  final withSlash = clean.startsWith('/') ? clean : '/$clean';
  return 'https://alsrori.com$withSlash';
}

/// The signed-in address from the site's answer, or null when it did not send one.
String? ssoUrlFrom(Map<String, dynamic> response) {
  final body = response['body'];
  final data = body is Map ? body['data'] : null;
  final url = data is Map ? '${data['url'] ?? ''}'.trim() : '';
  return url.isEmpty ? null : url;
}

/// Whether the site bounced the webview to its sign-in, which means the nonce is spent.
bool isSiteSignIn(String url) {
  final u = url.toLowerCase();
  return u.contains('/signin') || u.contains('/login') || u.contains('/google-signin');
}

class DeveloperPortalScreen extends ConsumerStatefulWidget {
  final String path;
  final String? title;
  const DeveloperPortalScreen({super.key, this.path = '/developers', this.title});

  @override
  ConsumerState<DeveloperPortalScreen> createState() => _DeveloperPortalScreenState();
}

class _DeveloperPortalScreenState extends ConsumerState<DeveloperPortalScreen> {
  late final WebViewController _web = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setNavigationDelegate(NavigationDelegate(
      onPageStarted: (_) {
        if (mounted) setState(() => _loading = true);
      },
      onPageFinished: (_) {
        if (mounted) setState(() => _loading = false);
      },
      onUrlChange: (change) {
        final url = change.url ?? '';
        /* the site sent us to its sign-in: the nonce was spent, so one more is minted, once */
        if (isSiteSignIn(url) && !_renewed) {
          _renewed = true;
          _open();
        }
      },
    ));

  bool _loading = true;
  bool _renewed = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    /* the portal's webview has a session of its own: it is bound to the account in use, and a
       different account since the last visit clears the old one before a nonce is asked for */
    session.lastPortalController = _web;
    _open();
  }

  Future<void> _open() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    await session.bindPortalToAccount(accountIdOf(ref.read(userProvider)));
    if (!mounted) return;
    String? url;
    try {
      url = ssoUrlFrom(await ssoTokenRequest(widget.path));
    } catch (_) {
      url = null;
    }
    if (!mounted) return;
    if (url == null) {
      setState(() {
        _loading = false;
        _failed = true;
      });
      return;
    }
    await _web.loadRequest(Uri.parse(url));
  }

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
            /* a reload is a fresh visit: the previous nonce is spent, so a new one is minted */
            onPressed: () {
              _renewed = false;
              _open();
            },
          ),
        ],
      ),
      body: _failed
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(tr('Could not open the developer portal. Try again later.'),
                      key: const ValueKey('developer_portal_error'), textAlign: TextAlign.center),
                ),
                TextButton(
                  key: const ValueKey('developer_portal_retry'),
                  onPressed: () {
                    _renewed = false;
                    _open();
                  },
                  child: Text(tr('Retry')),
                ),
              ]),
            )
          : Stack(children: [
              WebViewWidget(key: const ValueKey('developer_portal_web'), controller: _web),
              if (_loading) const LinearProgressIndicator(minHeight: 2),
            ]),
    );
  }
}
