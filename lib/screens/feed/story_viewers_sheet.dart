import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';

// Import App Files
import '../../utilities/functions.dart';
import '../../utilities/story_viewer_reaction.dart';
import '../../widgets/reaction_strip.dart' show reactionFace;

/// Bottom sheet listing who viewed one story media item.
///
/// Uses GET /feed/story/viewers?media_id, which is strictly owner-only:
/// the sheet only opens for the owner's own stories, and the server
/// re-checks ownership regardless. Dismiss with swipe-down (default
/// modal sheet behavior) or the close button.
/// Test seam for the viewers read (default: the site API). A widget test can hand the sheet a
/// fixture row instead of making a production request.
@visibleForTesting
Future<Map<String, dynamic>> Function(int mediaId) storyViewersFetcher = (mediaId) =>
    sendAPIRequest('feed/story/viewers', queryParameters: {'media_id': '$mediaId'});

Future<void> showStoryViewersSheet(BuildContext context, int mediaId) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => _StoryViewersSheet(mediaId: mediaId),
  );
}

class _StoryViewersSheet extends StatefulWidget {
  final int mediaId;

  const _StoryViewersSheet({required this.mediaId});

  @override
  State<_StoryViewersSheet> createState() => _StoryViewersSheetState();
}

class _StoryViewersSheetState extends State<_StoryViewersSheet> {
  late Future<List<dynamic>> _viewersFuture;

  @override
  void initState() {
    super.initState();
    _viewersFuture = _loadViewers();
  }

  Future<List<dynamic>> _loadViewers() async {
    final response = await storyViewersFetcher(widget.mediaId);
    if (response['statusCode'] != 200) {
      throw Exception(response['body']?['message'] ?? 'Error');
    }
    return List<dynamic>.from(response['body']?['data'] ?? []);
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.55,
      minChildSize: 0.35,
      maxChildSize: 0.9,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: Color(0xFF1C1C1E),
            borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                tr('Viewers'),
                style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: FutureBuilder<List<dynamic>>(
                  future: _viewersFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            '${snapshot.error}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white54),
                          ),
                        ),
                      );
                    }
                    final viewers = snapshot.data ?? [];
                    if (viewers.isEmpty) {
                      return Center(
                        child: Text(tr('No viewers yet'), style: TextStyle(color: Colors.white54)),
                      );
                    }
                    return ListView.builder(
                      controller: scrollController,
                      itemCount: viewers.length,
                      itemBuilder: (context, index) {
                        final viewer = viewers[index];
                        final reaction = storyViewerReaction(viewer);
                        return ListTile(
                          trailing: reaction.isEmpty
                              ? null
                              : Semantics(
                                  label: reaction.key.isNotEmpty
                                      ? reaction.key
                                      : reaction.emoji,
                                  child: reactionFace(reaction.key, 20,
                                      fallback: Text(
                                          reaction.emoji.isNotEmpty
                                              ? reaction.emoji
                                              : reaction.key,
                                          style: const TextStyle(
                                              color: Colors.white, fontSize: 16))),
                                ),
                          leading: CircleAvatar(
                            backgroundImage: CachedNetworkImageProvider(viewer['user_picture']?.toString() ?? '',
                                maxWidth: 192),
                          ),
                          title: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  viewer['user_fullname']?.toString().isNotEmpty == true
                                      ? viewer['user_fullname']
                                      : viewer['user_name']?.toString() ?? '',
                                  style: const TextStyle(color: Colors.white),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (viewer['user_verified'] == true) ...[
                                const SizedBox(width: 4),
                                const Icon(Icons.verified, color: Colors.blue, size: 15),
                              ],
                            ],
                          ),
                          subtitle: Text(
                            '@${viewer['user_name'] ?? ''}',
                            style: const TextStyle(color: Colors.white54, fontSize: 12),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
