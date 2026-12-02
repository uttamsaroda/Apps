import 'dart:convert';
import 'package:http/http.dart' as http;
import 'r2_service.dart';

class AiDraftResult {
  final String subject;
  final String body;
  AiDraftResult({required this.subject, required this.body});
}

class AiWriterService {
  static const _geminiEndpoint =
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent';

  Future<AiDraftResult> generateEmail({
    required String topic,
    required String language, // 'en' | 'bn'
    required String tone, // 'Professional' | 'Friendly' | 'Formal' | 'Short'
    String existingDraft = '',
    bool polishMode = false,
    String userApiKey = '',
  }) async {
    final langLabel = language == 'bn' ? 'Bengali (বাংলা)' : 'English';
    final instruction = polishMode && existingDraft.trim().isNotEmpty
        ? 'Rewrite and polish the following rough email draft in $langLabel with a $tone tone. '
          'Return ONLY a valid JSON object with keys "subject" and "body" (no markdown fences, no extra text).\n\n'
          'Extra note: ${topic.trim()}\nDraft:\n${existingDraft.trim()}'
        : 'Write a clear, well-structured email in $langLabel with a $tone tone about the topic below. '
          'Do not include a sign-off signature block (the app appends the user signature automatically). '
          'Return ONLY a valid JSON object with keys "subject" and "body" (no markdown fences, no extra text).\n\n'
          'Topic: ${topic.trim()}';

    final key = userApiKey.trim();
    if (key.isNotEmpty) {
      final resp = await http
          .post(
            Uri.parse('$_geminiEndpoint?key=${Uri.encodeQueryComponent(key)}'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'contents': [
                {
                  'parts': [
                    {'text': instruction}
                  ]
                }
              ],
              'generationConfig': {
                'responseMimeType': 'application/json',
                'temperature': 0.65,
              },
            }),
          )
          .timeout(const Duration(seconds: 30));

      if (resp.statusCode != 200) {
        String detail = resp.body;
        try {
          detail = (jsonDecode(resp.body)['error']?['message'] ?? resp.body).toString();
        } catch (_) {}
        throw Exception('Gemini API error (${resp.statusCode}): $detail');
      }
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final rawText = data['candidates']?[0]?['content']?['parts']?[0]?['text']?.toString() ?? '';
      return _parseResult(rawText);
    }

    // Fallback: call embedded Cloudflare Worker /ai-write proxy (uses worker secret GEMINI_API_KEY)
    const workerUrl = '${R2Service.defaultWorkerUrl}/ai-write';
    final resp = await http
        .post(
          Uri.parse(workerUrl),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'topic': topic.trim(),
            'language': language,
            'tone': tone,
            'existingDraft': existingDraft.trim(),
            'polishMode': polishMode,
          }),
        )
        .timeout(const Duration(seconds: 30));

    if (resp.statusCode != 200) {
      String msg = 'AI service unavailable (${resp.statusCode}).';
      try {
        final errJson = jsonDecode(resp.body);
        if (errJson is Map && errJson['error'] != null) {
          msg = errJson['error'].toString();
        }
      } catch (_) {}
      throw Exception(msg);
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final subject = data['subject']?.toString().trim() ?? '';
    final body = data['body']?.toString().trim() ?? '';
    if (subject.isEmpty && body.isEmpty) {
      throw Exception('AI returned an empty draft. Please try a clearer prompt.');
    }
    return AiDraftResult(subject: subject, body: body);
  }

  AiDraftResult _parseResult(String raw) {
    var cleaned = raw.trim();
    if (cleaned.startsWith('```')) {
      cleaned = cleaned.replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '');
      cleaned = cleaned.replaceFirst(RegExp(r'\s*```$'), '');
    }
    final parsed = jsonDecode(cleaned) as Map<String, dynamic>;
    return AiDraftResult(
      subject: parsed['subject']?.toString().trim() ?? '',
      body: parsed['body']?.toString().trim() ?? '',
    );
  }
}
