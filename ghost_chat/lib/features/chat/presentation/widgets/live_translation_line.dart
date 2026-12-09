import 'package:flutter/material.dart';

import '../../../../core/chat/live_translate.dart';
import '../../../../core/constants/app_colors.dart';

class IncomingMessageText extends StatefulWidget {
  final String text;
  final Color color;
  final Widget original;

  const IncomingMessageText({
    super.key,
    required this.text,
    required this.color,
    required this.original,
  });

  @override
  State<IncomingMessageText> createState() => _IncomingMessageTextState();
}

class _IncomingMessageTextState extends State<IncomingMessageText> {
  String? _translated;
  bool _showOriginal = false;

  @override
  void initState() {
    super.initState();
    LiveTranslate.instance.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    LiveTranslate.instance.removeListener(_load);
    super.dispose();
  }

  @override
  void didUpdateWidget(IncomingMessageText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _load();
  }

  Future<void> _load() async {
    final result = await LiveTranslate.instance.translate(widget.text);
    if (!mounted) return;
    setState(() => _translated = result);
  }

  @override
  Widget build(BuildContext context) {
    final translated = _translated;
    if (translated == null || translated.isEmpty || _showOriginal) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          widget.original,
          if (translated != null && translated.isNotEmpty)
            GestureDetector(
              onTap: () => setState(() => _showOriginal = false),
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Çeviri · ${LiveTranslate.instance.languageLabel}',
                  style: TextStyle(
                    color: AppColors.accent,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          translated,
          style: TextStyle(color: widget.color, fontSize: 14.5, height: 1.35),
        ),
        GestureDetector(
          onTap: () => setState(() => _showOriginal = true),
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Orijinal',
              style: TextStyle(
                color: AppColors.accent,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class LiveTranslationLine extends StatefulWidget {
  final String text;
  final Color color;

  const LiveTranslationLine({
    super.key,
    required this.text,
    required this.color,
  });

  @override
  State<LiveTranslationLine> createState() => _LiveTranslationLineState();
}

class _LiveTranslationLineState extends State<LiveTranslationLine> {
  String? _translated;
  bool _showOriginal = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(LiveTranslationLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _load();
  }

  Future<void> _load() async {
    final result = await LiveTranslate.instance.translate(widget.text);
    if (!mounted) return;
    setState(() => _translated = result);
  }

  @override
  Widget build(BuildContext context) {
    final translated = _translated;
    if (translated == null || translated.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _showOriginal ? widget.text : translated,
            style: TextStyle(color: widget.color, fontSize: 13.5, height: 1.3),
          ),
          const SizedBox(height: 2),
          GestureDetector(
            onTap: () => setState(() => _showOriginal = !_showOriginal),
            child: Text(
              _showOriginal
                  ? 'Çeviri · ${LiveTranslate.instance.languageLabel}'
                  : 'Orijinal',
              style: TextStyle(
                color: AppColors.accent,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> showReadLanguageSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (ctx) {
      return ListenableBuilder(
        listenable: LiveTranslate.instance,
        builder: (context, _) {
          final current = LiveTranslate.instance.language;
          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 12),
                Text(
                  'Mesajları bu dilde oku',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 8),
                for (final entry in LiveTranslate.languages.entries)
                  ListTile(
                    title: Text(entry.value),
                    trailing: current == entry.key
                        ? Icon(Icons.check_rounded, color: AppColors.accent)
                        : null,
                    onTap: () async {
                      await LiveTranslate.instance.setLanguage(entry.key);
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                  ),
              ],
            ),
          );
        },
      );
    },
  );
}
