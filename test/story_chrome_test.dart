import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:easy_localization/src/localization.dart' show Localization;
import 'package:easy_localization/src/translations.dart' show Translations;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/widgets/music_track.dart';
import 'package:alsrori_app/widgets/story_chrome.dart';

/// The viewer chrome the user asked for: a header with the time and the music line, a mute control,
/// a bottom bar with the reply pill and the quick reactions, a rising reaction burst, and the reply
/// sheet with its 3x2 emoji grid and privacy line.

/// Loads a translation file into the localization singleton the widgets read, so the test sees the
/// real strings instead of raw keys.
void _load(Locale locale, String file) {
  final map = jsonDecode(File('assets/translations/$file').readAsStringSync()) as Map<String, dynamic>;
  Localization.load(locale, translations: Translations(map));
}

Widget _app(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    _load(const Locale('en', 'US'), 'en-US.json');
  });

  testWidgets('the header carries the name, the time, the music chip and the controls', (t) async {
    await mockNetworkImagesFor(() async {
      var menu = 0, close = 0, music = 0, muted = false;
      await t.pumpWidget(_app(StoryHeader(
        avatarUrl: 'https://example.com/a.jpg',
        name: 'Hamis Elaskry',
        timeLabel: '10h',
        musicTrack: MusicTrack.read({'audio': 'sounds/x.mp3', 'audio_title': 'Lost Frequencies', 'audio_artist': 'The Temper Trap'}),
        onMenu: () => menu++,
        onClose: () => close++,
        onMusic: () => music++,
        muted: false,
        onToggleMute: () => muted = !muted,
      )));
      await t.pump();
      expect(find.byKey(const Key('story_header')), findsOneWidget);
      expect(find.textContaining('Hamis Elaskry'), findsOneWidget);
      expect(find.textContaining('10h'), findsOneWidget);
      expect(find.byKey(const Key('story_music_chip')), findsOneWidget);
      expect(find.text('Lost Frequencies'), findsOneWidget);
      await t.tap(find.byKey(const Key('story_menu')));
      await t.tap(find.byKey(const Key('story_close')));
      await t.tap(find.byKey(const Key('story_music_chip')));
      await t.tap(find.byKey(const Key('story_mute')));
      expect([menu, close, music], [1, 1, 1]);
      expect(muted, isTrue);
    });
  });

  testWidgets('a story without music shows no music chip', (t) async {
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(_app(const StoryHeader(avatarUrl: '', name: 'X', timeLabel: '2h', onClose: null)));
      await t.pump();
      expect(find.byKey(const Key('story_music_chip')), findsNothing);
    });
  });

  testWidgets('the bottom bar keeps repost disabled and sends quick reactions', (t) async {
    await mockNetworkImagesFor(() async {
      String? reacted;
      var message = 0;
      await t.pumpWidget(_app(StoryBottomBar(onMessage: () => message++, onReact: (r) => reacted = r)));
      await t.pump();
      final repost = t.widget<IconButton>(find.byKey(const Key('story_repost')));
      expect(repost.onPressed, isNull, reason: 'no server route for a story repost yet');
      expect(repost.tooltip, 'Repost is not available yet');
      await t.tap(find.byKey(const Key('story_message_pill')));
      expect(message, 1);
      await t.tap(find.byKey(const Key('story_react_love')));
      expect(reacted, 'love');
      await t.tap(find.byKey(const Key('story_react_haha')));
      expect(reacted, 'haha');
      expect(find.text('Send message'), findsOneWidget);
    });
  });

  testWidgets('the picked reaction is highlighted in the bottom bar', (t) async {
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(_app(const StoryBottomBar(picked: 'like')));
      await t.pump();
      final picked = t.widget<Container>(find.descendant(
        of: find.byKey(const Key('story_react_like')),
        matching: find.byType(Container),
      ).first);
      final deco = picked.decoration! as BoxDecoration;
      expect(deco.color, isNot(Colors.transparent));
    });
  });

  testWidgets('a reaction fires a rising burst that fades out', (t) async {
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(_app(const FloatingReactions(trigger: 0, type: 'love')));
      await t.pump();
      expect(find.byKey(const Key('story_floating_reactions')), findsNothing);
      await t.pumpWidget(_app(const FloatingReactions(trigger: 1, type: 'love')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('story_floating_reactions')), findsOneWidget);
      await t.pump(const Duration(milliseconds: 1200));
      expect(find.byKey(const Key('story_floating_reactions')), findsNothing);
    });
  });

  testWidgets('a burst already pending when the chrome mounts still plays', (t) async {
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(_app(const FloatingReactions(trigger: 3, type: 'like')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('story_floating_reactions')), findsOneWidget);
      await t.pump(const Duration(milliseconds: 1300));
      expect(find.byKey(const Key('story_floating_reactions')), findsNothing);
    });
  });

  testWidgets('the reply sheet shows the emoji grid, the privacy line and sends text', (t) async {
    await mockNetworkImagesFor(() async {
      String? emoji, sent;
      var sticker = 0;
      await t.pumpWidget(_app(StoryReplySheet(
        name: 'Hamis',
        avatarUrl: 'https://example.com/me.jpg',
        onEmoji: (e) => emoji = e,
        onSend: (s) => sent = s,
        onSticker: () => sticker++,
      )));
      await t.pump();
      expect(find.byKey(const Key('story_reply_sheet')), findsOneWidget);
      expect(storyReplyEmoji.length, 6, reason: '3x2 grid in the reference');
      for (var i = 0; i < storyReplyEmoji.length; i++) {
        expect(find.byKey(Key('story_reply_emoji_$i')), findsOneWidget);
      }
      final note = t.widget<Text>(find.byKey(const Key('story_reply_note')));
      expect(note.data, 'Only Hamis will see your message.');
      await t.tap(find.byKey(const Key('story_reply_emoji_2')));
      expect(emoji, storyReplyEmoji[2]);
      await t.tap(find.byKey(const Key('story_reply_sticker')));
      expect(sticker, 1);
      await t.enterText(find.byKey(const Key('story_reply_field')), 'nice one');
      await t.tap(find.byKey(const Key('story_reply_send')));
      expect(sent, 'nice one');
      await t.enterText(find.byKey(const Key('story_reply_field')), '   ');
      await t.tap(find.byKey(const Key('story_reply_send')));
      expect(sent, 'nice one', reason: 'blank replies are not sent');
    });
  });

  testWidgets('the privacy line is Arabic for an Arabic reader', (t) async {
    await mockNetworkImagesFor(() async {
      _load(const Locale('ar', 'SA'), 'ar-SA.json');
      await t.pumpWidget(_app(const StoryReplySheet(name: 'حميس', avatarUrl: '')));
      await t.pump();
      final note = t.widget<Text>(find.byKey(const Key('story_reply_note')));
      expect(note.data, 'لن يرى رسالتك سوى حميس.');
      _load(const Locale('en', 'US'), 'en-US.json');
    });
  });
}
