/// GHOST CHAT ortak arayüz bileşenleri.
///
/// Tüm ekranlar bu dosyadaki bileşenleri kullanarak tutarlı, sade ve
/// profesyonel bir görünüm elde eder. Renkler daima [AppColors] üzerinden
/// okunur; böylece tema değişiklikleri anında yansır.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../constants/app_colors.dart';
import '../../l10n/app_l10n.dart';
import '../../theme/app_theme.dart';

export '../../theme/app_theme.dart' show AppSpacing, AppRadius;

// =====================================================================
// GÖRSEL ÇÖZÜCÜ
// =====================================================================

final Map<String, Uint8List> _base64Cache = {};

/// http(s) URL, `data:image` Base64 URI veya yerel dosya yolunu
/// [ImageProvider]'a çevirir. Geçersizse `null` döner.
ImageProvider? ghostImageProvider(String? source) {
  if (source == null) return null;
  final s = source.trim();
  if (s.isEmpty) return null;
  try {
    if (s.startsWith('http://') || s.startsWith('https://')) {
      return CachedNetworkImageProvider(s);
    }
    if (s.startsWith('data:image')) {
      final bytes = _base64Cache.putIfAbsent(s, () {
        final comma = s.indexOf(',');
        return base64Decode(comma == -1 ? s : s.substring(comma + 1));
      });
      return MemoryImage(bytes);
    }
    if (!s.contains('://') && File(s).existsSync()) {
      return FileImage(File(s));
    }
  } catch (_) {}
  return null;
}

// =====================================================================
// AVATAR
// =====================================================================

/// Baş harf yedekli, çevrimiçi göstergeli avatar.
class GhostAvatar extends StatelessWidget {
  final String? imageUrl;
  final String name;
  final double size;
  final bool? isOnline;
  final bool showRing;
  final VoidCallback? onTap;

  const GhostAvatar({
    super.key,
    this.imageUrl,
    required this.name,
    this.size = 40,
    this.isOnline,
    this.showRing = false,
    this.onTap,
  });

  static const List<Color> _palette = [
    Color(0xFF7C5CFF),
    Color(0xFF3B82F6),
    Color(0xFF10B981),
    Color(0xFFF59E0B),
    Color(0xFFEF4444),
    Color(0xFFEC4899),
    Color(0xFF06B6D4),
    Color(0xFF8B5CF6),
  ];

  String get _initials {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.characters.first.toUpperCase();
    return (parts.first.characters.first + parts.last.characters.first)
        .toUpperCase();
  }

  Color get _color {
    if (name.isEmpty) return _palette.first;
    final h = name.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0x7fffffff);
    return _palette[h % _palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final provider = ghostImageProvider(imageUrl);
    final color = _color;

    Widget avatar = Container(
      key: imageUrl != null ? ValueKey('avatar_$imageUrl') : null,
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withOpacity(0.18),
        border: showRing
            ? Border.all(color: AppColors.primaryNeonPurple, width: 2)
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: provider != null
          ? Image(
              key: imageUrl != null ? ValueKey('image_$imageUrl') : null,
              image: provider,
              width: size,
              height: size,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => _InitialsFallback(
                initials: _initials,
                color: color,
                size: size,
              ),
            )
          : _InitialsFallback(initials: _initials, color: color, size: size),
    );

    if (isOnline != null) {
      final dot = (size * 0.28).clamp(8.0, 16.0);
      avatar = Stack(
        clipBehavior: Clip.none,
        children: [
          avatar,
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: dot,
              height: dot,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isOnline!
                    ? AppColors.onlineIndicator
                    : AppColors.offlineIndicator,
                border: Border.all(color: AppColors.backgroundColor, width: 2),
              ),
            ),
          ),
        ],
      );
    }

    if (onTap != null) {
      avatar = MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(onTap: onTap, child: avatar),
      );
    }
    return avatar;
  }
}

class _InitialsFallback extends StatelessWidget {
  final String initials;
  final Color color;
  final double size;
  const _InitialsFallback(
      {required this.initials, required this.color, required this.size});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        initials,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w700,
          fontSize: size * 0.38,
          height: 1,
        ),
      ),
    );
  }
}

// =====================================================================
// BUTONLAR
// =====================================================================

enum GhostButtonVariant { primary, secondary, ghost, danger }

class GhostButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final GhostButtonVariant variant;
  final bool loading;
  final bool expand;
  final bool compact;

  const GhostButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.variant = GhostButtonVariant.primary,
    this.loading = false,
    this.expand = false,
    this.compact = false,
  });

  const GhostButton.secondary({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = false,
    this.compact = false,
  }) : variant = GhostButtonVariant.secondary;

  const GhostButton.ghost({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = false,
    this.compact = false,
  }) : variant = GhostButtonVariant.ghost;

  const GhostButton.danger({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = false,
    this.compact = false,
  }) : variant = GhostButtonVariant.danger;

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null || loading;
    final height = compact ? 36.0 : 46.0;
    late Color bg;
    late Color fg;
    Gradient? grad;
    BorderSide side = BorderSide.none;
    List<BoxShadow>? shadows;
    switch (variant) {
      case GhostButtonVariant.primary:
        bg = AppColors.primaryNeonPurple;
        fg = Colors.white;
        grad = AppColors.neonGradient;
        side = BorderSide(color: Colors.white.withOpacity(0.14), width: 1);
        if (!disabled && !AppColors.isLight) {
          shadows = [
            BoxShadow(
              color: AppColors.primaryNeonPurple.withOpacity(0.28),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ];
        }
        break;
      case GhostButtonVariant.secondary:
        bg = AppColors.cardColor;
        fg = AppColors.primaryText;
        side = BorderSide(color: AppColors.borderColor);
        break;
      case GhostButtonVariant.ghost:
        bg = Colors.transparent;
        fg = AppColors.secondaryText;
        break;
      case GhostButtonVariant.danger:
        bg = AppColors.errorColor;
        fg = Colors.white;
        side = BorderSide(color: Colors.white.withOpacity(0.14), width: 1);
        break;
    }

    final child = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading)
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2, color: fg),
          )
        else if (icon != null)
          Icon(icon, size: compact ? 16 : 18, color: fg),
        if (loading || icon != null) const SizedBox(width: 8),
        Flexible(
          child: Text(
            AppL10n.of(context).s(label),
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: fg,
              fontWeight: FontWeight.w600,
              fontSize: compact ? 13 : 14,
              letterSpacing: -0.1,
            ),
          ),
        ),
      ],
    );

    return Opacity(
      opacity: disabled && !loading ? 0.5 : 1,
      child: Container(
        height: height,
        width: expand ? double.infinity : null,
        decoration: BoxDecoration(
          color: grad == null ? bg : null,
          gradient: disabled ? null : grad,
          borderRadius: BorderRadius.circular(AppRadius.md),
          boxShadow: shadows,
        ),
        child: Material(
          color: disabled && grad != null ? bg : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            side: side,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: disabled ? null : onPressed,
            hoverColor: Colors.white.withOpacity(0.08),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 20),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Kare, ince kenarlıklı ikon butonu (araç çubukları için).
class GhostIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;
  final Color? color;
  final Color? background;
  final bool active;
  final int? badgeCount;

  const GhostIconButton({
    super.key,
    required this.icon,
    this.onPressed,
    this.tooltip,
    this.size = 40,
    this.color,
    this.background,
    this.active = false,
    this.badgeCount,
  });

  @override
  Widget build(BuildContext context) {
    final fg = color ??
        (active ? AppColors.primaryNeonPurple : AppColors.secondaryText);
    final bg =
        background ?? (active ? AppColors.accentSoft : Colors.transparent);
    Widget btn = SizedBox(
      width: size,
      height: size,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.md),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          hoverColor: AppColors.veryLightGray.withOpacity(0.6),
          child: Icon(icon, size: size * 0.5, color: fg),
        ),
      ),
    );
    if (badgeCount != null && badgeCount! > 0) {
      btn = Stack(
        clipBehavior: Clip.none,
        children: [
          btn,
          Positioned(top: -2, right: -2, child: GhostBadge(count: badgeCount!)),
        ],
      );
    }
    if (tooltip != null) btn = Tooltip(message: tooltip!, child: btn);
    return btn;
  }
}

/// Kırmızı sayı rozeti.
class GhostBadge extends StatelessWidget {
  final int count;
  const GhostBadge({super.key, required this.count});

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 18),
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.errorColor,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: AppColors.backgroundColor, width: 2),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: const TextStyle(
            color: Colors.white,
            fontSize: 10,
            fontWeight: FontWeight.w700,
            height: 1),
      ),
    );
  }
}

// =====================================================================
// YÜZEYLER
// =====================================================================

/// Kenarlıklı, yuvarlatılmış kart.
class GhostCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;
  final Gradient? gradient;
  final double radius;

  const GhostCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.onTap,
    this.color,
    this.borderColor,
    this.gradient,
    this.radius = AppRadius.lg,
  });

  @override
  Widget build(BuildContext context) {
    final content = Material(
      color: gradient != null
          ? Colors.transparent
          : (color ?? AppColors.surfaceColor),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: borderColor ?? AppColors.borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: onTap == null
            ? Colors.transparent
            : AppColors.veryLightGray.withOpacity(0.35),
        splashColor: onTap == null ? Colors.transparent : null,
        highlightColor: onTap == null ? Colors.transparent : null,
        child: Padding(padding: padding, child: child),
      ),
    );

    if (gradient == null) return content;

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: content,
    );
  }
}

