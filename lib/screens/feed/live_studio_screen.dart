import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/live_api.dart';
import '../../utilities/live_engine.dart';
import 'live_host_screen.dart';
import 'live_watch_screen.dart';

/// Going live from the app.
///
/// The studio itself is [LiveHostScreen]: the title, the category, the tips switch, the cover and
/// the start and end buttons. This screen supplies what the studio cannot own: the camera. It joins
/// the room the site answers with as its broadcaster, shows the host their own picture, and takes
/// the cover frame from it.
///
/// The camera opens when the live starts, not before: the app has no Agora app id until the site
/// answers the start, and the site's own studio gets one from its page. A pre-live preview needs
/// either that app id on a route the app can read or a plain camera preview; neither exists here
/// yet, and the box says so instead of showing a fake.
class LiveStudioScreen extends StatefulWidget {
  const LiveStudioScreen({super.key});

  @override
  State<LiveStudioScreen> createState() => _LiveStudioScreenState();
}

class _LiveStudioScreenState extends State<LiveStudioScreen> {
  LiveEngine? _engine;
  double? _aspect;

  @override
  void dispose() {
    final e = _engine;
    _engine = null;
    if (e != null) {
      e.leave();
      e.dispose();
    }
    super.dispose();
  }

  Future<void> _started(LiveCredentials c) async {
    try {
      final e = await createLiveEngine();
      await e.join(credentials: c, host: true);
      if (!mounted) {
        await e.dispose();
        return;
      }
      e.streamAspect.addListener(_onAspect);
      setState(() {
        _engine = e;
        _aspect = e.streamAspect.value;
      });
    } catch (_) {
      /* the live exists on the site even if the app cannot publish: say it plainly rather than
         leaving the host believing they are on air */
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..removeCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(tr('The camera could not start. End the live and try again.'))));
      }
    }
  }

  void _onAspect() {
    final a = _engine?.streamAspect.value;
    if (mounted && a != _aspect) setState(() => _aspect = a);
  }

  @override
  Widget build(BuildContext context) {
    return LiveHostScreen(
      streamAspect: _aspect,
      previewBuilder: (live) {
        final view = _engine?.localView(key: const ValueKey('live_host_camera'));
        if (view != null) return view;
        return Container(
          color: const Color(0xFF15171A),
          alignment: Alignment.center,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.videocam_outlined, color: Colors.white24, size: 56),
            const SizedBox(height: 10),
            Text(tr('Your camera opens when the live starts'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white38, fontSize: 12)),
          ]),
        );
      },
      coverCapture: () async => await _engine?.captureCover() ?? '',
      onStarted: _started,
      onLive: (postId) {
        /* the host can look at their own room the way a viewer sees it */
        Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => LiveWatchScreen(postId: postId)));
      },
    );
  }
}
