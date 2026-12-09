import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/media_service.dart';
import '../../../../core/services/music_search_service.dart';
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
  StoryMusic? _music;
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

  Future<void> _pickMusic() async {
    final picked = await showModalBottomSheet<StoryMusic>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (_) => const _MusicPickerSheet(),
    );
    if (picked != null && mounted) setState(() => _music = picked);
  }

  Future<void> _publish() async {
    final l10n = AppL10n.of(context);
    final me = AppDataService.instance.currentUser;
    if (me.uid.isEmpty) return;
    if (_text.text.trim().isEmpty && _image == null && _music == null) {
      showGhostToast(
          context, l10n.s('Hikaye için yazı, görsel veya müzik ekle.'),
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
        music: _music,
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
          if (_music != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _MusicChip(
                music: _music!,
                onRemove: _busy ? null : () => setState(() => _music = null),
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
              const SizedBox(width: 8),
              GhostButton.ghost(
                label: l10n.s('Müzik'),
                icon: Icons.music_note_rounded,
                compact: true,
                onPressed: _busy ? null : _pickMusic,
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
  final AudioPlayer _player = AudioPlayer();
  int _index = 0;
  bool _muted = false;
  String? _playingUrl;

  @override
  void initState() {
    super.initState();
    _pages = PageController();
    _player.setReleaseMode(ReleaseMode.loop);
    _mark(0);
    _playFor(0);
  }

  @override
  void dispose() {
    _player.dispose();
    _pages.dispose();
    super.dispose();
  }

  Future<void> _playFor(int index) async {
    if (index < 0 || index >= widget.stories.length) return;
    final url = widget.stories[index].music?.previewUrl;
    try {
      if (url == null || url.isEmpty) {
        _playingUrl = null;
        await _player.stop();
        return;
      }
      if (_playingUrl == url) return;
      _playingUrl = url;
      await _player.stop();
      await _player.setVolume(_muted ? 0 : 1);
      await _player.play(UrlSource(url));
    } catch (e) {
      debugPrint('Hikaye müziği çalınamadı: $e');
    }
  }

  void _toggleMute() {
    setState(() => _muted = !_muted);
    _player.setVolume(_muted ? 0 : 1);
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
          _playFor(i);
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
                      if (story.music != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _MusicChip(
                            music: story.music!,
                            dark: true,
                            muted: _muted,
                            onToggleMute: _toggleMute,
                          ),
                        ),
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


/// Durum oluşturucu ve izleyici için şık albüm kapaklı müzik kartı.
class _MusicChip extends StatelessWidget {
  final StoryMusic music;
  final bool dark;
  final bool muted;
  final VoidCallback? onRemove;
  final VoidCallback? onToggleMute;

  const _MusicChip({
    required this.music,
    this.dark = false,
    this.muted = false,
    this.onRemove,
    this.onToggleMute,
  });

  @override
  Widget build(BuildContext context) {
    final bg = dark
        ? Colors.black.withValues(alpha: 0.58)
        : AppColors.surfaceAlt;
    final fg = dark ? Colors.white : AppColors.textPrimary;
    final sub = dark ? Colors.white70 : AppColors.textSecondary;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.18)
              : AppColors.accent.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: music.artworkUrl.isNotEmpty
                ? Image.network(
                    music.artworkUrl,
                    width: 40,
                    height: 40,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _fallbackCover(),
                  )
                : _fallbackCover(),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  music.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                  ),
                ),
                Text(
                  music.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: sub, fontSize: 12),
                ),
              ],
            ),
          ),
          if (onToggleMute != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: onToggleMute,
              icon: Icon(
                muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                color: fg,
                size: 20,
              ),
            ),
          if (onRemove != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: onRemove,
              icon: Icon(Icons.close_rounded, color: sub, size: 18),
            ),
        ],
      ),
    );
  }

  Widget _fallbackCover() => Container(
        width: 40,
        height: 40,
        color: AppColors.accent.withValues(alpha: 0.25),
        child: Icon(Icons.music_note_rounded, color: AppColors.accent, size: 22),
      );
}