/// Bölüm başlığı (ör. "SOHBETLER", "AYARLAR").
class GhostSectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  const GhostSectionHeader({
    super.key,
    required this.title,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(4, 16, 4, 8),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              AppL10n.of(context).s(title).toUpperCase(),
              style: TextStyle(
                color: AppColors.hintText,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Sayfa üst başlığı: başlık + alt başlık + eylemler.
class GhostPageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final Widget? leading;
  final EdgeInsetsGeometry padding;

  const GhostPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.leading,
    this.padding = const EdgeInsets.fromLTRB(20, 16, 12, 12),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  AppL10n.of(context).s(title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.primaryText,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    AppL10n.of(context).s(subtitle!),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(color: AppColors.secondaryText, fontSize: 13),
                  ),
                ],
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

// =====================================================================
// FORM
// =====================================================================

class GhostTextField extends StatelessWidget {
  final TextEditingController? controller;
  final String? label;
  final String? hint;
  final IconData? prefixIcon;
  final Widget? suffix;
  final bool obscure;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final String? Function(String?)? validator;
  final int? maxLines;
  final int? minLines;
  final int? maxLength;
  final bool enabled;
  final bool autofocus;
  final FocusNode? focusNode;
  final TextAlign? textAlign;
  final TextStyle? style;

  const GhostTextField({
    super.key,
    this.controller,
    this.label,
    this.hint,
    this.prefixIcon,
    this.suffix,
    this.obscure = false,
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.validator,
    this.maxLines = 1,
    this.minLines,
    this.maxLength,
    this.enabled = true,
    this.autofocus = false,
    this.focusNode,
    this.textAlign,
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    final field = TextFormField(
      controller: controller,
      obscureText: obscure,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      onChanged: onChanged,
      onFieldSubmitted: onSubmitted,
      validator: validator,
      maxLines: obscure ? 1 : maxLines,
      minLines: minLines,
      maxLength: maxLength,
      enabled: enabled,
      autofocus: autofocus,
      focusNode: focusNode,
      textAlign: textAlign ?? TextAlign.start,
      style: style ?? TextStyle(color: AppColors.primaryText, fontSize: 14.5),
      cursorColor: AppColors.primaryNeonPurple,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: prefixIcon != null ? Icon(prefixIcon, size: 20) : null,
        suffixIcon: suffix,
        counterText: '',
      ),
    );
    if (label == null) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text(
            label!,
            style: TextStyle(
              color: AppColors.secondaryText,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        field,
      ],
    );
  }
}

/// Yuvarlak arama kutusu.
class GhostSearchField extends StatelessWidget {
  final TextEditingController? controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final FocusNode? focusNode;

  /// Metin varken sağda "temizle" (x) düğmesi gösterilsin mi?
  /// Yalnızca [controller] verildiğinde çalışır.
  final bool showClear;

  const GhostSearchField({
    super.key,
    this.controller,
    this.hint = 'Ara',
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
    this.focusNode,
    this.showClear = true,
  });

  @override
  Widget build(BuildContext context) {
    final ctrl = controller;
    Widget? clearButton;
    if (showClear && ctrl != null) {
      clearButton = ValueListenableBuilder<TextEditingValue>(
        valueListenable: ctrl,
        builder: (context, value, _) {
          if (value.text.isEmpty) return const SizedBox.shrink();
          return IconButton(
            tooltip: AppL10n.instance.tr('Temizle', 'Clear'),
            icon: const Icon(Icons.close_rounded, size: 18),
            splashRadius: 18,
            onPressed: () {
              ctrl.clear();
              onChanged?.call('');
            },
          );
        },
      );
    }
    return SizedBox(
      height: 40,
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        autofocus: autofocus,
        textInputAction: TextInputAction.search,
        style: TextStyle(color: AppColors.primaryText, fontSize: 14),
        cursorColor: AppColors.primaryNeonPurple,
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          suffixIcon: clearButton,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            borderSide:
                BorderSide(color: AppColors.primaryNeonPurple, width: 1.2),
          ),
        ),
      ),
    );
  }
}

// =====================================================================
// LİSTE ÖĞELERİ & DURUMLAR
// =====================================================================

