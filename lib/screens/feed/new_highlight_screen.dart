import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import '../../utilities/story_highlights.dart';

/// Creates a highlight from your own story media: a title, the stories to put in it, and the first
/// one as the cover. The site's create and add routes are separate, so the highlight is created
/// first and the chosen media is added to it; every write carries an event id, and an unreadable
/// outcome keeps the same id so a retry cannot create a second highlight.
class NewHighlightScreen extends StatefulWidget {
  /// Replaceable in tests.
  final StoryHighlightsClient? client;

  const NewHighlightScreen({super.key, this.client});

  @override
  State<NewHighlightScreen> createState() => _NewHighlightScreenState();
}

class _NewHighlightScreenState extends State<NewHighlightScreen> {
  late final StoryHighlightsClient _client = widget.client ?? StoryHighlightsClient();
  final _title = TextEditingController();
  final Set<int> _picked = <int>{};
  final List<HighlightStory> _choices = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _saving = false;
  bool _hasMore = false;
  int _nextOffset = 0;
  String? _error;
  /* kept across a retry so a replay is a replay, not a second highlight */
  String? _createEventId;
  String? _addEventId;
  /* the highlight the create call made, so a retry of the add does not create a second one */
  int _createdId = 0;

  @override
  void initState() {
    super.initState();
    _title.addListener(() => setState(() {}));
    _loadPage(0);
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _loadPage(int offset) async {
    setState(() {
      if (offset == 0) {
        _loading = true;
        _error = null;
      } else {
        _loadingMore = true;
      }
    });
    final page = await _client.choices(offset: offset);
    if (!mounted) return;
    setState(() {
      if (offset == 0) {
        _choices
          ..clear()
          ..addAll(page.stories);
      } else {
        _choices.addAll(page.stories);
      }
      _hasMore = page.hasMore;
      _nextOffset = page.nextOffset;
      _loading = false;
      _loadingMore = false;
    });
  }

  void _toggle(int mediaId) {
    setState(() {
      if (!_picked.remove(mediaId)) _picked.add(mediaId);
    });
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (_saving || title.isEmpty || _picked.isEmpty) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final coverId = _picked.first;
    var id = _createdId;
    if (id <= 0) {
      /* mint the id here and pass it in, so a retry after an unknown outcome replays the same write
         instead of the client quietly making a new one */
      _createEventId ??= newHighlightEventId();
      final create = await _client.create(title, coverMediaId: coverId, eventId: _createEventId);
      if (!create.unknown) _createEventId = null;
      if (!mounted) return;
      if (!create.done) {
        setState(() {
          _saving = false;
          _error = create.unknown
              ? tr('Could not confirm it was created. Tap save to try again, it will not be created twice.')
              : (create.error ?? tr('Something went wrong'));
        });
        return;
      }
      id = create.highlight?.id ?? 0;
      if (id <= 0) {
        /* created, but the answer did not carry its id: say so instead of guessing */
        setState(() {
          _saving = false;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(tr('Highlight created. Open the profile again to add the stories to it.'))));
          Navigator.of(context).pop(true);
        }
        return;
      }
      /* the highlight is on the site now; a retry must add to it, not create another */
      _createdId = id;
    }
    _addEventId ??= newHighlightEventId();
    final add = await _client.addMedia(id, _picked.toList(), eventId: _addEventId);
    if (!add.unknown) _addEventId = null;
    if (!mounted) return;
    if (add.done) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _saving = false;
      _error = add.unknown
          ? tr('The highlight was created but the stories could not be confirmed. Tap save to try again.')
          : (add.error ?? tr('Something went wrong'));
    });
  }

  @override
  Widget build(BuildContext context) {
    final canSave = _title.text.trim().isNotEmpty && _picked.isNotEmpty && !_saving;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('New highlight')),
        actions: [
          TextButton(
            key: const Key('highlight_save'),
            onPressed: canSave ? _save : null,
            child: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(tr('Save')),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              key: const Key('highlight_title'),
              controller: _title,
              maxLength: 30,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: tr('Title'),
                counterText: '',
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                tr('Pick the stories for this highlight. The first one becomes its cover.'),
                style: TextStyle(color: Theme.of(context).colorScheme.outline, fontSize: 12),
              ),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Text(_error!, key: const Key('highlight_error'), style: const TextStyle(color: Colors.red)),
            ),
          Expanded(child: _grid()),
        ],
      ),
    );
  }

  Widget _grid() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_choices.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(tr('You have no stories to put in a highlight yet'),
              key: const Key('highlight_empty'), textAlign: TextAlign.center),
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 6, crossAxisSpacing: 6),
      itemCount: _choices.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == _choices.length) {
          return Center(
            child: _loadingMore
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                : TextButton(
                    key: const Key('highlight_more'),
                    onPressed: () => _loadPage(_nextOffset),
                    child: Text(tr('Load more')),
                  ),
          );
        }
        final s = _choices[i];
        final picked = _picked.contains(s.mediaId);
        return GestureDetector(
          key: Key('highlight_choice_${s.mediaId}'),
          onTap: () => _toggle(s.mediaId),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Container(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: s.source.isEmpty
                    ? Icon(Icons.image_outlined, color: Theme.of(context).colorScheme.outline)
                    : CachedNetworkImage(
                        imageUrl: fullImageUrl(s.source),
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => Icon(Icons.broken_image_outlined,
                            color: Theme.of(context).colorScheme.outline),
                      ),
              ),
              if (!s.isPhoto)
                const Center(child: Icon(Icons.play_circle_outline, color: Colors.white70, size: 28)),
              if (s.expired)
                PositionedDirectional(
                  start: 4,
                  top: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    color: Colors.black54,
                    child: Text(tr('Older than a day'),
                        style: const TextStyle(color: Colors.white, fontSize: 10)),
                  ),
                ),
              if (picked)
                Container(
                  color: Colors.black38,
                  child: Center(
                    child: Icon(Icons.check_circle,
                        key: Key('highlight_picked_${s.mediaId}'),
                        color: Theme.of(context).colorScheme.primary,
                        size: 30),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
