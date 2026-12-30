import 'package:flutter/material.dart';

import '../../utilities/functions.dart' show getSharedPref;
import '../../widgets/brand_logo.dart';

/// Shown while the app starts.
///
/// It paints before the app's theme exists, so it reads the mode the person chose last time and
/// draws that colour: the site's own default is night, and a white flash before a dark app is the
/// first thing anyone notices. The logo keeps its own colours and sits on a light rounded plate, so
/// it stays readable on either background without redrawing the brand.
class LoadingScreen extends StatefulWidget {
  const LoadingScreen({super.key, this.debugDark});

  /// Test seam: draw the splash in a chosen mode without touching stored preferences.
  final bool? debugDark;

  @override
  State<LoadingScreen> createState() => _LoadingScreenState();
}

class _LoadingScreenState extends State<LoadingScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  /// The site's default is night; a stored choice wins, exactly as the app's theme provider reads it.
  bool _dark = true;

  @override
  void initState() {
    super.initState();
    if (widget.debugDark != null) {
      _dark = widget.debugDark!;
      return;
    }
    getSharedPref('x-theme-mode').then((mode) {
      if (!mounted) return;
      final value = '${mode ?? ''}'.toLowerCase();
      if (value == 'light') setState(() => _dark = false);
      if (value == 'dark') setState(() => _dark = true);
    }).catchError((Object _) {});
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final logoWidth = (size.width * 0.7).clamp(180.0, 420.0);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: _dark ? const Color(0xFF101418) : Colors.white,
        body: Stack(
          children: [
            Center(
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.97, end: 1.03).animate(
                  CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
                ),
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: BrandLogo(width: logoWidth),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 64,
              child: Center(
                child: SizedBox(
                  width: 120,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      minHeight: 3,
                      backgroundColor: _dark ? const Color(0xFF2A2F3A) : const Color(0xFFE9E7FF),
                      valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF5B5BE6)),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
