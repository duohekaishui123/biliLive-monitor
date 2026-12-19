import 'package:flutter/material.dart';

import '../services/baolive_controller.dart';
import '../services/tools_api.dart';
import '../theme/flush_theme.dart';
import '../widgets/bare_icons.dart';
import 'tools/ai_tools_screen.dart';
import 'tools/bili_upload_screen.dart';
import 'tools/danmu_convert_screen.dart';
import 'tools/diagnostics_screen.dart';
import 'tools/file_browser_screen.dart';
import 'tools/file_sync_screen.dart';
import 'tools/flv_repair_screen.dart';
import 'tools/presets_screen.dart';
import 'tools/server_settings_screen.dart';
import 'tools/transcode_screen.dart';
import 'tools/video_cut_screen.dart';
import 'tools/video_download_screen.dart';
import 'tools/video_merge_screen.dart';
import 'tools/virtual_record_screen.dart';

typedef ToolPageBuilder =
    Widget Function(BaoLiveToolsApi api, VoidCallback onOpenQueue);

class _ToolDefinition {
  const _ToolDefinition({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.group,
    required this.builder,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final String group;
  final ToolPageBuilder builder;
}

class ToolsScreen extends StatefulWidget {
  const ToolsScreen({super.key, required this.controller});

  final BaoLiveController controller;

  @override
  State<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends State<ToolsScreen>
    with AutomaticKeepAliveClientMixin {
  final _search = TextEditingController();
  late final BaoLiveToolsApi _api = BaoLiveToolsApi(widget.controller.api);

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _openQueue() {
    Navigator.of(context).pop();
    widget.controller.setTab(2);
  }

  List<_ToolDefinition> get _definitions {
    final t = BaoTokens.of(context);
    return [
      _ToolDefinition(
        title: 'B站上传',
        subtitle: '视频上传、分P、封面与投稿预设',
        icon: Icons.cloud_upload_outlined,
        color: t.pink,
        group: '常用工具',
        builder: (api, onOpenQueue) => BiliUploadScreen(
          api: api,
          accounts: widget.controller.biliUsers,
          onOpenQueue: onOpenQueue,
        ),
      ),
      _ToolDefinition(
        title: '转码',
        subtitle: '转封装、压制烧录、弹幕字幕与高能进度条',
        icon: Icons.movie_filter_outlined,
        color: t.violet,
        group: '常用工具',
        builder: (api, onOpenQueue) =>
            TranscodeScreen(api: api, onOpenQueue: onOpenQueue),
      ),
      _ToolDefinition(
        title: '视频下载',
        subtitle: 'B站、斗鱼、虎牙、抖音、快手',
        icon: Icons.download_outlined,
        color: t.blue,
        group: '常用工具',
        builder: (api, onOpenQueue) =>
            VideoDownloadScreen(api: api, onOpenQueue: onOpenQueue),
      ),
      _ToolDefinition(
        title: '视频切片',
        subtitle: '预览、批量片段、ASS 与 SRT 导出',
        icon: Icons.content_cut_outlined,
        color: t.orange,
        group: '常用工具',
        builder: (api, onOpenQueue) =>
            VideoCutScreen(api: api, onOpenQueue: onOpenQueue),
      ),
      _ToolDefinition(
        title: '弹幕转换',
        subtitle: 'XML 批量转 ASS，使用弹幕样式预设',
        icon: Icons.subtitles_outlined,
        color: t.emerald,
        group: '视频处理',
        builder: (api, onOpenQueue) =>
            DanmuConvertScreen(api: api, onOpenQueue: onOpenQueue),
      ),
      _ToolDefinition(
        title: '视频合并',
        subtitle: '文件排序、兼容性检查及对应 XML 合并',
        icon: Icons.merge_type_outlined,
        color: t.blue,
        group: '视频处理',
        builder: (api, onOpenQueue) =>
            VideoMergeScreen(api: api, onOpenQueue: onOpenQueue),
      ),
      _ToolDefinition(
        title: '视频修复',
        subtitle: 'BililiveRecorder 或 Mesio 修复引擎',
        icon: Icons.build_outlined,
        color: t.amber,
        group: '视频处理',
        builder: (api, onOpenQueue) =>
            FlvRepairScreen(api: api, onOpenQueue: onOpenQueue),
      ),
      _ToolDefinition(
        title: '文件同步',
        subtitle: '百度网盘、阿里云盘、alist、123网盘、夸克网盘',
        icon: Icons.sync_outlined,
        color: t.emerald,
        group: '下载与文件',
        builder: (api, onOpenQueue) =>
            FileSyncScreen(api: api, onOpenQueue: onOpenQueue),
      ),
      _ToolDefinition(
        title: '文件浏览器',
        subtitle: '浏览录制目录、筛选、下载到手机与删除',
        icon: Icons.folder_open_outlined,
        color: t.amber,
        group: '下载与文件',
        builder: (api, _) => FileBrowserScreen(api: api),
      ),
      _ToolDefinition(
        title: '数据看板',
        subtitle: '直播记录、弹幕预览、媒体信息与日志导出',
        icon: Icons.insights_outlined,
        color: t.blue,
        group: '创作与管理',
        builder: (api, _) => DiagnosticsScreen(api: api),
      ),
      _ToolDefinition(
        title: 'AI 与字幕',
        subtitle: '听歌识别、AI 字幕、Ollama SRT 翻译',
        icon: Icons.auto_awesome_outlined,
        color: t.violet,
        group: '创作与管理',
        builder: (api, _) => AiToolsScreen(api: api),
      ),
      _ToolDefinition(
        title: '预设管理',
        subtitle: '弹幕、FFmpeg、B站投稿与字幕样式预设',
        icon: Icons.tune_outlined,
        color: t.orange,
        group: '创作与管理',
        builder: (api, _) => PresetsScreen(api: api),
      ),
      _ToolDefinition(
        title: '虚拟录制',
        subtitle: '文件夹监听、动态匹配、起始时间与规则验证',
        icon: Icons.folder_copy_outlined,
        color: t.emerald,
        group: '创作与管理',
        builder: (api, _) => VirtualRecordScreen(api: api),
      ),
      _ToolDefinition(
        title: '设置',
        subtitle: '与电脑端设置逐页对应：基本、Webhook、录制、视频订阅等',
        icon: Icons.settings_outlined,
        color: t.navActive,
        group: '创作与管理',
        builder: (api, _) => ServerSettingsScreen(api: api),
      ),
    ];
  }

  Future<void> _open(_ToolDefinition definition) async {
    _search.clear();
    FocusScope.of(context).unfocus();
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => definition.builder(_api, _openQueue)),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final t = BaoTokens.of(context);
    final query = _search.text.trim().toLowerCase();
    final definitions = _definitions;
    final filtered = definitions
        .where(
          (e) =>
              query.isEmpty ||
              e.title.toLowerCase().contains(query) ||
              e.subtitle.toLowerCase().contains(query),
        )
        .toList();
    final quick = definitions.where((e) => e.group == '常用工具').toList();
    final groups = ['视频处理', '下载与文件', '创作与管理'];

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '工具箱',
                                style: TextStyle(
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800,
                                  color: t.ink1,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                'biliLive-tools 移动工作台',
                                style: TextStyle(fontSize: 13, color: t.ink3),
                              ),
                            ],
                          ),
                        ),
                        IconButton.filledTonal(
                          tooltip: '任务队列',
                          onPressed: () => widget.controller.setTab(2),
                          icon: const BareDuotoneIcon(
                            BareIconKind.tabQueue,
                            size: 23,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _ServerStatusCard(controller: widget.controller),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: '搜索工具与功能',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: query.isEmpty
                            ? null
                            : IconButton(
                                onPressed: () =>
                                    setState(() => _search.clear()),
                                icon: const Icon(Icons.close),
                              ),
                        filled: true,
                        fillColor: t.rowHover,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: t.line),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: t.line),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (query.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                sliver: filtered.isEmpty
                    ? const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 60),
                          child: Center(child: Text('没有匹配的工具')),
                        ),
                      )
                    : SliverList.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) =>
                            _toolListTile(filtered[index]),
                      ),
              )
            else ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
                  // 固定 86 高度：不同机型字数换行不会再撑破卡片。
                  child: GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: quick.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          mainAxisExtent: 86,
                        ),
                    itemBuilder: (context, index) => _quickTile(quick[index]),
                  ),
                ),
              ),
              for (final group in groups)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8, top: 6),
                          child: Row(
                            children: [
                              Container(
                                width: 3,
                                height: 13,
                                margin: const EdgeInsets.only(right: 7),
                                decoration: BoxDecoration(
                                  color: _groupAccent(group, t),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              Text(
                                group,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: t.ink1,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: _groupAccent(
                                    group,
                                    t,
                                  ).withValues(alpha: .10),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '${definitions.where((e) => e.group == group).length}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: _groupAccent(group, t),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Container(height: 1, color: t.line),
                              ),
                            ],
                          ),
                        ),
                        for (final definition in definitions.where(
                          (e) => e.group == group,
                        ))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _toolListTile(definition),
                          ),
                      ],
                    ),
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => widget.controller.setTab(1),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 50),
                        ),
                        icon: const Icon(Icons.fiber_manual_record_outlined),
                        label: const Text('进入直播录制管理'),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '媒体处理、上传和同步均由已连接的服务端执行。安卓端负责预览、配置和任务管理，不消耗本机 FFmpeg 资源。',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.55,
                          color: t.ink3,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 分组标题左侧的色条与计数底色，四组各用一个语义色，避免整页灰成一片。
  Color _groupAccent(String group, BaoTokens t) {
    switch (group) {
      case '常用工具':
        return t.navActive;
      case '视频处理':
        return t.violet;
      case '下载与文件':
        return t.emerald;
      case '创作与管理':
        return t.orange;
      default:
        return t.blue;
    }
  }

  Widget _quickTile(_ToolDefinition definition) {
    final t = BaoTokens.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: definition.color.withValues(alpha: .06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: definition.color.withValues(alpha: .12)),
        boxShadow: t.cardShadows,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _open(definition),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: definition.color.withValues(alpha: .12),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Icon(
                        definition.icon,
                        color: definition.color,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        definition.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: t.ink1,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                Text(
                  definition.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: t.ink3),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _toolListTile(_ToolDefinition definition) {
    final t = BaoTokens.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: t.canvas,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.line),
        boxShadow: t.cardShadows,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _open(definition),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: definition.color.withValues(alpha: .08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    definition.icon,
                    color: definition.color,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        definition.title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: t.ink1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        definition.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.35,
                          color: t.ink3,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: definition.color.withValues(alpha: .10),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    color: definition.color,
                    size: 17,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 工具箱顶部状态卡：服务端地址 / 版本 / 延迟 + 录制、队列、房间三个实时数字。
/// 数据全部取自本地控制器缓存，不发任何请求。
class _ServerStatusCard extends StatelessWidget {
  const _ServerStatusCard({required this.controller});

  final BaoLiveController controller;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final host = controller.serverHost.replaceAll(RegExp(r'^https?://'), '');
    final online = host.isNotEmpty;
    final accent = online ? t.emerald : t.ink3;
    final version = controller.serverVersion;

    Widget stat(String label, int value, Color color) {
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$value',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: color,
                height: 1.1,
              ),
            ),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(fontSize: 11, color: t.ink3)),
          ],
        ),
      );
    }

    Widget divider() => Container(
      width: 1,
      height: 24,
      margin: const EdgeInsets.symmetric(horizontal: 10),
      color: t.line,
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: .22)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: t.isDark ? .16 : .10),
            t.violet.withValues(alpha: t.isDark ? .06 : .04),
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                online ? '服务端已连接' : '未连接服务端',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: t.ink1,
                ),
              ),
              const SizedBox(width: 8),
              if (version.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: t.ink3.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'v$version',
                    style: TextStyle(fontSize: 10, color: t.ink2),
                  ),
                ),
              const Spacer(),
              if (online && controller.latencyMs > 0)
                Text(
                  '${controller.latencyMs} ms',
                  style: TextStyle(fontSize: 11, color: t.ink3),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            online ? host : '在「我的 → 服务器」里填写电脑端地址',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: t.ink3),
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              stat('录制中', controller.recordingCount, t.red),
              divider(),
              stat('队列活动', controller.activeQueueCount, t.blue),
              divider(),
              stat('房间', controller.recorders.length, t.ink1),
            ],
          ),
        ],
      ),
    );
  }
}
