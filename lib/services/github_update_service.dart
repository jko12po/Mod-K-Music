import 'dart:convert';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';


/// 当前登录的 GitHub 账号（令牌仅保存在本机，用于读取「祈」自己的发布）。
class GitHubAccount {
  const GitHubAccount({
    required this.token,
    required this.login,
    this.repo,
    this.avatarUrl,
  });

  final String token;
  final String login;
  final String? repo;
  final String? avatarUrl;

  bool get hasRepo => repo != null && repo!.trim().isNotEmpty;

  String get profileUrl => 'https://github.com/$login';
  String get releaseUrl => hasRepo ? 'https://github.com/$repo/releases' : profileUrl;
}

/// 「祈」的 GitHub 登录与发布源管理。
///
/// 登录后直接从用户自己的 GitHub Releases 检测并下载魔改版更新，
/// 不再依赖原作者的更新接口。
class GitHubUpdateService extends ChangeNotifier {
  GitHubUpdateService._();

  static final GitHubUpdateService instance = GitHubUpdateService._();

  static const _tokenKey = 'github.qi.token';
  static const _loginKey = 'github.qi.login';
  static const _repoKey = 'github.qi.repo';
  static const _avatarKey = 'github.qi.avatar';

  static const _apiBase = 'https://api.github.com';

  final http.Client _client = http.Client();

  GitHubAccount? _account;

  GitHubAccount? get currentAccount => _account;
  bool get isLoggedIn => _account != null;

  Map<String, String> get _headers => {
    'Accept': 'application/vnd.github+json',
    'Authorization': 'Bearer ${_account!.token}',
    'X-GitHub-Api-Version': '2022-11-28',
  };

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_tokenKey);
    final login = prefs.getString(_loginKey);
    if (token == null || token.trim().isEmpty || login == null || login.isEmpty) {
      _account = null;
    } else {
      _account = GitHubAccount(
        token: token,
        login: login,
        repo: prefs.getString(_repoKey),
        avatarUrl: prefs.getString(_avatarKey),
      );
    }
    notifyListeners();
  }

  /// 用 GitHub 个人访问令牌（PAT）登录，验证账号并保存。
  Future<GitHubAccount> signInWithToken(String rawToken) async {
    final token = rawToken.trim();
    if (token.isEmpty) {
      throw StateError('请输入 GitHub 令牌');
    }
    final response = await _client.get(
      Uri.parse('$_apiBase/user'),
      headers: {
        'Accept': 'application/vnd.github+json',
        'Authorization': 'Bearer $token',
      },
    );
    if (response.statusCode != 200) {
      throw StateError(
        response.statusCode == 401
            ? 'GitHub 令牌无效或已过期'
            : 'GitHub 登录失败（${response.statusCode}）',
      );
    }
    final user = jsonDecode(response.body);
    final login = user['login']?.toString() ?? '';
    if (login.isEmpty) {
      throw StateError('无法读取 GitHub 用户名');
    }
    _account = GitHubAccount(
      token: token,
      login: login,
      repo: _account?.repo,
      avatarUrl: user['avatar_url']?.toString(),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token);
    await prefs.setString(_loginKey, login);
    if (_account!.avatarUrl != null) {
      await prefs.setString(_avatarKey, _account!.avatarUrl!);
    }
    notifyListeners();
    return _account!;
  }

  Future<void> signOut() async {
    _account = null;
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.remove(_tokenKey),
      prefs.remove(_loginKey),
      prefs.remove(_repoKey),
      prefs.remove(_avatarKey),
    ]);
    notifyListeners();
  }

  /// 拉取当前账号下有写权限的仓库（按最近更新排序）。
  Future<List<String>> listRepos() async {
    final account = _account;
    if (account == null) return const [];
    final response = await _client.get(
      Uri.parse('$_apiBase/user/repos?per_page=100&sort=updated&affiliation=owner'),
      headers: _headers,
    );
    if (response.statusCode != 200) {
      throw StateError('读取 GitHub 仓库失败（${response.statusCode}）');
    }
    final raw = jsonDecode(response.body);
    if (raw is! List) return const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map((item) => item['full_name']?.toString() ?? '')
        .where((name) => name.isNotEmpty)
        .toList();
  }

  Future<void> selectRepo(String fullName) async {
    final account = _account;
    if (account == null) return;
    _account = GitHubAccount(
      token: account.token,
      login: account.login,
      repo: fullName.trim(),
      avatarUrl: account.avatarUrl,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_repoKey, fullName.trim());
    notifyListeners();
  }

  /// 当前账号选定仓库的 Releases latest API 地址。
  String? get releaseApiUrl {
    final account = _account;
    if (account == null || !account.hasRepo) return null;
    return '$_apiBase/repos/${account.repo}/releases/latest';
  }

  Map<String, String>? get authHeaders =>
      _account == null ? null : _headers;

  /// 打开 GitHub 令牌创建页，方便用户在手机浏览器里授权。
  static Uri get tokenSettingsUri => Uri.parse(
    'https://github.com/settings/tokens/new?scopes=repo&description=KA%20Music%20(Qi)',
  );

}
