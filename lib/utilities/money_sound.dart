import 'dart:convert';
import 'dart:io';

import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../assets/money_sent_sound.dart';

/// The chime that confirms money left the wallet. Replaceable in tests, where no audio
/// platform exists. It is only ever called on a confirmed success: a failure, a refusal or
/// an unknown outcome stays silent.
Future<void> Function({required bool enabled}) playMoneySent = _playMoneySent;

/// The chime's bytes, decoded once from the constant that travels with the source.
final List<int> moneySentSoundBytes = base64Decode(moneySentSoundBase64);

/// The chime as a file the player can open. It is written once into the app's temporary
/// directory, so nothing is decoded or written on every transfer.
Future<File> moneySentSoundFile() async {
  final f = File('${Directory.systemTemp.path}/alsrori_money_sent.mp3');
  if (!await f.exists() || await f.length() != moneySentSoundBytes.length) {
    await f.writeAsBytes(moneySentSoundBytes, flush: true);
  }
  return f;
}

/// Whether the person hears app sounds at all, from the app's own sound setting. A setting
/// the site did not send counts as on, the way the rest of the app treats a missing flag.
bool soundsOn(Map<String, dynamic>? user) {
  final v = user?['chat_sound'];
  return !(v == false || v == 0 || v == '0');
}

Future<void> _playMoneySent({required bool enabled}) async {
  if (!enabled) return;
  final p = AudioPlayer();
  try {
    /* ambient keeps the phone's silent switch in charge on iOS; notification usage on
       Android so the chime does not take audio focus away from anything */
    await p.setAudioContext(AudioContext(
      android: const AudioContextAndroid(
        usageType: AndroidUsageType.notificationEvent,
        audioFocus: AndroidAudioFocus.none,
        contentType: AndroidContentType.sonification,
      ),
      iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient, options: const {}),
    ));
    await p.setReleaseMode(ReleaseMode.stop);
    final f = await moneySentSoundFile();
    await p.play(DeviceFileSource(f.path));
  } catch (_) {
    /* a device that cannot play it must never affect the transfer result */
  }
  /* the clip is 1.05s; release the player afterwards instead of holding a handle */
  Future<void>.delayed(const Duration(seconds: 2), () => p.dispose());
}

/* ---- the site's branded waiting card, shared by the gift and the money send ---- */

/* The site's waiting card for a gift or a transfer: dimmed page, dark card, logo, blue ring,
   one line of text. Values taken from the site's own stylesheet (#alsrori-wait). */

const Color kAlsroriWaitScrim = Color(0xB8090C18);
const Color kAlsroriWaitCard = Color(0xFF111A2E);
const Color kAlsroriWaitText = Color(0xFFE9EEFC);
const Color kAlsroriWaitRing = Color(0xFF4F7CFF);
const Duration kAlsroriWaitGuard = Duration(seconds: 25);
const String kAlsroriLogoAsset = 'assets/images/brand/alsrori_logo.png';

OverlayEntry? _waitEntry;
bool _waitInserted = false;
Timer? _waitGuard;

/// Shows the card until [hideAlsroriWait] runs. Calling it twice drops the older card first.
OverlayEntry? showAlsroriWait(BuildContext context, String text) {
  hideAlsroriWait();
  final entry = OverlayEntry(builder: (_) => AlsroriWaitOverlay(text: text));
  Overlay.of(context, rootOverlay: true).insert(entry);
  _waitEntry = entry;
  /* the entry's own mounted is only true once built, and the answer can land before that */
  _waitInserted = true;
  _waitGuard = Timer(kAlsroriWaitGuard, () {
    if (identical(_waitEntry, entry)) hideAlsroriWait();
  });
  return entry;
}

/// Drops the card. Safe to call when nothing is shown, and safe inside a frame.
void hideAlsroriWait() {
  _waitGuard?.cancel();
  _waitGuard = null;
  final e = _waitEntry;
  final inserted = _waitInserted;
  _waitEntry = null;
  _waitInserted = false;
  if (e != null && inserted) e.remove();
}

class AlsroriWaitOverlay extends StatelessWidget {
  const AlsroriWaitOverlay({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: AbsorbPointer(
        child: Material(
          type: MaterialType.transparency,
          child: ColoredBox(
            key: const Key('alsrori_wait'),
            color: kAlsroriWaitScrim,
            child: Center(
              child: Container(
                constraints: const BoxConstraints(minWidth: 230),
                padding: const EdgeInsets.fromLTRB(30, 26, 30, 24),
                decoration: BoxDecoration(
                  color: kAlsroriWaitCard,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0x14FFFFFF)),
                  boxShadow: const [
                    BoxShadow(color: Color(0x73000000), blurRadius: 60, offset: Offset(0, 20)),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset(kAlsroriLogoAsset,
                        key: const Key('alsrori_wait_logo'), height: 46, fit: BoxFit.contain),
                    const SizedBox(height: 14),
                    const _WaitRing(),
                    const SizedBox(height: 14),
                    Text(text,
                        key: const Key('alsrori_wait_text'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: kAlsroriWaitText, fontSize: 14, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WaitRing extends StatefulWidget {
  const _WaitRing();

  @override
  State<_WaitRing> createState() => _WaitRingState();
}

class _WaitRingState extends State<_WaitRing> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RotationTransition(
      turns: _c,
      child: const SizedBox(
          width: 34, height: 34, child: CustomPaint(painter: _RingPainter())));
}

class _RingPainter extends CustomPainter {
  const _RingPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2 - 1.5;
    final c = Offset(size.width / 2, size.height / 2);
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = const Color(0x26FFFFFF));
    canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        -1.5708,
        1.5708,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = kAlsroriWaitRing);
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) => false;
}
