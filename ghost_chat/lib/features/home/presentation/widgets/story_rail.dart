import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/media_service.dart';
import '../../../../core/services/story_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';

/// Akışın üstündeki 24 saatlik hikaye şeridi.
class StoryRail extends StatefulWidget {
  const StoryRail({super.key});

  @override
  State<StoryRail> createState() => _StoryRailState();
}

class _StoryRailState extends State<StoryRail> {
  @override
  void initState() {
    super.initState();
    StoryService.instance.addListener(_onStories);
    StoryService.instance.startLiveSync();
  }

  @override
  void dispose() {
    StoryService.instance.removeListener(_onStories);
    super.dispose();
  }

  void _onStories() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final me = AppDataService.instance.currentUser;
    final groups = StoryService.instance.groupedByAuthor(DateTime.now());
    final others = groups.keys.where((uid) => uid != me.uid).toList();

    return SizedBox(
      height: 96,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _Bubble(
            label: l10n.s('Hikayen'),
            imageUrl: me.profileImageUrl,
            name: me.fullName.isNotEmpty ? me.fullName : me.username,
            mine: true,
            unseen: false,
            onTap: () => _compose(context),
          ),
          if (groups.containsKey(me.uid))
            _Bubble(
              label: l10n.s('Sen'),
              imageUrl: me.profileImageUrl,
              name: me.fullName,
              unseen: false,
              onTap: () => _open(context, groups[me.uid]!),
            ),
          for (final uid in others)
            _Bubble(
              label: groups[uid]!.last.authorName,
              imageUrl: groups[uid]!.last.avatarUrl,
              name: groups[uid]!.last.authorName,
              unseen: groups[uid]!.any((s) => !s.seenBy(me.uid)),
              onTap: () => _open(context, groups[uid]!),
            ),
        ],
      ),
    );
  }

  Future<void> _compose(BuildContext context) async {
    final published = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (_) => const _StoryComposer(),
    );
    if (published == true) await StoryService.instance.refresh();
  }

  void _open(BuildContext context, List<GhostStory> stories) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => StoryViewerPage(stories: stories)),
    );
  }
}

class _Bubble extends StatelessWidget {
  final String label;
  final String? imageUrl;
  final String name;
  final bool mine;
  final bool unseen;
  final VoidCallback onTap;

  const _Bubble({
    required this.label,
    required this.imageUrl,
    required this.name,
    required this.unseen,
    required this.onTap,
    this.mine = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: 68,
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: mine
                        ? AppColors.accent
                        : (unseen ? AppColors.accent : AppColors.border),
                    width: unseen || mine ? 2 : 1,
                  ),
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    GhostAvatar(imageUrl: imageUrl, name: name, size: 52),
                    if (mine)
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            color: AppColors.accent,
                            shape: BoxShape.circle,
                            border: Border.all(color: AppColors.background, width: 2),
                          ),
                          child: const Icon(Icons.add, size: 12, color: Colors.white),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StoryComposer extends StatefulWidget {
  const _StoryComposer();

  @override
  State<_StoryComposer> createState() => _StoryComposerState();
}

class _StoryComposerState extends State<_StoryComposer> {
  final _text = TextEditingController();
  File? _image;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final file = await MediaService.pickImage();
    if (file != null && mounted) setState(() => _image = file);
  }

  Future<void> _publish() async {
    final l10n = AppL10n.of(context);
    final me = AppDataService.instance.currentUser;
    if (me.uid.isEmpty) return;
    if (_text.text.trim().isEmpty && _image == null) {
      showGhostToast(context, l10n.s('Hikaye için bir yazı veya görsel ekle.'),
          type: GhostToastType.warning);
      return;
    }
    setState(() => _busy = true);
    try {
      String? imageUrl;
      if (_image != null) {
        imageUrl = await MediaService.processAndUploadImage(_image!);
      }
      await StoryService.instance.publish(
        authorUid: me.uid,
        authorName: me.fullName.isNotEmpty ? me.fullName : me.username,
        avatarUrl: me.profileImageUrl,
        text: _text.text,
        imageUrl: imageUrl,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        showGhostToast(context, '$e', type: GhostToastType.error);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.s('Hikaye paylaş'),
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.s('24 saat sonra kendiliğinden silinir.'),
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _text,
            maxLength: 200,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: l10n.s('Bir şeyler yaz...'),
            ),
          ),
          if (_image != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(_image!, height: 140, fit: BoxFit.cover),
              ),
            ),
          Row(
            children: [
              GhostButton.ghost(
                label: l10n.s('Görsel'),
                icon: Icons.image_outlined,
                compact: true,
                onPressed: _busy ? null : _pick,
              ),
              const Spacer(),
              GhostButton(
                label: l10n.s('Paylaş'),
                loading: _busy,
                compact: true,
                onPressed: _busy ? null : _publish,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Widget _storyImage(String url) {
  if (url.startsWith('data:')) {
    final comma = url.indexOf(',');
    if (comma < 0) return const SizedBox.shrink();
    try {
      return Image.memory(
        base64Decode(url.substring(comma + 1)),
        fit: BoxFit.contain,
      );
    } catch (_) {
      return const SizedBox.shrink();
    }
  }
  return Image.network(
    url,
    fit: BoxFit.contain,
    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
  );
}

class StoryViewerPage extends StatefulWidget {
  final List<GhostStory> stories;
  const StoryViewerPage({super.key, required this.stories});

  @override
  State<StoryViewerPage> createState() => _StoryViewerPageState();
}

class _StoryViewerPageState extends State<StoryViewerPage> {
  late final PageController _pages;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _pages = PageController();
    _mark(0);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _mark(int index) {
    final me = AppDataService.instance.currentUser.uid;
    if (index < 0 || index >= widget.stories.length) return;
    StoryService.instance.markViewed(widget.stories[index].id, me);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    return Scaffold(
      backgroundColor: Colors.black,
      body: PageView.builder(
        controller: _pages,
        itemCount: widget.stories.length,
        onPageChanged: (i) {
          setState(() => _index = i);
          _mark(i);
        },
        itemBuilder: (context, i) {
          final story = widget.stories[i];
          return Stack(
            fit: StackFit.expand,
            children: [
              if (story.imageUrl != null && story.imageUrl!.isNotEmpty)
                _storyImage(story.imageUrl!),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              story.authorName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.close, color: Colors.white),
                          ),
                        ],
                      ),
                      Text(
                        l10n.tr(
                          '${_index + 1} / ${widget.stories.length}',
                          '${_index + 1} / ${widget.stories.length}',
                        ),
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                      const Spacer(),
                      if (story.text.isNotEmpty)
                        Text(
                          story.text,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            height: 1.35,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
