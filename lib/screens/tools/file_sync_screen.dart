import 'package:flutter/material.dart';

import '../../models/tool_models.dart';
import '../../services/tools_api.dart';
import '../../theme/flush_theme.dart';
import '../../widgets/server_file_picker.dart';
import '../../widgets/tool_controls.dart';
import '../netdisk_auth_sheet.dart';

class FileSyncScreen extends StatefulWidget {
  const FileSyncScreen({
    super.key,
    required this.api,
    required this.onOpenQueue,
  });

  final BaoLiveToolsApi api;
  final VoidCallback onOpenQueue;

  @override
  State<FileSyncScreen> createState() => _FileSyncScreenState();
}

class _FileSyncScreenState extends State<FileSyncScreen> {
  static const _syncTypes = <String, String>{
    'baiduPCS': '百度网盘',
    'aliyunpan': '阿里云盘',
    'alist': 'Alist',
    'pan123': '123网盘',
    'quark': '夸克网盘',
    'copy': '服务器目录复制',
  };
  static const _aliyunDriveTypes = <String, String>{
    'backup': '备份盘',
    'resource': '资源库',
  };

  final _targetPathController = TextEditingController();
  final List<ServerFileItem> _files = [];
  final Set<String> _submittedPaths = {};
  final Set<String> _failedPaths = {};
  String _syncType = 'baiduPCS';
  String _aliyunDriveType = 'backup';
  bool _removeOrigin = false;
  bool _checkingLogin = false;
  bool _testingUpload = false;
  bool _submitting = false;
  bool? _loggedIn;
  String? _loginError;
  String? _testMessage;
  bool _testFailed = false;
  int _processedCount = 0;
  int _submittingTotal = 0;
  String? _activeFilePath;
  _SyncSubmissionResult? _submissionResult;

  bool get _operationBusy => _submitting || _checkingLogin || _testingUpload;

  bool _supportsMobileAuth(String type) =>
      type == 'quark' ||
      type == 'baiduPCS' ||
      type == 'pan123' ||
      type == 'aliyunpan';

  /// 手机端直接完成网盘授权（电脑端「文件同步」里那套登录流程）。
  Future<void> _openNetdiskAuth() async {
    final changed = await openNetdiskAuthSheet(
      context: context,
      client: widget.api.client,
      syncType: _syncType,
    );
    if (!mounted) return;
    setState(() {
      _loggedIn = null;
      _loginError = null;
      _testMessage = changed ? '授权已提交，正在复查登录状态…' : null;
      _testFailed = false;
    });
    await _checkLogin();
  }

  @override
  void dispose() {
    _targetPathController.dispose();
    super.dispose();
  }

  Future<void> _addFiles() async {
    if (_operationBusy) return;
    try {
      final selected = await showServerFilePicker(
        context,
        widget.api,
        title: '选择要同步的服务端文件',
        multiSelect: true,
      );
      if (!mounted || selected == null || selected.isEmpty) return;
      setState(() {
        final knownPaths = _files.map((file) => file.path).toSet();
        for (final file in selected) {
          if (!file.isDirectory && knownPaths.add(file.path)) {
            _files.add(file);
          }
        }
        _submissionResult = null;
        _submittedPaths.clear();
        _failedPaths.clear();
      });
    } catch (error) {
      if (mounted) {
        showToolResult(
          context,
          '选择文件失败：${toolErrorMessage(error)}',
          error: true,
        );
      }
    }
  }

  void _removeFile(ServerFileItem file) {
    if (_operationBusy) return;
    setState(() {
      _files.removeWhere((item) => item.path == file.path);
      _failedPaths.remove(file.path);
      _submittedPaths.remove(file.path);
      _submissionResult = null;
    });
  }

  void _clearFiles() {
    if (_operationBusy || _files.isEmpty) return;
    setState(() {
      _files.clear();
      _submittedPaths.clear();
      _failedPaths.clear();
      _submissionResult = null;
    });
  }

  void _changeSyncType(String? value) {
    if (value == null || _operationBusy || value == _syncType) return;
    setState(() {
      _syncType = value;
      _loggedIn = null;
      _loginError = null;
      _testMessage = null;
      _testFailed = false;
      _submissionResult = null;
    });
  }

