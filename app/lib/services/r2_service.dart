import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:http/http.dart' as http;
import '../models/models.dart';

class MailOpenStatus {
  final bool opened;
  final int openCount;
  final String firstOpenedAt;

  const MailOpenStatus({
    required this.opened,
    this.openCount = 0,
    this.firstOpenedAt = '',
  });
}

class R2UploadResult {
  final String key;
  final String url;

  const R2UploadResult({required this.key, required this.url});
}

class R2StorageStats {
  static const int defaultQuotaBytes = 2 * 1024 * 1024 * 1024; // 2 GB max per user

  final int usedBytes;
  final int totalBytes;
  final int objectCount;
  final bool exactBucket;

  const R2StorageStats({
    required this.usedBytes,
    this.totalBytes = defaultQuotaBytes,
    this.objectCount = 0,
    this.exactBucket = false,
  });

  int get freeBytes => (totalBytes - usedBytes).clamp(0, totalBytes);
  double get usedFraction => totalBytes > 0 ? (usedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;

  double get freeGB => freeBytes / (1024 * 1024 * 1024);
  double get totalGB => totalBytes / (1024 * 1024 * 1024);
  double get usedMB => usedBytes / (1024 * 1024);

  String get freeLabel => '${freeGB.toStringAsFixed(2)} GB Free';
  String get summaryLabel =>
      '${usedMB.toStringAsFixed(1)} MB used · ${freeGB.toStringAsFixed(2)} GB free';
}

class R2Service {
  // Permanently embedded & hidden from UI (v19 R2 gateway)
  static const String _workerBaseUrl = 'https://gmail-auto.graphics21-bd.workers.dev';
  static const String defaultWorkerUrl = _workerBaseUrl;
  static const String _deleteProtocol = 'r2-delete-v1';

  final String userId;

  const R2Service({this.userId = ''});

  String get folderPrefix {
    final cleanUid = userId.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    return cleanUid.isNotEmpty ? 'gmail/$cleanUid/' : 'gmail/';
  }

  String get _queueKey => '${folderPrefix}queue.json';
  String get _contactsKey => '${folderPrefix}contacts.json';
  String get _campaignsKey => '${folderPrefix}campaigns.json';
  String get _historyKey => '${folderPrefix}history.json';
  String get _scheduleKey => '${folderPrefix}schedule.json';
  String get _settingsKey => '${folderPrefix}settings.json';
  static const String _activeUserKey = 'gmail/active_user.json';

  String _withUserFolder(String name) {
    final clean = name.replaceFirst(RegExp(r'^/+'), '');
    if (clean.startsWith(folderPrefix)) return clean;
    final stripped = clean.replaceFirst(RegExp(r'^gmail/([^/]+/)?'), '');
    return '$folderPrefix$stripped';
  }

  static String _guessMimeType(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.mp4')) return 'video/mp4';
    if (lower.endsWith('.mp3')) return 'audio/mpeg';
    if (lower.endsWith('.wav')) return 'audio/wav';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.zip')) return 'application/zip';
    if (lower.endsWith('.txt')) return 'text/plain';
    return 'application/octet-stream';
  }

  static String buildObjectUrl(String key) {
    final encoded = key.split('/').map(Uri.encodeComponent).join('/');
    return '$_workerBaseUrl/$encoded';
  }

  Future<R2StorageStats> fetchStorageStats({
    required int fallbackUsedBytes,
    required int fallbackCount,
  }) async {
    try {
      final resp = await http.get(Uri.parse('$_workerBaseUrl/?stats=1&prefix=${Uri.encodeQueryComponent(folderPrefix)}'));
      if (resp.statusCode == 200) {
        final data = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
        if (data.containsKey('usedBytes')) {
          return R2StorageStats(
            usedBytes: (data['usedBytes'] as num?)?.toInt() ?? fallbackUsedBytes,
            totalBytes: (data['totalBytes'] as num?)?.toInt() ?? R2StorageStats.defaultQuotaBytes,
            objectCount: (data['objectCount'] as num?)?.toInt() ?? fallbackCount,
            exactBucket: true,
          );
        }
      }
    } catch (_) {}
    return R2StorageStats(
      usedBytes: fallbackUsedBytes,
      objectCount: fallbackCount,
      exactBucket: false,
    );
  }

