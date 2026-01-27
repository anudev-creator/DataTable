import 'package:translator/translator.dart';
import 'package:flutter/material.dart';
import 'dart:async';
import 'package:datatable/Services/LanguageProvider.dart';

class TranslationService {
  static final TranslationService _instance = TranslationService._internal();
  factory TranslationService() => _instance;
  TranslationService._internal();

  final GoogleTranslator _translator = GoogleTranslator();
  final Map<String, String> _cache = {};

  // Queue to handle translation requests sequentially to avoid rate limits
  final List<_TranslationRequest> _queue = [];
  bool _isProcessing = false;

  Future<String> translate(String text, {String to = 'en'}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return text;

    // Create a cache key based on text and target language (Invalidated previous cache with v2)
    final key = "${trimmed}_${to}_v2";
    if (_cache.containsKey(key)) {
      return _cache[key]!;
    }

    // Add to queue and wait for completion
    final completer = Completer<String>();
    _queue.add(_TranslationRequest(trimmed, to, completer));
    _processQueue();

    return completer.future;
  }

  Future<void> _processQueue() async {
    if (_isProcessing) return;
    _isProcessing = true;

    while (_queue.isNotEmpty) {
      final request = _queue.removeAt(0);
      try {
        // Check cache again in case it was populated while waiting
        final key = "${request.text}_${request.to}";
        if (_cache.containsKey(key)) {
          request.completer.complete(_cache[key]);
          continue;
        }

        print("Translating '${request.text}' to '${request.to}'");
        // Enforce source as English to ensure proper transliteration of names (e.g. Rajeevan -> രാജീവൻ)
        var translation = await _translator.translate(
          request.text,
          from: 'en',
          to: request.to,
        );
        _cache[key] = translation.text;
        request.completer.complete(translation.text);
      } catch (e) {
        print("Translation Error for '${request.text}': $e");
        request.completer.complete(request.text); // Return original on error
      }
      // Small delay to be gentle on the API
      await Future.delayed(const Duration(milliseconds: 200));
    }

    _isProcessing = false;
  }
}

class _TranslationRequest {
  final String text;
  final String to;
  final Completer<String> completer;

  _TranslationRequest(this.text, this.to, this.completer);
}

class TranslatableText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final TextOverflow? overflow;
  final int? maxLines;

  const TranslatableText(
    this.text, {
    super.key,
    this.style,
    this.textAlign,
    this.overflow,
    this.maxLines,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: LanguageProvider(),
      builder: (context, child) {
        final isMal = LanguageProvider().isMalayalam;
        if (!isMal) {
          return Text(
            text,
            style: style,
            textAlign: textAlign,
            overflow: overflow,
            maxLines: maxLines,
          );
        }

        return FutureBuilder<String>(
          future: TranslationService().translate(text, to: 'ml'),
          initialData: text, // Show original text while loading
          builder: (context, snapshot) {
            final displayText = snapshot.data ?? text;
            return Text(
              displayText,
              style: style,
              textAlign: textAlign,
              overflow: overflow,
              maxLines: maxLines,
            );
          },
        );
      },
    );
  }
}