  Future<void> _checkLogin() async {
    if (_operationBusy) return;
    final type = _syncType;
    setState(() {
      _checkingLogin = true;
      _loggedIn = null;
      _loginError = null;
    });
    try {
      final loggedIn = await widget.api.checkSyncLogin(type);
      if (!mounted || type != _syncType) return;
      setState(() => _loggedIn = loggedIn);
    } catch (error) {
      if (mounted && type == _syncType) {
        setState(() => _loginError = toolErrorMessage(error));
      }
    } finally {
      if (mounted && type == _syncType) {
        setState(() => _checkingLogin = false);
      }
    }
  }

  Future<void> _testUpload() async {
    if (_operationBusy) return;
    final type = _syncType;
    final targetPath = _targetPathController.text.trim();
    setState(() {
      _testingUpload = true;
      _testMessage = null;
      _testFailed = false;
    });
    try {
      await widget.api.testSyncUpload(type: type, targetPath: targetPath);
      if (!mounted || type != _syncType) return;
      setState(() {
        _testMessage =
            '${_syncTypes[type]}上传测试成功${targetPath.isEmpty ? '，默认位置可用' : '，目标路径可用'}';
        _testFailed = false;
      });
    } catch (error) {
      if (mounted && type == _syncType) {
        setState(() {
          _testMessage = '上传测试失败：${toolErrorMessage(error)}';
          _testFailed = true;
        });
      }
    } finally {
      if (mounted && type == _syncType) {
        setState(() => _testingUpload = false);
      }
    }
  }

