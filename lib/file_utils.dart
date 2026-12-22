import 'dart:io';

import 'package:flutter/services.dart';
import 'l10n.dart';
import 'package:path_provider/path_provider.dart';

/// 保存附件到应用外部专属目录，返回文件路径。
Future<String> saveAttachment(String fileName, List<int> bytes) async {
  final dir = await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory();
  final folder = Directory('${dir.path}/attachments');
  if (!await folder.exists()) {
    await folder.create(recursive: true);
  }
  // 避免同名覆盖：同名文件追加序号
  var target = '${folder.path}/$fileName';
  var file = File(target);
  var i = 1;
  while (await file.exists()) {
    final dot = fileName.lastIndexOf('.');
    final base = dot > 0 ? fileName.substring(0, dot) : fileName;
    final ext = dot > 0 ? fileName.substring(dot) : '';
    target = '${folder.path}/${base}($i)$ext';
    file = File(target);
    i++;
  }
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

/// 通过平台通道调用系统应用打开文件。
class FileOpener {
  static const MethodChannel _channel = MethodChannel('amail/files');

  static Future<void> open(String path) async {
    try {
      await _channel.invokeMethod('openFile', {'path': path});
    } on PlatformException catch (e) {
      throw Exception(e.message ?? tr('无法打开文件'));
    }
  }
}

/// 去除 HTML 标签，保留可读文本（邮件正文兜底显示用）。
String stripHtml(String html) {
  var text = html
      .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), '')
      .replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), '')
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n\n')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'");
  return text.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}
