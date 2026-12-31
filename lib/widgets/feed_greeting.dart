import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// The greeting word for a local hour: morning before noon, afternoon until
/// 5 pm, evening after that, the way the site's own news feed opens.
String greetingWord(int hour) => hour < 12
    ? 'Good Morning'
    : (hour < 17 ? 'Good Afternoon' : 'Good Evening');

/// The site's opening line above the news feed: "Good Afternoon, Mahmoud Ali"
/// and the blessing under it.
class FeedGreeting extends StatelessWidget {
  final String name;
  final DateTime? now;
  const FeedGreeting({super.key, required this.name, this.now});

  @override
  Widget build(BuildContext context) {
    final word = greetingWord((now ?? DateTime.now()).hour);
    final who = name.trim();
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            /* the name is wrapped in first-strong isolates: a Latin page name beside an Arabic
               greeting otherwise pulls the comma and the word around it */
            who.isEmpty ? tr(word) : '${tr(word)}, \u2068$who\u2069',
            key: const Key('feed_greeting'),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(
            tr('May your day be light, blessed, productive and happy'),
            key: const Key('feed_greeting_blessing'),
            style: TextStyle(fontSize: 13, color: Theme.of(context).hintColor),
          ),
        ],
      ),
    );
  }
}