  Future<Map<String, dynamic>> _getJson(String key) async {
    Object? lastError;
    for (int attempt = 1; attempt <= 2; attempt++) {
      try {
        final resp = await http
            .get(Uri.parse(buildObjectUrl(key)))
            .timeout(const Duration(seconds: 15));
        if (resp.statusCode == 404) return {};
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
        }
        if (resp.statusCode >= 500 || resp.statusCode == 429 || resp.statusCode == 408) {
          lastError = 'Slow or unstable internet (${resp.statusCode})';
          if (attempt < 2) {
            await Future<void>.delayed(Duration(seconds: attempt));
            continue;
          }
        }
        throw Exception('Could not load data (${resp.statusCode})');
      } catch (e) {
        lastError = e;
        if (attempt < 2) {
          await Future<void>.delayed(Duration(seconds: attempt));
          continue;
        }
      }
    }
    throw Exception('Slow or unstable internet — please try again. ($lastError)');
  }

  Future<void> _putJson(String key, Map<String, dynamic> data) async {
    final bytes = utf8.encode(const JsonEncoder.withIndent('  ').convert(data));
    for (int attempt = 1; attempt <= 3; attempt++) {
      try {
        final resp = await http
            .post(
              Uri.parse('$_workerBaseUrl/'),
              headers: {
                'X-File-Name': key,
                'X-File-Type': 'application/json',
              },
              body: bytes,
            )
            .timeout(const Duration(seconds: 20));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          return;
        }
        if (resp.statusCode >= 500 || resp.statusCode == 429 || resp.statusCode == 408) {
          if (attempt < 3) {
            await Future<void>.delayed(Duration(seconds: attempt));
            continue;
          }
          throw Exception('Slow or unstable internet — please try again in a moment.');
        }
        throw Exception('Save rejected (${resp.statusCode})');
      } catch (e) {
        if (attempt < 3) {
          await Future<void>.delayed(Duration(seconds: attempt));
          continue;
        }
        if (e.toString().contains('Slow or unstable internet') ||
            e.toString().contains('Save rejected')) {
          rethrow;
        }
        throw Exception('Slow or unstable internet — please try again in a moment.');
      }
    }
  }

  Future<EmailQueue> fetchQueue() async {
    final data = await _getJson(_queueKey);
    if (data.isEmpty) return EmailQueue();
    return EmailQueue.fromJson(data);
  }

  Future<void> saveQueue(EmailQueue queue) async {
    await _putJson(_queueKey, queue.toJson());
    if (userId.trim().isNotEmpty) {
      // Allows plain cron-job.org triggers without explicit user_id to resolve this user automatically
      try {
        await _putJson(_activeUserKey, {
          'uid': userId.trim(),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
      } catch (_) {}
    }
  }

  Future<UserSchedule> fetchSchedule() async {
    final data = await _getJson(_scheduleKey);
    if (data.isEmpty) return UserSchedule();
    return UserSchedule.fromJson(data);
  }

  Future<void> saveSchedule(UserSchedule schedule) async {
    await _putJson(_scheduleKey, schedule.toJson());
  }

  Future<AppSettings?> fetchUserSettings() async {
    final data = await _getJson(_settingsKey);
    if (data.isEmpty) return null;
    final owner = data['github_owner']?.toString() ?? '';
    final repo = data['github_repo']?.toString() ?? '';
    final branch = data['github_branch']?.toString() ?? 'main';
    final token = data['github_token']?.toString() ?? '';
    final reportLang = data['report_lang']?.toString() ?? 'bn';
    final geminiKey = data['gemini_api_key']?.toString() ?? '';
    final darkMode = data['dark_mode'] is bool ? data['dark_mode'] as bool : true;
    return AppSettings(
      githubOwner: owner,
      githubRepo: repo,
      githubBranch: branch.isEmpty ? 'main' : branch,
      githubToken: token,
      darkMode: darkMode,
      reportLang: reportLang.isEmpty ? 'bn' : reportLang,
      geminiApiKey: geminiKey,
    );
  }

  Future<void> saveUserSettings(AppSettings s) async {
    await _putJson(_settingsKey, {
      'github_owner': s.githubOwner,
      'github_repo': s.githubRepo,
      'github_branch': s.githubBranch.isEmpty ? 'main' : s.githubBranch,
      'github_token': s.githubToken,
      'dark_mode': s.darkMode,
      'report_lang': s.reportLang,
      'gemini_api_key': s.geminiApiKey,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<List<SavedCampaign>> fetchCampaigns() async {
    final data = await _getJson(_campaignsKey);
    final list = data['campaigns'] as List<dynamic>? ?? const [];
    return list
        .map((e) => SavedCampaign.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> saveCampaigns(List<SavedCampaign> campaigns) async {
    await _putJson(_campaignsKey, {
      'campaigns': campaigns.map((c) => c.toJson()).toList(),
    });
  }

  Future<List<SavedContact>> fetchContacts() async {
    final data = await _getJson(_contactsKey);
    final list = data['contacts'] as List<dynamic>? ?? const [];
    return list
        .map((e) => SavedContact.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> saveContacts(List<SavedContact> contacts) async {
    await _putJson(_contactsKey, {
      'contacts': contacts.map((c) => c.toJson()).toList(),
    });
  }

  Future<MailOpenStatus?> fetchOpenStatus(String trackId) async {
    if (trackId.trim().isEmpty) return null;
    try {
      final data = await _getJson('${folderPrefix}opens/$trackId.json');
      if (data.isEmpty || data['opened'] != true) return null;
      return MailOpenStatus(
        opened: true,
        openCount: (data['open_count'] as num?)?.toInt() ?? 1,
        firstOpenedAt: data['first_opened_at']?.toString() ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  Future<List<SendLogEntry>> fetchHistory() async {
    final data = await _getJson(_historyKey);
    final list = data['logs'] as List<dynamic>? ?? const [];
    return list
        .map((e) => SendLogEntry.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> saveHistory(List<SendLogEntry> logs) async {
    await _putJson(_historyKey, {
      'logs': logs.map((e) => e.toJson()).toList(),
    });
  }

  Future<R2UploadResult> uploadFile({
    required String fileName,
    required Uint8List bytes,
    void Function(int sent, int total)? onProgress,
  }) async {
    final objectKey = _withUserFolder(fileName);
    final dio = Dio();
    final resp = await dio.post<dynamic>(
      '$_workerBaseUrl/',
      data: Stream.fromIterable([bytes]),
      options: Options(
        headers: {
          'X-File-Name': objectKey,
          'X-File-Type': _guessMimeType(objectKey),
          Headers.contentLengthHeader: bytes.length,
        },
        responseType: ResponseType.json,
      ),
      onSendProgress: (sent, total) {
        if (onProgress != null) {
          onProgress(sent, total > 0 ? total : bytes.length);
        }
      },
    );

    final status = resp.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      throw Exception('Storage upload failed ($status)');
    }
    final data = resp.data is Map<String, dynamic>
        ? resp.data as Map<String, dynamic>
        : jsonDecode(resp.data.toString()) as Map<String, dynamic>;
    final key = (data['key'] as String?) ?? objectKey;
    final url = (data['url'] as String?) ?? buildObjectUrl(key);
    return R2UploadResult(key: key, url: url);
  }

  Future<void> deleteFile({required String fileName, String? url}) async {
    final normalizedKey = _withUserFolder(fileName);
    final rawUrl = (url ?? '').trim();
    final targetUrl =
        (rawUrl.isNotEmpty && rawUrl.startsWith(_workerBaseUrl))
            ? rawUrl
            : buildObjectUrl(normalizedKey);
    final uri = Uri.parse('$_workerBaseUrl/');
    for (int attempt = 1; attempt <= 3; attempt++) {
      try {
        final resp = await http
            .delete(
              uri,
              headers: {
                'Content-Type': 'application/json',
                'X-R2-Delete-Protocol': _deleteProtocol,
              },
              body: jsonEncode({'url': targetUrl}),
            )
            .timeout(const Duration(seconds: 20));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final data = jsonDecode(resp.body) as Map<String, dynamic>;
          if (data['ok'] == true && data['absent'] == true) {
            return;
          }
          throw Exception('Storage deletion could not be verified');
        }
        if (resp.statusCode >= 500 || resp.statusCode == 429 || resp.statusCode == 408) {
          if (attempt < 3) {
            await Future<void>.delayed(Duration(seconds: attempt));
            continue;
          }
        }
        throw Exception('Storage delete failed (${resp.statusCode})');
      } catch (e) {
        if (attempt < 3) {
          await Future<void>.delayed(Duration(seconds: attempt));
          continue;
        }
        rethrow;
      }
    }
  }

  /// Download a queued file from Storage to a user-selected local path with live progress.
  Future<void> downloadFile(
    QueuedFile file,
    String savePath, {
    void Function(double progress)? onProgress,
  }) async {
    final targetUrl = file.url.trim().isNotEmpty ? file.url.trim() : buildObjectUrl(file.name);
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(minutes: 10),
    ));
    await dio.download(
      targetUrl,
      savePath,
      onReceiveProgress: (received, total) {
        if (onProgress != null && total > 0) {
          onProgress((received / total).clamp(0.0, 1.0));
        }
      },
    );
  }
}
