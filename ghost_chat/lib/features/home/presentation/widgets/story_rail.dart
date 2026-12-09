import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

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
    final published = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const _StoryComposer()),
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
  static const _gradients = <List<Color>>[
    [Color(0xFF0F172A), Color(0xFF1E1B4B), Color(0xFF311042)],
    [Color(0xFFFD1D1D), Color(0xFFE1306C), Color(0xFF833AB4)],
    [Color(0xFF0EA5E9), Color(0xFF2563EB), Color(0xFF4F46E5)],
    [Color(0xFFF97316), Color(0xFFEC4899), Color(0xFF7E22CE)],
    [Color(0xFF059669), Color(0xFF0D9488), Color(0xFF0F172A)],
    [Color(0xFFBE123C), Color(0xFF881337), Color(0xFF1F1024)],
    [Color(0xFFD97706), Color(0xFFB45309), Color(0xFF451A03)],
  ];

  static const _backgrounds = <Color>[
    Color(0xFF1E1B4B),
    Color(0xFFE1306C),
    Color(0xFF2563EB),
    Color(0xFFEC4899),
    Color(0xFF0D9488),
    Color(0xFF881337),
    Color(0xFFB45309),
  ];

  final _text = TextEditingController();
  File? _image;
  StoryMusic? _music;
  bool _busy = false;
  double _textX = 0.5;
  double _textY = 0.42;
  int _bgIndex = 0;
  int _textColor = 0;
  int _textMode = 0;

  static const _ink = <Color>[
    Colors.white,
    Colors.black,
    Color(0xFFFFE14A),
    Color(0xFFFF4D6D),
    Color(0xFF5CE1E6),
  ];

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

  String _hex(Color color) {
    final rgb = color.toARGB32() & 0xFFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0')}';
  }

  Future<void> _publish() async {
    final l10n = AppL10n.of(context);
    final me = AppDataService.instance.currentUser;
    if (me.uid.isEmpty) return;
    var caption = _text.text.trim();
    if (caption.isEmpty && _image == null && _music != null) {
      caption = '${_music!.title} — ${_music!.artist}';
    }
    if (caption.isEmpty && _image == null) {
      showGhostToast(
        context,
        l10n.s('Yazı yaz, fotoğraf seç veya bir şarkı ekle.'),
        type: GhostToastType.warning,
      );
      return;
    }
    setState(() => _busy = true);
    try {
      String? imageUrl;
      if (_image != null) {
        imageUrl = await MediaService.processAndUploadImage(_image!);
        if (imageUrl == null || imageUrl.isEmpty) {
          if (mounted) {
            showGhostToast(
              context,
              l10n.s('Fotoğraf yüklenemedi.'),
              type: GhostToastType.error,
            );
            setState(() => _busy = false);
          }
          return;
        }
      }
      await StoryService.instance.publish(
        authorUid: me.uid,
        authorName: me.fullName.isNotEmpty ? me.fullName : me.username,
        avatarUrl: me.profileImageUrl,
        text: caption,
        imageUrl: imageUrl,
        music: _music,
        textX: caption.isEmpty ? null : _textX,
        textY: caption.isEmpty ? null : _textY,
        textColor: _textColor,
        textMode: _textMode,
        background: _image == null ? _hex(_backgrounds[_bgIndex]) : null,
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
    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: _gradients[_bgIndex % _gradients.length],
                          ),
                        ),
                      ),
                      if (_image != null)
                        Positioned.fill(
                          child: Image.file(
                            _image!,
                            fit: BoxFit.cover,
                            cacheWidth: 1080,
                            filterQuality: FilterQuality.low,
                          ),
                        ),
                      Align(
                        alignment: Alignment(
                          (_textX * 2) - 1,
                          (_textY * 2) - 1,
                        ),
                        child: GestureDetector(
                          onPanUpdate: (d) {
                            setState(() {
                              _textX = (_textX +
                                      d.delta.dx / constraints.maxWidth)
                                  .clamp(0.08, 0.92);
                              _textY = (_textY +
                                      d.delta.dy / constraints.maxHeight)
                                  .clamp(0.12, 0.82);
                            });
                          },
                          child: FractionallySizedBox(
                            widthFactor: 0.86,
                            child: _StoryCaption(
                              color: _ink[_textColor],
                              mode: _textMode,
                              child: TextField(
                                controller: _text,
                                maxLength: 200,
                                maxLines: 4,
                                minLines: 1,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: _ink[_textColor],
                                  fontSize: 32,
                                  fontWeight: FontWeight.w800,
                                  height: 1.15,
                                ),
                                decoration: InputDecoration(
                                  counterText: '',
                                  border: InputBorder.none,
                                  hintText: l10n.s('Yazı ekle'),
                                  hintStyle: TextStyle(
                                    color: _ink[_textColor].withValues(alpha: 0.7),
                                    fontSize: 28,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 8,
                        top: 4,
                        child: IconButton(
                          onPressed: _busy ? null : () => Navigator.pop(context),
                          icon: const Icon(Icons.close, color: Colors.white),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            if (_music != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: _MusicChip(
                  music: _music!,
                  dark: true,
                  onRemove: _busy ? null : () => setState(() => _music = null),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: l10n.s('Görsel'),
                    onPressed: _busy ? null : _pick,
                    icon: const Icon(Icons.image_outlined, color: Colors.white),
                  ),
                  if (_image != null)
                    IconButton(
                      tooltip: l10n.s('Görseli kaldır'),
                      onPressed: _busy ? null : () => setState(() => _image = null),
                      icon: const Icon(Icons.hide_image_outlined, color: Colors.white70),
                    ),
                  IconButton(
                    tooltip: l10n.s('Müzik'),
                    onPressed: _busy ? null : _pickMusic,
                    icon: const Icon(Icons.music_note_rounded, color: Colors.white),
                  ),
                  IconButton(
                    tooltip: l10n.s('Yazı stili'),
                    onPressed: _busy
                        ? null
                        : () => setState(() => _textMode = (_textMode + 1) % 3),
                    icon: const Icon(Icons.font_download_rounded, color: Colors.white),
                  ),
                  for (var i = 0; i < _ink.length; i++)
                    GestureDetector(
                      onTap: _busy ? null : () => setState(() => _textColor = i),
                      child: Container(
                        width: 18,
                        height: 18,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          color: _ink[i],
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _textColor == i ? Colors.white : Colors.white24,
                            width: _textColor == i ? 2 : 1,
                          ),
                        ),
                      ),
                    ),
                  const Spacer(),
                  FilledButton(
                    onPressed: _busy ? null : _publish,
                    child: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(l10n.s('Paylaş')),
                  ),
                ],
              ),
            ),
            if (_image == null)
              SizedBox(
                height: 36,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.only(left: 12, right: 12, bottom: 8),
                  itemCount: _backgrounds.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final selected = i == _bgIndex;
                    return GestureDetector(
                      onTap: _busy ? null : () => setState(() => _bgIndex = i),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: _backgrounds[i],
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected ? Colors.white : Colors.white24,
                            width: selected ? 2 : 1,
                          ),
                        ),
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

Color _storyBackground(String? hex) {
  if (hex == null || hex.isEmpty) return Colors.black;
  final raw = hex.replaceFirst('#', '');
  final value = int.tryParse(raw, radix: 16);
  if (value == null) return Colors.black;
  return Color(0xFF000000 | value);
}

Widget _storyImage(String url) {
  if (url.startsWith('data:')) {
    final comma = url.indexOf(',');
    if (comma < 0) return const SizedBox.shrink();
    try {
      return Image.memory(
        base64Decode(url.substring(comma + 1)),
        fit: BoxFit.cover,
      );
    } catch (_) {
      return const SizedBox.shrink();
    }
  }
  return Image.network(
    url,
    fit: BoxFit.cover,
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _playFor(0);
    });
  }

  @override
  void dispose() {
    _player.dispose();
    _pages.dispose();
    super.dispose();
  }

  Future<void> _playFor(int index) async {
    if (index < 0 || index >= widget.stories.length) return;
    final music = widget.stories[index].music;
    if (music == null) {
      _playingUrl = null;
      await _player.stop();
      return;
    }
    var url = music.previewUrl.trim();
    try {
      if (url.isEmpty) {
        final hits = await MusicSearchService.instance
            .search('${music.title} ${music.artist}');
        if (hits.isNotEmpty) url = hits.first.previewUrl;
      }
      if (url.isEmpty) return;
      if (_playingUrl == url) return;
      _playingUrl = url;
      await _player.stop();
      await _player.setVolume(_muted ? 0 : 1);
      await _player.play(UrlSource(url));
    } catch (e) {
      // Süresi dolmuş preview URL ise canlı arama ile tazele ve tekrar çal
      try {
        final hits = await MusicSearchService.instance
            .search('${music.title} ${music.artist}');
        if (hits.isNotEmpty && mounted) {
          final fresh = hits.first.previewUrl;
          _playingUrl = fresh;
          await _player.stop();
          await _player.setVolume(_muted ? 0 : 1);
          await _player.play(UrlSource(fresh));
        }
      } catch (e2) {
        debugPrint('Hikaye müziği çalınamadı: $e / $e2');
      }
    }
  }

  void _toggleMute() {
    setState(() => _muted = !_muted);
    _player.setVolume(_muted ? 0 : 1);
  }

  Future<void> _openMusic(StoryMusic music) async {
    final uri = Uri.tryParse(music.openUrl);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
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
          return LayoutBuilder(
            builder: (context, constraints) {
              final placed = story.textY != null && story.text.isNotEmpty;
              final top = placed
                  ? (constraints.maxHeight * story.textY!)
                      .clamp(48.0, constraints.maxHeight - 140)
                  : 0.0;
              return Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: _storyBackground(story.background)),
                  if (story.imageUrl != null && story.imageUrl!.isNotEmpty)
                    Positioned.fill(child: _storyImage(story.imageUrl!)),
                  if (placed)
                    Positioned(
                      left: 24,
                      right: 24,
                      top: top,
                      child: Text(
                        story.text,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          height: 1.2,
                          shadows: [
                            Shadow(blurRadius: 14, color: Colors.black87),
                          ],
                        ),
                      ),
                    ),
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
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                          const Spacer(),
                          if (story.music != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _MusicChip(
                                music: story.music!,
                                dark: true,
                                muted: _muted,
                                onToggleMute:
                                    story.music!.hasPreview ? _toggleMute : null,
                                onOpen: () => _openMusic(story.music!),
                              ),
                            ),
                          if (!placed && story.text.isNotEmpty)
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
  final VoidCallback? onOpen;

  const _MusicChip({
    required this.music,
    this.dark = false,
    this.muted = false,
    this.onRemove,
    this.onToggleMute,
    this.onOpen,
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
          if (onOpen != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Spotify',
              onPressed: onOpen,
              icon: Icon(Icons.open_in_new_rounded, color: fg, size: 18),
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
    if (!m.hasPreview) {
      final uri = Uri.tryParse(m.openUrl);
      if (uri != null) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      return;
    }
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
            const SizedBox(height: 4),
            Text(
              'Önizleme burada çalar. Tam şarkı Spotify’da açılır.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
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
                                          !m.hasPreview
                                              ? Icons.open_in_new_rounded
                                              : (isPlaying
                                                  ? Icons.stop_rounded
                                                  : Icons.play_arrow_rounded),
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
                                m.hasPreview
                                    ? m.artist
                                    : '${m.artist} · Spotify’da aç',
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

class _StoryCaption extends StatelessWidget {
  final Color color;
  final int mode;
  final Widget child;

  const _StoryCaption({
    required this.color,
    required this.mode,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final background = switch (mode) {
      1 => Colors.black.withValues(alpha: 0.45),
      2 => color.withValues(alpha: 0.28),
      _ => Colors.transparent,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: mode == 0 ? 0 : 12,
          vertical: mode == 0 ? 0 : 6,
        ),
        child: child,
      ),
    );
  }
}
