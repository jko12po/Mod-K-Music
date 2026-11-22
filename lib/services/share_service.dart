import 'package:flutter/foundation.dart';
import 'package:share_plus/share_plus.dart';

/// 系统分享服务：调起系统分享面板，让用户直接选择微信、QQ、朋友圈等。
///
/// 与「复制到剪贴板」不同，`Share.share` 会打开 Android 的 ACTION_SEND，
/// 目标应用（微信/QQ/朋友圈）会直接出现在分享列表里。
class ShareService {
  ShareService._();

  static final ShareService instance = ShareService._();

  /// 分享纯文本（歌曲、歌单信息）。
  static Future<ShareResult> shareText(
    String text, {
    String subject = 'KA Music 分享',
  }) {
    return Share.share(text, subject: subject);
  }
}
