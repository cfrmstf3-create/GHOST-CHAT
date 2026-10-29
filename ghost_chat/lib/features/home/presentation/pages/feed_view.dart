import 'dart:io';
import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/media_service.dart';
import '../../../../core/widgets/ghost_media_view.dart';

class FeedView extends StatefulWidget {
  final VoidCallback onOpenChat;
  const FeedView({super.key, required this.onOpenChat});

  @override
  State<FeedView> createState() => _FeedViewState();
}

class _FeedViewState extends State<FeedView> {
  final _postController = TextEditingController();
  String _selectedTag = '#genel';
  File? _selectedImage;
  bool _isUploadingImage = false;

  final List<String> _tags = [
    '#genel',
    '#sohbet',
    '#linux',
    '#windows',
    '#yazilim',
    '#cyberpunk',
  ];

  @override
  void dispose() {
    _postController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final file = await MediaService.pickImage();
    if (file != null && mounted) {
      setState(() => _selectedImage = file);
    }
  }

  void _removeSelectedImage() {
    setState(() => _selectedImage = null);
  }

  Future<void> _submitPost() async {
    final text = _postController.text.trim();
    if (text.isEmpty && _selectedImage == null) return;

    String? uploadedUrl;
    if (_selectedImage != null) {
      setState(() => _isUploadingImage = true);
      uploadedUrl = await MediaService.processAndUploadImage(_selectedImage!);
      if (mounted) setState(() => _isUploadingImage = false);
    }

    AppDataService.instance.addPost(
      text,
      tag: _selectedTag,
      mediaUrl: uploadedUrl,
    );
    _postController.clear();
    setState(() => _selectedImage = null);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('✨ Gönderin yayınlandı!'),
          backgroundColor: AppColors.primaryNeonPurple,
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final posts = data.posts;
        final currentUser = data.currentUser;

        return Scaffold(
          backgroundColor: AppColors.backgroundColor,
          body: CustomScrollView(
            slivers: [
              // Header
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ShaderMask(
                              shaderCallback: (bounds) =>
                                  AppColors.neonGradient.createShader(bounds),
                              child: const Text(
                                'GHOST CHAT',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.2,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Hoş geldin, ${currentUser.fullName} (@${currentUser.username})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.secondaryText,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        onPressed: widget.onOpenChat,
                        icon: const Icon(Icons.chat_bubble_outline, size: 16),
                        label: const Text('Sohbetler'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryNeonPurple,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Post Composer Box
              SliverToBoxAdapter(
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceColor,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                          color: AppColors.primaryNeonPurple
                              .withOpacity(0.25)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.3),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CircleAvatar(
                              radius: 20,
                              backgroundColor: AppColors.primaryNeonPurple,
                              child: Text(
                                currentUser.fullName.isNotEmpty
                                    ? currentUser.fullName.substring(0, 1)
                                    : 'G',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextField(
                                controller: _postController,
                                maxLines: null,
                                minLines: 2,
                                style:
                                    const TextStyle(color: AppColors.primaryText),
                                decoration: const InputDecoration(
                                  hintText:
                                      'Aklından ne geçiyor? 👻 Bir şeyler yaz ve toplulukla paylaş...',
                                  hintStyle:
                                      TextStyle(color: AppColors.hintText),
                                  border: InputBorder.none,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_selectedImage != null) ...[
                          const SizedBox(height: 12),
                          Stack(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.file(
                                  _selectedImage!,
                                  height: 140,
                                  width: double.infinity,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              Positioned(
                                top: 6,
                                right: 6,
                                child: InkWell(
                                  onTap: _removeSelectedImage,
                                  child: Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: const BoxDecoration(
                                      color: Colors.black87,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(Icons.close,
                                        size: 16, color: Colors.white),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 12),
                        const Divider(color: AppColors.lightGray, height: 1),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            // Fotoğraf Ekle Butonu
                            IconButton(
                              onPressed: _pickImage,
                              tooltip: 'Fotoğraf Ekle',
                              icon: const Icon(
                                Icons.image_outlined,
                                color: AppColors.lightNeonPurple,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 8),
                            // Tag Selector
                            Wrap(
                              spacing: 8,
                              children: _tags.map((tag) {
                                final isSel = _selectedTag == tag;
                                return ChoiceChip(
                                  label: Text(
                                    tag,
                                    style: TextStyle(
                                      color: isSel
                                          ? Colors.white
                                          : AppColors.secondaryText,
                                      fontSize: 12,
                                    ),
                                  ),
                                  selected: isSel,
                                  selectedColor: AppColors.primaryNeonPurple,
                                  backgroundColor: AppColors.darkGray,
                                  onSelected: (val) {
                                    if (val) {
                                      setState(() => _selectedTag = tag);
                                    }
                                  },
                                );
                              }).toList(),
                            ),
                            const Spacer(),
                            ElevatedButton.icon(
                              onPressed: _isUploadingImage ? null : _submitPost,
                              icon: _isUploadingImage
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.send_rounded, size: 16),
                              label: Text(
                                  _isUploadingImage ? 'Yükleniyor...' : 'Paylaş'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.lightNeonPurple,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Feed Stream Section or Empty State
              if (posts.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 24, vertical: 30),
                    child: Container(
                      padding: const EdgeInsets.all(40),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceColor,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                            color: AppColors.lightGray.withOpacity(0.5)),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 72,
                            height: 72,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppColors.primaryNeonPurple
                                  .withOpacity(0.15),
                            ),
                            child: const Icon(Icons.feed_outlined,
                                size: 36, color: AppColors.lightNeonPurple),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'Henüz hiç gönderi paylaşılmadı',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Yukarıdaki alana bir şeyler yazıp "Paylaş" butonuna basarak ilk gönderini hemen oluşturabilirsin!',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppColors.secondaryText,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final post = posts[index];
                        return _buildPostCard(post, data);
                      },
                      childCount: posts.length,
                    ),
                  ),
                ),

              const SliverToBoxAdapter(child: SizedBox(height: 50)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPostCard(GhostPostModel post, AppDataService data) {
    final isMyPost = post.authorUid == data.currentUser.uid;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.lightGray.withOpacity(0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Author Header
          Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: AppColors.primaryNeonPurple,
                child: Text(
                  post.authorName.isNotEmpty
                      ? post.authorName.substring(0, 1)
                      : 'G',
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          post.authorName,
                          style: const TextStyle(
                            color: AppColors.primaryText,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(Icons.verified,
                            color: AppColors.lightNeonPurple, size: 16),
                        const SizedBox(width: 8),
                        Text(
                          '@${post.authorUsername}',
                          style: const TextStyle(
                            color: AppColors.hintText,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      _formatDate(post.createdAt),
                      style: const TextStyle(
                        color: AppColors.hintText,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              if (isMyPost)
                IconButton(
                  icon: const Icon(Icons.delete_outline,
                      color: Colors.redAccent, size: 20),
                  tooltip: 'Gönderiyi Sil',
                  onPressed: () {
                    data.deletePost(post.id);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Gönderi silindi.')),
                    );
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),

          // Content
          if (post.content.isNotEmpty)
            Text(
              post.content,
              style: const TextStyle(
                color: AppColors.primaryText,
                fontSize: 14.5,
                height: 1.45,
              ),
            ),

          if (post.imageUrl != null && post.imageUrl!.isNotEmpty) ...[
            const SizedBox(height: 12),
            GhostMediaView(
              imageSource: post.imageUrl!,
              width: double.infinity,
              height: 280,
            ),
          ],

          if (post.tag != null) ...[
            const SizedBox(height: 8),
            Text(
              post.tag!,
              style: const TextStyle(
                color: AppColors.lightNeonPurple,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ],

          const SizedBox(height: 16),
          const Divider(color: AppColors.lightGray, height: 1),
          const SizedBox(height: 12),

          // Action Bar
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Like
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => data.toggleLikePost(post.id),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Row(
                    children: [
                      Icon(
                        post.isLiked
                            ? Icons.favorite
                            : Icons.favorite_border_rounded,
                        color: post.isLiked
                            ? Colors.redAccent
                            : AppColors.hintText,
                        size: 20,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${post.likesCount}',
                        style: TextStyle(
                          color: post.isLiked
                              ? Colors.redAccent
                              : AppColors.secondaryText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Comment
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _showCommentDialog(post, data),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Row(
                    children: [
                      const Icon(Icons.chat_bubble_outline_rounded,
                          color: AppColors.hintText, size: 20),
                      const SizedBox(width: 6),
                      Text(
                        '${post.commentsCount}',
                        style: const TextStyle(
                            color: AppColors.secondaryText,
                            fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),

              // Share
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('🔗 Gönderi bağlantısı kopyalandı!'),
                      duration: Duration(seconds: 1),
                    ),
                  );
                },
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Row(
                    children: [
                      Icon(Icons.share_outlined,
                          color: AppColors.hintText, size: 20),
                      SizedBox(width: 6),
                      Text('Paylaş',
                          style: TextStyle(
                              color: AppColors.secondaryText,
                              fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
            ],
          ),

          // Comments List
          if (post.comments.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.darkGray,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: post.comments.map((comment) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '💬 $comment',
                      style: const TextStyle(
                        color: AppColors.secondaryText,
                        fontSize: 12.5,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _showCommentDialog(GhostPostModel post, AppDataService data) {
    final commentCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceColor,
        title: const Text('Yorum Ekle', style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: commentCtrl,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Fikrini yaz...',
            hintStyle: TextStyle(color: AppColors.hintText),
            enabledBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: AppColors.primaryNeonPurple),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('İptal',
                style: TextStyle(color: AppColors.hintText)),
          ),
          ElevatedButton(
            onPressed: () {
              if (commentCtrl.text.trim().isNotEmpty) {
                data.addCommentToPost(post.id, commentCtrl.text.trim());
                Navigator.pop(ctx);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryNeonPurple,
            ),
            child:
                const Text('Gönder', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 60) {
      return '${diff.inMinutes} dk önce';
    } else if (diff.inHours < 24) {
      return '${diff.inHours} saat önce';
    } else {
      return '${diff.inDays} gün önce';
    }
  }
}