/// Ayar / menü satırı.
class GhostListTile extends StatelessWidget {
  final IconData? icon;
  final Color? iconColor;
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool selected;
  final bool destructive;
  final bool dense;
  final GhostButtonVariant? variant;

  const GhostListTile({
    super.key,
    this.icon,
    this.iconColor,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.selected = false,
    this.destructive = false,
    this.dense = false,
    this.variant,
  });

  @override
  Widget build(BuildContext context) {
    final isDestructive = destructive || variant == GhostButtonVariant.danger;
    final titleColor =
        isDestructive ? AppColors.errorColor : AppColors.primaryText;
    final ic = isDestructive
        ? AppColors.errorColor
        : (iconColor ?? AppColors.secondaryText);
    return Material(
      color: selected ? AppColors.accentSoft : Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadius.md),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: AppColors.veryLightGray.withOpacity(0.45),
        child: Padding(
          padding:
              EdgeInsets.symmetric(horizontal: 12, vertical: dense ? 8 : 12),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 12)],
              if (leading == null && icon != null) ...[
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: ic.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Icon(icon, size: 18, color: ic),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      AppL10n.of(context).s(title),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color:
                            selected ? AppColors.primaryNeonPurple : titleColor,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        AppL10n.of(context).s(subtitle!),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: AppColors.secondaryText, fontSize: 12.5),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            ],
          ),
        ),
      ),
    );
  }
}

/// Boş durum görünümü.
class GhostEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  const GhostEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Icon(icon, size: 30, color: AppColors.primaryNeonPurple),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: AppColors.primaryText,
                    fontSize: 17,
                    fontWeight: FontWeight.w700),
              ),
              if (message != null) ...[
                const SizedBox(height: 6),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: AppColors.secondaryText,
                      fontSize: 13.5,
                      height: 1.45),
                ),
              ],
              if (action != null) ...[const SizedBox(height: 20), action!],
            ],
          ),
        ),
      ),
    );
  }
}

/// Küçük etiket (rozet / durum).
class GhostChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color? color;
  const GhostChip({super.key, required this.label, this.icon, this.color});

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.primaryNeonPurple;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: c.withOpacity(0.12),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: c),
            const SizedBox(width: 5)
          ],
          Text(AppL10n.of(context).s(label),
              style: TextStyle(
                  color: c, fontSize: 12, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

// =====================================================================
// GERİ BİLDİRİM
// =====================================================================

enum GhostToastType { info, success, error, warning }

/// Tutarlı snackbar gösterimi.
void showGhostToast(
  BuildContext context,
  String message, {
  GhostToastType type = GhostToastType.info,
  Duration duration = const Duration(seconds: 3),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final text = AppL10n.instance.s(message);
  IconData icon;
  Color color;
  switch (type) {
    case GhostToastType.success:
      icon = Icons.check_circle_rounded;
      color = AppColors.successColor;
      break;
    case GhostToastType.error:
      icon = Icons.error_rounded;
      color = AppColors.errorColor;
      break;
    case GhostToastType.warning:
      icon = Icons.warning_rounded;
      color = AppColors.warningColor;
      break;
    case GhostToastType.info:
      icon = Icons.info_rounded;
      color = AppColors.infoColor;
      break;
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: duration,
        content: Row(
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    );
}

/// Onay diyaloğu. Onaylanırsa `true` döner.
Future<bool> showGhostConfirm(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = 'Onayla',
  String cancelLabel = 'Vazgeç',
  bool destructive = false,
  GhostButtonVariant variant = GhostButtonVariant.primary,
}) async {
  final l10n = AppL10n.instance;
  final shownTitle = l10n.s(title);
  final shownMessage = message == null ? null : l10n.s(message);
  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(shownTitle),
      content: shownMessage != null ? Text(shownMessage) : null,
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        GhostButton.ghost(
            label: cancelLabel,
            compact: true,
            onPressed: () => Navigator.pop(ctx, false)),
        destructive || variant == GhostButtonVariant.danger
            ? GhostButton.danger(
                label: confirmLabel,
                compact: true,
                onPressed: () => Navigator.pop(ctx, true))
            : GhostButton(
                label: confirmLabel,
                compact: true,
                variant: variant,
                onPressed: () => Navigator.pop(ctx, true)),
      ],
    ),
  );
  return res ?? false;
}

/// Ekran genişliğine göre düzen kararı.
class GhostBreakpoints {
  static const double mobile = 720;
  static const double desktop = 1100;
  static bool isMobile(BuildContext c) => MediaQuery.sizeOf(c).width < mobile;
  static bool isDesktop(BuildContext c) =>
      MediaQuery.sizeOf(c).width >= desktop;
}
