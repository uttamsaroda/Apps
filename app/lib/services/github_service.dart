import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/models.dart';

class GitHubVerifyResult {
  final bool ok;
  final String message;
  final String fullName;
  final bool isPrivate;
  final String defaultBranch;
  final bool workflowFound;

  const GitHubVerifyResult({
    required this.ok,
    required this.message,
    this.fullName = '',
    this.isPrivate = true,
    this.defaultBranch = 'main',
    this.workflowFound = false,
  });
}

class GitHubService {
  static const String workflowFile = 'gmail-automation.yml';
  final AppSettings settings;

  GitHubService(this.settings);

  Map<String, String> get _headers => {
        'Authorization': 'Bearer ${settings.githubToken.trim()}',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'Content-Type': 'application/json',
      };

  String get _repoPath =>
      'https://api.github.com/repos/${settings.githubOwner.trim()}/${settings.githubRepo.trim()}';

  /// Verifies GitHub PAT, repository access, and presence of gmail-automation.yml.
  Future<GitHubVerifyResult> verifyRepoConnection() async {
    if (!settings.isGitHubConfigured) {
      return const GitHubVerifyResult(
        ok: false,
        message: 'Enter GitHub Owner, Repository Name, and Personal Access Token first.',
      );
    }

    try {
      final repoResp = await http.get(Uri.parse(_repoPath), headers: _headers);
      if (repoResp.statusCode == 401) {
        return const GitHubVerifyResult(
          ok: false,
          message: 'Invalid or expired GitHub Personal Access Token (401).',
        );
      }
      if (repoResp.statusCode == 404) {
        return const GitHubVerifyResult(
          ok: false,
          message: 'Repository not found or token lacks repo access (404).',
        );
      }
      if (repoResp.statusCode < 200 || repoResp.statusCode >= 300) {
        return GitHubVerifyResult(
          ok: false,
          message: 'GitHub API error (${repoResp.statusCode}).',
        );
      }

      final repoData = jsonDecode(repoResp.body) as Map<String, dynamic>;
      final fullName = repoData['full_name']?.toString() ??
          '${settings.githubOwner}/${settings.githubRepo}';
      final isPrivate = repoData['private'] == true;
      final defaultBranch = repoData['default_branch']?.toString() ?? 'main';

      // Check if gmail-automation.yml workflow exists
      final wfResp = await http.get(
        Uri.parse('$_repoPath/actions/workflows/$workflowFile'),
        headers: _headers,
      );
      final workflowFound = wfResp.statusCode == 200;

      return GitHubVerifyResult(
        ok: true,
        fullName: fullName,
        isPrivate: isPrivate,
        defaultBranch: defaultBranch,
        workflowFound: workflowFound,
        message: workflowFound
            ? 'Verified! Connected to $fullName & $workflowFile is ready.'
            : 'Connected to $fullName, but .github/workflows/$workflowFile was not found yet.',
      );
    } catch (e) {
      return GitHubVerifyResult(
        ok: false,
        message: 'Connection failed: $e',
      );
    }
  }

  /// Triggers `.github/workflows/gmail-automation.yml` via workflow_dispatch.
  Future<void> triggerSendNow({
    String userId = '',
    List<String> overrideFiles = const [],
    List<String> overrideTo = const [],
    bool keepFiles = false,
  }) async {
    final uri = Uri.parse(
      '$_repoPath/actions/workflows/$workflowFile/dispatches',
    );
    final inputs = <String, String>{
      if (userId.trim().isNotEmpty) 'user_id': userId.trim(),
      if (overrideFiles.isNotEmpty) 'override_files': overrideFiles.join(','),
      if (overrideTo.isNotEmpty) 'override_to': overrideTo.join(','),
      if (keepFiles) 'keep_files': 'true',
    };
    final payload = <String, dynamic>{
      'ref': settings.githubBranch.trim(),
      if (inputs.isNotEmpty) 'inputs': inputs,
    };
    final resp = await http.post(
      uri,
      headers: _headers,
      body: jsonEncode(payload),
    );
    if (resp.statusCode != 204 && (resp.statusCode < 200 || resp.statusCode >= 300)) {
      throw Exception('Trigger workflow failed (${resp.statusCode}): ${resp.body}');
    }
  }

  /// Lists recent GitHub Actions workflow runs for gmail-automation.yml.
  Future<List<Map<String, dynamic>>> fetchWorkflowRuns() async {
    final uri = Uri.parse(
      '$_repoPath/actions/workflows/$workflowFile/runs?per_page=10',
    );
    final resp = await http.get(uri, headers: _headers);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Fetch runs failed (${resp.statusCode}): ${resp.body}');
    }
    final payload = jsonDecode(resp.body) as Map<String, dynamic>;
    final runs = payload['workflow_runs'] as List<dynamic>? ?? const [];
    return runs.map((e) => Map<String, dynamic>.from(e)).toList();
  }
}
