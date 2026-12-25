import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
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
    return SharePlus.instance.share(ShareParams(text: text, subject: subject));
  }

  /// 分享歌曲卡片：优先分享封面图片（微信/QQ/朋友圈可识别为图片卡片）。
  ///
  /// [imageUrl] 为歌曲封面；[caption] 为「歌名 - 歌手」描述。
  /// 若封面下载失败，退化为纯文本分享。
  static Future<ShareResult> shareSongCard({
    required String? imageUrl,
    required String caption,
  }) async {
    if (imageUrl != null && imageUrl.isNotEmpty) {
      try {
        final response = await http
            .get(Uri.parse(imageUrl), headers: const {'User-Agent': 'KA Music'})
            .timeout(const Duration(seconds: 8));
        if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
          final dir = await getTemporaryDirectory();
          final file = File('${dir.path}/ka_share_song.jpg');
          await file.writeAsBytes(response.bodyBytes, flush: true);
          return await SharePlus.instance.share(ShareParams(
            files: [XFile(file.path, mimeType: 'image/jpeg')],
            text: '$caption\n来自 KA Music',
            subject: 'KA Music 歌曲分享',
          ));
        }
      } catch (error) {
        debugPrint('[KA Music][share] 封面下载失败，退化为文字: $error');
      }
    }
    return SharePlus.instance.share(
      ShareParams(
        text: '$caption\n来自 KA Music',
        subject: 'KA Music 歌曲分享',
      ),
    );
  }

  /// 分享本地音频文件（已下载的歌曲），微信/QQ 可作为文件/音乐发送。
  static Future<ShareResult> shareAudioFile({
    required String filePath,
    required String caption,
  }) {
    return SharePlus.instance.share(ShareParams(
      files: [XFile(filePath)],
      text: caption,
      subject: 'KA Music 歌曲分享',
    ));
  }
}
