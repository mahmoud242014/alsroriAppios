import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens a link that belongs to somebody else, in the browser, on purpose.
///
/// A person's own website, a social handle, an advertiser's landing page: these are not the app's
/// screens and never will be. They leave the app, so the person is told first and the app is still
/// there when they come back. The site's own pages never come through here.
Future<bool> Function(Uri uri) externalLauncher = (uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

/// True when [raw] is a plain web address that can leave the app.
///
/// The site's own pages are refused here on purpose: they are the app's job, and sending one to
/// the browser would be exactly the thing this app is getting rid of.
bool isExternalWebLink(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null) return false;
  if (uri.scheme != 'http' && uri.scheme != 'https') return false;
  if (uri.host.isEmpty) return false;
  final host = uri.host.toLowerCase();
  if (host == 'alsrori.com' || host == 'www.alsrori.com') return false;
  return true;
}

/// Shows where the link goes, then opens it. Returns true when it was opened.
Future<bool> openExternalLink(BuildContext context, String raw) async {
  if (!isExternalWebLink(raw)) return false;
  final uri = Uri.parse(raw.trim());
  final host = uri.host;
  final go = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      key: const ValueKey('external-link-dialog'),
      title: Text(tr('Open in your browser?')),
      content: Text('$host\n\n${tr('This link leaves the app.')}',
          style: const TextStyle(height: 1.35)),
      actions: [
        TextButton(
          key: const ValueKey('external-link-cancel'),
          onPressed: () => Navigator.of(c).pop(false),
          child: Text(tr('Cancel')),
        ),
        FilledButton(
          key: const ValueKey('external-link-open'),
          onPressed: () => Navigator.of(c).pop(true),
          child: Text(tr('Open')),
        ),
      ],
    ),
  );
  if (go != true) return false;
  try {
    return await externalLauncher(uri);
  } catch (_) {
    return false;
  }
}
