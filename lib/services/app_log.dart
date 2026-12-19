import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

enum AppLogLevel { debug, info, warn, error }

/// One line in the in-app request/diagnostic log.
class AppLogEntry {
  AppLogEntry({
    required this.at,
    required this.level,
    required this.tag,
    required this.message,
  });

  final DateTime at;
  final AppLogLevel level;
  final String tag;
  final String message;

  String get levelLabel {
    switch (level) {
      case AppLogLevel.debug:
        return 'DBG';
      case AppLogLevel.info:
        return 'INF';
      case AppLogLevel.warn:
        return 'WRN';
      case AppLogLevel.error:
        return 'ERR';
    }
  }

  /// `12:03:41.207  ERR  http  POST /recorder/add -> 500 (412ms)`
  String format() {
    final h = at.hour.toString().padLeft(2, '0');
    final m = at.minute.toString().padLeft(2, '0');
    final s = at.second.toString().padLeft(2, '0');
    final ms = at.millisecond.toString().padLeft(3, '0');
    return '$h:$m:$s.$ms  $levelLabel  $tag  $message';
  }

  /// Full timestamp form used for the exported file.
  String formatExport() {
    final y = at.year.toString().padLeft(4, '0');
    final mo = at.month.toString().padLeft(2, '0');
    final d = at.day.toString().padLeft(2, '0');
    return '$y-$mo-$d ${format()}';
  }
}

/// Zero-dependency rolling log for the client itself.
///
/// biliLive-tools keeps its own log on the PC; until now the phone had nothing
/// comparable, so every "不刷新 / 点了没反应" report had to be reverse-engineered
/// from the server side. This keeps the last [maxEntries] events in memory,
/// mirrors them to one file per day under `baolive_logs/`, and keeps [retentionDays]
/// days on disk. On startup the newest files are read back, so重启后历史不会丢。
class AppLog {
  AppLog._();
  static final AppLog instance = AppLog._();

  static const int maxEntries = 1200;
  static const int retentionDays = 7;

  /// 单日文件软上限：日志刷屏（比如轮询地址写错）时不至于把存储写爆。
  static const int _maxFileBytes = 4 * 1024 * 1024;

