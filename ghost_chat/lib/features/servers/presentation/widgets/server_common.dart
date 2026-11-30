/// Sunucular modülünde ortak kullanılan küçük görsel bileşenler.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';

/// Sunucu kodunu panoya kopyalar ve kullanıcıya bildirir.
void copyServerCode(BuildContext context, String code, {String? message}) {
  Clipboard.setData(ClipboardData(text: code));
  showGhostToast(
    context,
    message ?? 'Kod kopyalandı: $code',
    type: GhostToastType.success,
    duration: const Duration(seconds: 2),
  );
}

/// Bir kullanıcının profil görselini (varsa) döndürür.
String? avatarUrlFor(String uid) {
  if (uid.isEmpty) return null;
  final data = AppDataService.instance;
  if (data.currentUser.uid == uid) return data.currentUser.profileImageUrl;
  return data.findUserByUid(uid)?.profileImageUrl;
}

/// Yuvarlatılmış kare sunucu simgesi: görsel varsa görsel, yoksa emoji.
class ServerIcon extends StatelessWidget {
  final GhostServer server;
  final double size;
  final double? radius;
  final Color? background;

  const ServerIcon({
    super.key,
    required this.server,
    this.size = 48,
    this.radius,
    this.background,
  });

  @override
  Widget build(BuildContext context) {
    // Önce logoUrl'yi kontrol et, sonra imageUrl'yi, en son emoji
    final provider = ghostImageProvider(server.logoUrl ?? server.imageUrl);
    final r = radius ?? size * 0.3;
    final emoji = Center(
      child: Text(
        server.iconEmoji.isNotEmpty
            ? server.iconEmoji
            : (server.name.isNotEmpty
                ? server.name.characters.first.toUpperCase()
                : '?'),
        style: TextStyle(
          fontSize: size * 0.46,
          height: 1,
          color: AppColors.textPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: background ?? AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(r),
      ),
      clipBehavior: Clip.antiAlias,
      child: provider != null
          ? Image(
              image: provider,
              width: size,
              height: size,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => emoji,
            )
          : emoji,
    );
  }
}

/// Banner görseli (http / base64 / dosya). Geçersizse sade bir yüzey çizer.
class ServerBanner extends StatelessWidget {
  final String? url;
  final double height;
  final BorderRadius? borderRadius;
  final bool fade;

  const ServerBanner({
    super.key,
    required this.url,
    this.height = 96,
    this.borderRadius,
    this.fade = true,
  });

  @override
  Widget build(BuildContext context) {
    final provider = ghostImageProvider(url);
    final fallback = Container(
      color: AppColors.surfaceAlt,
      alignment: Alignment.center,
      child: Icon(Icons.image_outlined, color: AppColors.textMuted, size: 28),
    );
    Widget child = SizedBox(
      height: height,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (provider != null)
            Image(
              image: provider,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => fallback,
            )
          else
            fallback,
          if (fade)
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black.withOpacity(0.55)],
                  stops: const [0.35, 1],
                ),
              ),
            ),
        ],
      ),
    );
    if (borderRadius != null) {
      child = ClipRRect(borderRadius: borderRadius!, child: child);
    }
    return child;
  }
}

/// Kanal içeriği üst başlığı (metin ve ses kanalları için ortak).
class ChannelHeaderBar extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String title;
  final String? topic;
  final Widget? leading;
  final List<Widget> actions;

  const ChannelHeaderBar({
    super.key,
    required this.icon,
    required this.title,
    this.iconColor,
    this.topic,
    this.leading,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final available =
          c.maxWidth - (leading != null ? 56 : 16) - 40 - actions.length * 38;
      final showTopic = available > 260;
      final titleMax =
          (showTopic ? available * 0.45 : available).clamp(60.0, 420.0);
      return _bar(titleMax, showTopic);
    });
  }

  Widget _bar(double titleMax, bool showTopic) {
    return Container(
      height: 56,
      padding: EdgeInsets.only(left: leading != null ? 6 : 16, right: 8),
      decoration: BoxDecoration(
        color: AppColors.background,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 4)],
          Icon(icon, size: 22, color: iconColor ?? AppColors.textMuted),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: titleMax),
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 15.5,
              ),
            ),
          ),
          if (topic != null && topic!.isNotEmpty && showTopic) ...[
            Container(
              width: 1,
              height: 20,
              margin: const EdgeInsets.symmetric(horizontal: 12),
              color: AppColors.border,
            ),
            Expanded(
              child: Text(
                topic!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
            ),
          ] else
            const Spacer(),
          ...actions,
        ],
      ),
    );
  }
}

/// Basit "üzerine gelince" durumu sağlayan yardımcı.
class HoverBuilder extends StatefulWidget {
  final Widget Function(BuildContext context, bool hovered) builder;
  const HoverBuilder({super.key, required this.builder});

  @override
  State<HoverBuilder> createState() => _HoverBuilderState();
}

class _HoverBuilderState extends State<HoverBuilder> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) {
        if (mounted) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (mounted) setState(() => _hovered = false);
      },
      child: widget.builder(context, _hovered),
    );
  }
}