/// Durum için iTunes Search tabanlı, canlı ön dinlemeli müzik seçici.
class _MusicPickerSheet extends StatefulWidget {
  const _MusicPickerSheet();

  @override
  State<_MusicPickerSheet> createState() => _MusicPickerSheetState();
}

class _MusicPickerSheetState extends State<_MusicPickerSheet> {
  final _queryCtrl = TextEditingController();
  final _previewPlayer = AudioPlayer();
  List<StoryMusic> _results = const [];
  bool _loading = false;
  String? _playingId;

  static const _quickQueries = <String>[
    'Tarkan',
    'Semicenk',
    'The Weeknd',
    'Mabel Matiz',
    'Lo-Fi',
    'Lvbel C5',
  ];

  @override
  void initState() {
    super.initState();
    _search('Türkçe Pop');
  }

  @override
  void dispose() {
    _previewPlayer.dispose();
    _queryCtrl.dispose();
    super.dispose();
  }

  Future<void> _search(String q) async {
    final clean = q.trim();
    if (clean.length < 2) return;
    setState(() => _loading = true);
    final items = await MusicSearchService.instance.search(clean);
    if (!mounted) return;
    setState(() {
      _results = items;
      _loading = false;
    });
  }

  Future<void> _togglePreview(StoryMusic m) async {
    try {
      if (_playingId == m.trackId) {
        await _previewPlayer.stop();
        if (mounted) setState(() => _playingId = null);
        return;
      }
      await _previewPlayer.stop();
      await _previewPlayer.play(UrlSource(m.previewUrl));
      if (mounted) setState(() => _playingId = m.trackId);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.78,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 14, 16, 14 + bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.music_note_rounded, color: AppColors.accent),
                const SizedBox(width: 8),
                Text(
                  'Duruma Müzik Ekle',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.close, color: AppColors.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _queryCtrl,
              textInputAction: TextInputAction.search,
              onSubmitted: _search,
              decoration: InputDecoration(
                hintText: 'Şarkı veya sanatçı ara...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: IconButton(
                  onPressed: () => _search(_queryCtrl.text),
                  icon: const Icon(Icons.arrow_forward_rounded),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 34,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _quickQueries.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final tag = _quickQueries[i];
                  return ActionChip(
                    label: Text(tag, style: const TextStyle(fontSize: 12)),
                    onPressed: () {
                      _queryCtrl.text = tag;
                      _search(tag);
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _results.isEmpty
                      ? Center(
                          child: Text(
                            'Şarkı bulunamadı. Farklı bir sanatçı veya şarkı dene.',
                            style: TextStyle(color: AppColors.textSecondary),
                          ),
                        )
                      : ListView.separated(
                          itemCount: _results.length,
                          separatorBuilder: (_, __) =>
                              Divider(height: 1, color: AppColors.border),
                          itemBuilder: (_, i) {
                            final m = _results[i];
                            final isPlaying = _playingId == m.trackId;
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 2),
                              leading: Stack(
                                alignment: Alignment.center,
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.network(
                                      m.artworkUrl,
                                      width: 46,
                                      height: 46,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => Container(
                                        width: 46,
                                        height: 46,
                                        color: AppColors.surfaceAlt,
                                        child: const Icon(Icons.music_note),
                                      ),
                                    ),
                                  ),
                                  Material(
                                    color: Colors.black45,
                                    shape: const CircleBorder(),
                                    child: InkWell(
                                      customBorder: const CircleBorder(),
                                      onTap: () => _togglePreview(m),
                                      child: Padding(
                                        padding: const EdgeInsets.all(6),
                                        child: Icon(
                                          isPlaying
                                              ? Icons.stop_rounded
                                              : Icons.play_arrow_rounded,
                                          color: Colors.white,
                                          size: 20,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              title: Text(
                                m.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                              subtitle: Text(
                                m.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 12.5,
                                ),
                              ),
                              trailing: FilledButton.tonal(
                                onPressed: () async {
                                  await _previewPlayer.stop();
                                  if (context.mounted) {
                                    Navigator.pop(context, m);
                                  }
                                },
                                child: const Text('Seç'),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