  static final RegExp _linePattern = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}):(\d{2})\.(\d{3})\s+(DBG|INF|WRN|ERR)\s+(\S+)\s(.*)$',
  );

  final List<AppLogEntry> _entries = <AppLogEntry>[];
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  Directory? _logDir;
  File? _file;
  String _fileDay = '';
  int _fileBytes = 0;
  bool _dayCapped = false;
  int _restoredFromDisk = 0;
  bool _sinkReady = false;
  Future<void>? _sinkInit;
  Future<void> _writeChain = Future<void>.value();

  /// 启动时从上一周文件里回填的条数，供诊断页显示。
  int get restoredFromDisk => _restoredFromDisk;

  List<AppLogEntry> get entries => List<AppLogEntry>.unmodifiable(_entries);

  List<AppLogEntry> tail(int count) {
    if (count <= 0) return const <AppLogEntry>[];
    final start = _entries.length > count ? _entries.length - count : 0;
    return _entries.sublist(start);
  }

  /// Wires the on-disk mirror (best effort; a failure only disables persistence).
  Future<void> ensureSink() {
    return _sinkInit ??= _initSink();
  }

  static String _dayKey(DateTime at) {
    final y = at.year.toString().padLeft(4, '0');
    final m = at.month.toString().padLeft(2, '0');
    final d = at.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> _initSink() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final logDir = Directory(
        '${dir.path}${Platform.pathSeparator}baolive_logs',
      );
      if (!await logDir.exists()) {
        await logDir.create(recursive: true);
      }
      _logDir = logDir;
      await _pruneAndRestore(logDir);
      final file = _fileFor(logDir, DateTime.now());
      _fileBytes = (await file.exists()) ? await file.length() : 0;
      _sinkReady = true;
      add(
        AppLogLevel.info,
        'app',
        _restoredFromDisk > 0
            ? '日志已就绪：$retentionDays 天 · 恢复 $_restoredFromDisk 条历史 · ${file.path}'
            : '日志已就绪：$retentionDays 天 · ${file.path}',
        mirror: false,
      );
      _mirrorRaw('--- 启动 ${DateTime.now().toIso8601String()} ---');
    } catch (_) {
      _sinkReady = false;
    }
  }

  /// 按天挑文件：跨天写新文件，日期变了就换手。
  File _fileFor(Directory dir, DateTime at) {
    final day = _dayKey(at);
    if (_file != null && _fileDay == day) return _file!;
    final file = File('${dir.path}${Platform.pathSeparator}app-$day.log');
    _file = file;
    _fileDay = day;
    _fileBytes = 0;
    _dayCapped = false;
    return file;
  }

  /// 清掉超过保留期的日志文件，并把最近两天的内容回填到内存。
  Future<void> _pruneAndRestore(Directory dir) async {
    final cutoffKey = _dayKey(
      DateTime.now().subtract(const Duration(days: retentionDays)),
    );
    final kept = <({String day, File file})>[];
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (!name.startsWith('app-') || !name.endsWith('.log')) continue;
        final day = name.substring(4, name.length - 4);
        if (day.compareTo(cutoffKey) < 0) {
          try {
            await entity.delete();
          } catch (_) {
            // 删不掉就留着，不影响读写。
          }
          continue;
        }
        kept.add((day: day, file: entity));
      }
      // 旧版本只写过 app.log / app.old.log，一次性清掉。
      for (final legacy in const ['app.log', 'app.old.log']) {
        final file = File('${dir.path}${Platform.pathSeparator}$legacy');
        if (await file.exists()) {
          try {
            await file.delete();
          } catch (_) {}
        }
      }
    } catch (_) {
      return;
    }

    kept.sort((a, b) => a.day.compareTo(b.day));
    final recent = kept.length > 2 ? kept.sublist(kept.length - 2) : kept;
    final restored = <AppLogEntry>[];
    for (final item in recent) {
      try {
        final text = await item.file.readAsString();
        for (final line in text.split('\n')) {
          final match = _linePattern.firstMatch(line.trimRight());
          if (match == null) continue;
          final level = switch (match.group(8)) {
            'ERR' => AppLogLevel.error,
            'WRN' => AppLogLevel.warn,
            'DBG' => AppLogLevel.debug,
            _ => AppLogLevel.info,
          };
          restored.add(
            AppLogEntry(
              at: DateTime(
                int.parse(match.group(1)!),
                int.parse(match.group(2)!),
                int.parse(match.group(3)!),
                int.parse(match.group(4)!),
                int.parse(match.group(5)!),
                int.parse(match.group(6)!),
                int.parse(match.group(7)!),
              ),
              level: level,
              tag: match.group(9)!,
              message: match.group(10)!,
            ),
          );
        }
      } catch (_) {
        // 单个文件坏掉就跳过。
      }
    }
    if (restored.isEmpty) return;
    restored.sort((a, b) => a.at.compareTo(b.at));
    final start = restored.length > maxEntries
        ? restored.length - maxEntries
        : 0;
    _entries
      ..clear()
      ..addAll(restored.sublist(start));
    _restoredFromDisk = restored.length;
    revision.value++;
  }

  void debug(String tag, String message) =>
      add(AppLogLevel.debug, tag, message);
  void info(String tag, String message) => add(AppLogLevel.info, tag, message);
  void warn(String tag, String message) => add(AppLogLevel.warn, tag, message);

  void error(String tag, String message, [Object? error, StackTrace? stack]) {
    final buffer = StringBuffer(message);
    if (error != null) {
      buffer.write(' | ');
      buffer.write(error.toString().replaceAll('\n', ' '));
    }
    add(AppLogLevel.error, tag, buffer.toString());
    if (stack != null && kDebugMode) {
      add(
        AppLogLevel.debug,
        tag,
        stack.toString().split('\n').take(4).join(' ⏎ '),
      );
    }
  }

  /// Records one HTTP exchange; `path` keeps its query string so a failing page
  /// can be reproduced verbatim from the log.
  void http({
    required String method,
    required String path,
    required int status,
    required int elapsedMs,
    int? bytes,
    String? note,
  }) {
    final level = status >= 500
        ? AppLogLevel.error
        : status >= 400
        ? AppLogLevel.warn
        : AppLogLevel.info;
    final size = bytes == null ? '' : ' ${_humanBytes(bytes)}';
    final extra = (note == null || note.isEmpty) ? '' : ' · $note';
    add(level, 'http', '$method $path -> $status (${elapsedMs}ms$size)$extra');
  }

  void add(
    AppLogLevel level,
    String tag,
    String message, {
    bool mirror = true,
  }) {
    final entry = AppLogEntry(
      at: DateTime.now(),
      level: level,
      tag: tag,
      message: message,
    );
    _entries.add(entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(0, _entries.length - maxEntries);
    }
    revision.value++;
    if (mirror) _mirror(entry);
  }

  /// 只清内存与当前视图，磁盘上的历史保留（下一次写会接着同一文件）。
  void clear() {
    _entries.clear();
    revision.value++;
    _mirrorRaw('--- 日志视图已清空 ---');
  }

  /// 清空全部：内存 + 磁盘上所有日志文件，并立刻重新落一条“已清空”标记。
  Future<void> clearAll() async {
    _entries.clear();
    revision.value++;
    _flushTimer?.cancel();
    _flushTimer = null;
    await _flushPending();
    var removed = 0;
    final dir = _logDir;
    if (dir != null && await dir.exists()) {
      try {
        await for (final entity in dir.list(followLinks: false)) {
          if (entity is! File) continue;
          try {
            await entity.delete();
            removed++;
          } catch (_) {}
        }
      } catch (_) {}
    }
    _file = null;
    _fileDay = '';
    _fileBytes = 0;
    _dayCapped = false;
    _restoredFromDisk = 0;
    if (dir != null) {
      _fileFor(dir, DateTime.now());
      _mirrorRaw('--- 日志已清空 ${DateTime.now().toIso8601String()} ---');
    }
    add(
      AppLogLevel.info,
      'app',
      '客户端日志已清空：删除 $removed 个文件，内存已清',
      mirror: false,
    );
  }

  String dump() {
    final buffer = StringBuffer()
      ..writeln('# baolive 客户端日志')
      ..writeln('# 导出时间 ${DateTime.now().toIso8601String()}')
      ..writeln('# 共 ${_entries.length} 条 · 磁盘保留 $retentionDays 天')
      ..writeln();
    for (final e in _entries) {
      buffer.writeln(e.formatExport());
    }
    return buffer.toString();
  }

  Future<File?> exportTo(File destination) async {
    try {
      await destination.parent.create(recursive: true);
      await destination.writeAsString(dump(), flush: true);
      return destination;
    } catch (e) {
      error('app', '导出日志失败', e);
      return null;
    }
  }

  void _mirror(AppLogEntry entry) {
    if (!_sinkReady) {
      unawaited(ensureSink());
      return;
    }
    _mirrorRaw(entry.formatExport());
  }

  void _mirrorRaw(String line) {
    final dir = _logDir;
    if (dir == null) return;
    _fileFor(dir, DateTime.now());
    if (_fileBytes > _maxFileBytes) {
      if (!_dayCapped) {
        _dayCapped = true;
        add(
          AppLogLevel.warn,
          'app',
          '当天日志已超过 ${(_maxFileBytes ~/ (1024 * 1024))}MB，'
              '本日余下日志只留在内存，可在诊断页清空',
          mirror: false,
        );
      }
      return;
    }
    _fileBytes += line.length + 1;
    // 先攒在内存里，400ms 合成一次 append。
    // 之前每条日志各发一次 writeAsString（HTTP 日志 + 状态日志叠加时每秒
    // 十几次 open/close），在低端机上会明显拖慢主线程 IO。
    _pending
      ..write(line)
      ..write('\n');
    if (_pending.length >= 8 * 1024) {
      unawaited(_flushPending());
      return;
    }
    _flushTimer ??= Timer(const Duration(milliseconds: 400), () {
      _flushTimer = null;
      unawaited(_flushPending());
    });
  }

  final StringBuffer _pending = StringBuffer();
  Timer? _flushTimer;

  /// 把缓冲里的日志一次性落盘；[clearAll] 与退出前都必须先调用它。
  Future<void> _flushPending() async {
    final dir = _logDir;
    if (dir == null || _pending.isEmpty) return _writeChain;
    final text = _pending.toString();
    _pending.clear();
    final file = _fileFor(dir, DateTime.now());
    // 串行写：保证顺序，也不让清空操作和写入互相穿插。
    _writeChain = _writeChain.then((_) async {
      try {
        await file.writeAsString(text, mode: FileMode.append, flush: false);
      } catch (_) {
        _sinkReady = false;
      }
    });
    return _writeChain;
  }

  /// 立即落盘（生命周期切后台时调用，避免最后几百毫秒的日志丢失）。
  Future<void> flush() => _flushPending();

  /// 磁盘上还留着的按天文件（新→旧），供诊断页「历史文件」使用。
  ///
  /// 内存里只放最近 [maxEntries] 条，所以「保留 7 天」在 UI 上不能只看内存；
  /// 这里把每天的完整文件列出来，用户能单独查看/复制某一天。
  Future<List<({String day, int bytes})>> listFiles() async {
    final dir = _logDir;
    if (dir == null || !await dir.exists()) return const [];
    final out = <({String day, int bytes})>[];
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (!name.startsWith('app-') || !name.endsWith('.log')) continue;
        try {
          final stat = await entity.stat();
          out.add((day: name.substring(4, name.length - 4), bytes: stat.size));
        } catch (_) {
          // 统计不到大小就跳过这一条。
        }
      }
    } catch (_) {
      return const [];
    }
    out.sort((a, b) => b.day.compareTo(a.day));
    return out;
  }

  /// 读取某一天（`yyyy-MM-dd`）的完整日志正文；文件不存在时返回空串。
  Future<String> readDay(String day) async {
    final dir = _logDir;
    if (dir == null || day.isEmpty) return '';
    final file = File('${dir.path}${Platform.pathSeparator}app-$day.log');
    if (!await file.exists()) return '';
    try {
      return await file.readAsString();
    } catch (_) {
      return '';
    }
  }

  static String _humanBytes(int bytes) {
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
  }

  /// Convenience for `catch (_) {}` sites that must not crash the caller but
  /// still should leave a trace. 低价值清理型 catch 用 [AppLogLevel.debug]，
  /// 否则日志会被"关流失败"这类噪音刷满。
  static void swallow(
    String tag,
    String what,
    Object error, {
    AppLogLevel level = AppLogLevel.warn,
  }) {
    instance.add(
      level,
      tag,
      '$what 被忽略：${error.toString().replaceAll('\n', ' ')}',
    );
  }

  /// Encodes a compact JSON snapshot for the "复制诊断" action.
  String dumpJson() {
    return jsonEncode({
      'exportedAt': DateTime.now().toIso8601String(),
      'entries': _entries.map((e) => e.formatExport()).toList(),
    });
  }
}