  Future<void> _sync() async {
    if (_operationBusy) return;
    if (_files.isEmpty) {
      showToolResult(context, '请至少选择一个服务端文件', error: true);
      return;
    }
    FocusScope.of(context).unfocus();

    final files = List<ServerFileItem>.of(_files);
    final type = _syncType;
    final targetPath = _targetPathController.text.trim();
    final removeOrigin = _removeOrigin;
    final driveType = _aliyunDriveType;
    final submitted = <String>{};
    final failures = <_SyncFailure>[];

    setState(() {
      _submitting = true;
      _processedCount = 0;
      _submittingTotal = files.length;
      _activeFilePath = null;
      _submissionResult = null;
      _submittedPaths.clear();
      _failedPaths.clear();
    });

    try {
      for (final file in files) {
        if (mounted) setState(() => _activeFilePath = file.path);
        try {
          await widget.api.syncFile(
            file: file.path,
            type: type,
            targetPath: targetPath,
            removeOrigin: removeOrigin,
            aliyunpanDriveType: type == 'aliyunpan' ? driveType : 'backup',
          );
          submitted.add(file.path);
          _submittedPaths.add(file.path);
        } catch (error) {
          final message = toolErrorMessage(error);
          failures.add(_SyncFailure(name: file.name, message: message));
          _failedPaths.add(file.path);
        } finally {
          _processedCount++;
          if (mounted) setState(() {});
        }
      }
      if (!mounted) return;
      setState(() {
        _files.removeWhere((file) => submitted.contains(file.path));
        _submissionResult = _SyncSubmissionResult(
          submitted: submitted.length,
          failures: failures,
        );
      });
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
          _activeFilePath = null;
        });
      }
    }
  }

  String get _submitHint {
    if (_submitting) {
      return '正在逐个提交 $_processedCount/$_submittingTotal，请稍候';
    }
    if (_files.isEmpty) return '请先添加服务端文件';
    if (_loggedIn == false) return '当前同步方式未登录，仍可在配置完成后重试';
    final target = _targetPathController.text.trim();
    return target.isEmpty ? '上传到服务端配置的默认位置' : '目标：$target';
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final result = _submissionResult;

    return ToolPageScaffold(
      title: '文件同步',
      subtitle: '将服务端文件逐个提交到网盘或指定目录',
      actions: [
        IconButton(
          tooltip: '查看任务队列',
          onPressed: _submitting ? null : widget.onOpenQueue,
          icon: const Icon(Icons.format_list_bulleted_rounded),
        ),
        const SizedBox(width: 4),
      ],
      bottom: _SubmitBar(
        fileCount: _files.length,
        hint: _submitHint,
        submitting: _submitting,
        enabled: !_operationBusy && _files.isNotEmpty,
        progress: _submitting && _submittingTotal > 0
            ? _processedCount / _submittingTotal
            : null,
        onSubmit: _sync,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ToolSection(
            title: '1. 输入文件',
            description: '可一次选择多个文件；同步在服务端执行，不会先下载到手机。',
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: _operationBusy ? null : _addFiles,
                    icon: const Icon(Icons.add, size: 19),
                    label: Text(_files.isEmpty ? '添加服务端文件' : '继续添加'),
                  ),
                  if (_files.isNotEmpty)
                    TextButton.icon(
                      onPressed: _operationBusy ? null : _clearFiles,
                      icon: const Icon(Icons.clear_all, size: 19),
                      label: const Text('清空'),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      '已选择 ${_files.length} 个',
                      style: TextStyle(fontSize: 12, color: t.ink3),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_files.isEmpty)
                ToolEmpty(
                  message: '尚未选择文件\n支持视频、弹幕及任意服务端文件',
                  action: OutlinedButton.icon(
                    onPressed: _operationBusy ? null : _addFiles,
                    icon: const Icon(Icons.folder_open_outlined),
                    label: const Text('浏览服务端文件'),
                  ),
                )
              else
                for (var index = 0; index < _files.length; index++)
                  _SelectedFileRow(
                    file: _files[index],
                    hasBorder: index < _files.length - 1,
                    active: _activeFilePath == _files[index].path,
                    submitted: _submittedPaths.contains(_files[index].path),
                    failed: _failedPaths.contains(_files[index].path),
                    onRemove: _operationBusy
                        ? null
                        : () => _removeFile(_files[index]),
                  ),
            ],
          ),
          ToolSection(
            title: '2. 同步设置',
            children: [
              ToolDropdown<String>(
                label: '同步类型',
                value: _syncType,
                items: _syncTypes.keys.toList(),
                itemLabel: (value) => _syncTypes[value] ?? value,
                onChanged: _changeSyncType,
              ),
              if (_syncType == 'aliyunpan')
                ToolDropdown<String>(
                  label: '阿里云盘上传位置',
                  value: _aliyunDriveType,
                  items: _aliyunDriveTypes.keys.toList(),
                  itemLabel: (value) => _aliyunDriveTypes[value] ?? value,
                  onChanged: (value) {
                    if (value == null || _operationBusy) return;
                    setState(() => _aliyunDriveType = value);
                  },
                ),
              ToolTextField(
                label: '目标路径',
                controller: _targetPathController,
                hint: _syncType == 'copy' ? '输入服务端目标目录' : '留空则使用服务端默认位置',
                helper: '路径由服务端解析；网盘路径与服务端目录请勿混用。',
                enabled: !_operationBusy,
                onChanged: (_) {
                  setState(() {
                    _testMessage = null;
                    _testFailed = false;
                  });
                },
              ),
              ToolSwitchRow(
                title: '上传完成后移除源文件',
                subtitle: '仅在同步任务完成后由服务端处理源文件，请谨慎开启。',
                value: _removeOrigin,
                onChanged: (value) {
                  if (!_operationBusy) {
                    setState(() => _removeOrigin = value);
                  }
                },
              ),
            ],
          ),
          ToolSection(
            title: '3. 连接检查',
            description: '登录状态读取电脑端配置；未登录时可直接在这里授权，夸克支持扫码。',
            children: [
              Row(
                children: [
                  Expanded(
                    child: _CheckButton(
                      label: '检查登录状态',
                      icon: Icons.verified_user_outlined,
                      busy: _checkingLogin,
                      onPressed: _operationBusy ? null : _checkLogin,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _CheckButton(
                      label: '上传测试',
                      icon: Icons.cloud_done_outlined,
                      busy: _testingUpload,
                      onPressed: _operationBusy ? null : _testUpload,
                    ),
                  ),
                ],
              ),
              if (_supportsMobileAuth(_syncType))
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _operationBusy ? null : _openNetdiskAuth,
                    icon: const Icon(Icons.qr_code_2, size: 18),
                    label: Text(_syncType == 'quark' ? '扫码授权夸克网盘' : '在此完成授权'),
                  ),
                ),
              if (_loginError != null)
                ToolMessage(
                  message: '登录状态检查失败：$_loginError',
                  error: true,
                  onRetry: _operationBusy ? null : _checkLogin,
                )
              else if (_loggedIn != null)
                ToolMessage(
                  message: _loggedIn!
                      ? '${_syncTypes[_syncType]}登录状态正常'
                      : '${_syncTypes[_syncType]}尚未登录或授权已失效',
                  error: !_loggedIn!,
                  onRetry: _operationBusy ? null : _checkLogin,
                ),
              if (_testMessage != null)
                ToolMessage(
                  message: _testMessage!,
                  error: _testFailed,
                  onRetry: _testFailed && !_operationBusy ? _testUpload : null,
                ),
            ],
          ),
          if (result != null)
            ToolSection(
              title: '提交结果',
              children: [
                ToolMessage(
                  message: _resultMessage(result),
                  error: result.failures.isNotEmpty,
                  onRetry:
                      result.failures.isNotEmpty &&
                          _files.isNotEmpty &&
                          !_operationBusy
                      ? _sync
                      : null,
                ),
                if (result.submitted > 0)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _submitting ? null : widget.onOpenQueue,
                      icon: const Icon(Icons.format_list_bulleted_rounded),
                      label: const Text('查看任务队列'),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  String _resultMessage(_SyncSubmissionResult result) {
    final buffer = StringBuffer('已提交 ${result.submitted} 个同步任务');
    if (result.failures.isNotEmpty) {
      buffer.write('，${result.failures.length} 个文件未提交');
      for (final failure in result.failures) {
        buffer.write('\n${failure.name}：${failure.message}');
      }
      buffer.write('\n已成功提交的文件已从列表移除，可直接重试剩余文件。');
    } else {
      buffer.write('，可前往任务队列查看实际上传进度。');
    }
    return buffer.toString();
  }
}

class _SelectedFileRow extends StatelessWidget {
  const _SelectedFileRow({
    required this.file,
    required this.hasBorder,
    required this.active,
    required this.submitted,
    required this.failed,
    required this.onRemove,
  });

  final ServerFileItem file;
  final bool hasBorder;
  final bool active;
  final bool submitted;
  final bool failed;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final Widget status;
    if (active) {
      status = const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    } else if (failed) {
      status = Icon(Icons.error_outline, color: t.red, size: 20);
    } else if (submitted) {
      status = Icon(Icons.check_circle_outline, color: t.emerald, size: 20);
    } else {
      status = Icon(Icons.insert_drive_file_outlined, color: t.blue, size: 20);
    }

    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: hasBorder ? BorderSide(color: t.line) : BorderSide.none,
        ),
      ),
      child: ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        minLeadingWidth: 28,
        leading: status,
        title: Text(
          file.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 14, color: t.ink1),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            active ? '正在提交：${file.path}' : file.path,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, height: 1.4, color: t.ink3),
          ),
        ),
        trailing: IconButton(
          tooltip: '移出列表',
          onPressed: onRemove,
          icon: const Icon(Icons.close, size: 20),
        ),
      ),
    );
  }
}

