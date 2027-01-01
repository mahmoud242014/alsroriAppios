import 'dart:math' as math;

/// How a gift looks, as the site's admin gifts page sets it.
///
/// The site keeps one row per gift with a display size, an entry and an exit, and its room reads
/// those rows by gift id. The app reads the same rows out of the same payload so the two cannot
/// show the same gift two different ways: nothing here is chosen by the app.
///
/// The values are the site's own words. Sizes: auto, small, medium, large, xlarge. Directions:
/// side (the room's default sideways fade), top, bottom, left, right, centre, scale.
class GiftLook {
  final String size;
  final String enterFrom;
  final String exitTo;

  /// How long the gift stays up before it leaves. The site clamps it to 1..60 and reads 0 as 4.
  final int seconds;

  const GiftLook({
    this.size = 'auto',
    this.enterFrom = 'side',
    this.exitTo = 'side',
    this.seconds = 4,
  });

  factory GiftLook.from(Map row) {
    String word(dynamic v, String fallback) {
      final s = (v ?? '').toString().trim().toLowerCase();
      return s.isEmpty ? fallback : s;
    }

    final secs = int.tryParse('${row['seconds'] ?? 0}') ?? 0;
    return GiftLook(
      size: word(row['display_size'], 'auto'),
      enterFrom: word(row['enter_from'], 'side'),
      exitTo: word(row['exit_to'], 'side'),
      seconds: secs <= 0 ? 4 : secs.clamp(1, 60),
    );
  }

  /// The scale the site's stylesheet gives each size, so the app's gift is the same size as the
  /// one in the browser on the same phone.
  double get zoom => switch (size) {
        'small' => 0.55,
        'medium' => 0.78,
        'large' => 1.12,
        'xlarge' => 1.45,
        _ => 1.0,
      };

  /// How much of the picture this gift takes, from 0 to 1.
  ///
  /// The site's zoom values are relative to each other, and on a phone its biggest one overflows
  /// the layer and gets clipped at the screen edge. The app does the same arithmetic without the
  /// overflow: the largest size is the one that fills the picture, and every other size takes its
  /// share of that, so the order and the proportions between the five stay the site's own and no
  /// setting can push the artwork out of the frame.
  static const double largestZoom = 1.45;

  double get frameShare => (zoom / largestZoom).clamp(0.0, 1.0);

  /// True when the gift enters and leaves the way the room always did, which is its own animation
  /// rather than one of the chosen directions.
  bool get plainEntry => enterFrom == 'side';
  bool get plainExit => exitTo == 'side';
}

/// One gift that was sent in a room, with everything needed to draw it the way the site draws it.
///
/// The polled row carries the artwork, the sound and how long it stays up; the size and the two
/// directions come from the gift's own admin row, which is why [look] is looked up by gift id.
class LiveGiftEvent {
  /// The room's own event id, used as the poll cursor so one gift never draws twice.
  final String id;
  final String giftId;
  final String from;
  final String name;
  final String image;
  final String media;
  final String mediaType;
  final String sound;
  final double soundAt;
  final GiftLook look;

  const LiveGiftEvent({
    required this.id,
    required this.giftId,
    this.from = '',
    this.name = '',
    this.image = '',
    this.media = '',
    this.mediaType = '',
    this.sound = '',
    this.soundAt = 0,
    this.look = const GiftLook(),
  });

  bool get hasVideo => mediaType.toLowerCase() == 'video' || media.toLowerCase().endsWith('.mp4');

  /// The artwork the big overlay draws: the gift's own media when it has one, else its picture.
  String get art => media.isNotEmpty ? media : image;

  /// The sentence the room shows under the gift, in the site's own words.
  /// The sender's name, on its own line. A name inside an Arabic sentence turns the whole line
  /// around when it is Latin, so the stage prints it above the sentence instead.
  String get senderLine {
    var who = from.trim();
    /* a bare number is an id, not a name: an older event with no name prints the sentence alone
       rather than a number pretending to be a person */
    if (who.isNotEmpty && RegExp(r'^[0-9]+$').hasMatch(who)) who = '';
    return who;
  }

  /// What happened, as a sentence: «أرسل هدية وردة», never a bare «هدية».
  String get actionLine {
    final what = name.trim();
    return what.isEmpty ? 'أرسل هدية' : 'أرسل هدية $what';
  }

  /// Both lines in one string, for anything that still reads the old field.
  String get line {
    final who = senderLine;
    return who.isEmpty ? actionLine : '$who\n$actionLine';
  }

  /// A polled row, with the per-gift settings looked up by gift id the way the site does it.
  factory LiveGiftEvent.fromPoll(Map row, {Map<String, GiftLook> settings = const {}}) {
    String s(dynamic v) => (v ?? '').toString();
    final giftId = s(row['gift_id'] ?? row['id']);
    final own = settings[giftId] ?? const GiftLook();
    /* The site puts the gift's own size, entry and exit on every gift event, and its room reads
       them from the event first and from the catalogue second. Reading them the same way is what
       keeps a setting changed in the admin page visible on the next gift without a restart: the
       catalogue here is only the fallback for an older event that carries none of the three. */
    final rowLook = GiftLook.from(row);
    bool given(String key) => (row[key] ?? '').toString().trim().isNotEmpty;
    final look = GiftLook(
      size: given('display_size') ? rowLook.size : own.size,
      enterFrom: given('enter_from') ? rowLook.enterFrom : own.enterFrom,
      exitTo: given('exit_to') ? rowLook.exitTo : own.exitTo,
      /* the site takes the hold from the event alone and reads a missing one as 4 seconds; the
         catalogue's own seconds are never consulted there, so they are not consulted here */
      seconds: given('seconds') ? rowLook.seconds : 4,
    );
    return LiveGiftEvent(
      id: s(row['id'] ?? row['event_id']),
      giftId: giftId,
      /* the sender's own name, never their number: the site's event carries the id in `from` and
         the display name beside it, and printing `from` first is what put «502 أرسل هدية» on the
         stage instead of the person's name */
      from: s(row['from_name'] ?? row['sender_name'] ?? row['sender'] ?? row['from']),
      name: s(row['name'] ?? row['title']),
      image: s(row['image'] ?? row['image_url']),
      media: s(row['media']),
      mediaType: s(row['media_type']),
      sound: s(row['sound'] ?? row['sound_url']),
      soundAt: math.max(0, double.tryParse('${row['sound_at'] ?? 0}') ?? 0),
      look: look,
    );
  }
}

/// A bare sound name resolves against the site's sounds folder, exactly as the overlay does it, so
/// a gift whose row says "bell.mp3" plays the same file in the app as in the browser.
String resolveGiftSound(String raw, {String base = 'https://alsrori.com'}) {
  final s = raw.trim();
  if (s.isEmpty) return '$base/includes/assets/sounds/notification.mp3';
  if (s.startsWith('http://') || s.startsWith('https://')) return s;
  if (s.startsWith('/')) return '$base$s';
  if (RegExp(r'\.(mp3|ogg|wav|m4a)$', caseSensitive: false).hasMatch(s)) {
    return '$base/includes/assets/sounds/${s.replaceFirst(RegExp(r'^/+'), '')}';
  }
  return '$base/includes/assets/sounds/${s.replaceFirst(RegExp(r'^/+'), '')}.mp3';
}