class _CheckButton extends StatelessWidget {
  const _CheckButton({
    required this.label,
    required this.icon,
    required this.busy,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: busy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(icon, size: 18),
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

class _SubmitBar extends StatelessWidget {
  const _SubmitBar({
    required this.fileCount,
    required this.hint,
    required this.submitting,
    required this.enabled,
    required this.progress,
    required this.onSubmit,
  });

  final int fileCount;
  final String hint;
  final bool submitting;
  final bool enabled;
  final double? progress;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
      decoration: BoxDecoration(
        color: t.canvas,
        border: Border(top: BorderSide(color: t.line)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$fileCount 个文件待上传',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: t.ink1,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  hint,
                  textAlign: TextAlign.end,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, height: 1.4, color: t.ink3),
                ),
              ),
            ],
          ),
          if (progress != null) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: progress,
              minHeight: 3,
              color: t.navActive,
              backgroundColor: t.trackBg,
            ),
          ],
          const SizedBox(height: 10),
          ToolPrimaryButton(
            label: '开始上传（$fileCount 个文件）',
            icon: Icons.cloud_upload_outlined,
            busy: submitting,
            onPressed: enabled ? onSubmit : null,
          ),
        ],
      ),
    );
  }
}

class _SyncFailure {
  const _SyncFailure({required this.name, required this.message});

  final String name;
  final String message;
}

class _SyncSubmissionResult {
  const _SyncSubmissionResult({
    required this.submitted,
    required this.failures,
  });

  final int submitted;
  final List<_SyncFailure> failures;
}
