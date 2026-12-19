import 'package:flutter/material.dart';

import '../../services/tools_api.dart';
import '../../theme/flush_theme.dart';
import '../../widgets/tool_controls.dart';

class BiliArchivePicker extends StatefulWidget {
  const BiliArchivePicker({super.key, required this.api, required this.uid});

  final BaoLiveToolsApi api;
  final int uid;

  @override
  State<BiliArchivePicker> createState() => _BiliArchivePickerState();
}

class _BiliArchivePickerState extends State<BiliArchivePicker> {
  final _keyword = TextEditingController();
  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;
  String? _error;
  int _page = 1;
  int _pageCount = 1;
  int _requestId = 0;
  int? _selectedAid;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _keyword.dispose();
    super.dispose();
  }

  Future<void> _load({int? page}) async {
    final requestId = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
      if (page != null) _page = page;
    });
    try {
      final data = await widget.api.getBiliArchives(
        uid: widget.uid,
        page: _page,
        keyword: _keyword.text.trim(),
      );
      if (!mounted || requestId != _requestId) return;
      final rawItems = data['arc_audits'];
      final pageInfo = data['page'];
      final count = pageInfo is Map
          ? (pageInfo['count'] as num?)?.toInt() ?? 0
          : 0;
      final size = pageInfo is Map
          ? (pageInfo['ps'] as num?)?.toInt() ?? 20
          : 20;
      setState(() {
        _items = rawItems is List
            ? rawItems
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList()
            : const [];
        _pageCount = count <= 0 ? 1 : (count / size).ceil();
        _selectedAid = null;
      });
    } catch (e) {
      if (mounted && requestId == _requestId) {
        setState(() => _error = toolErrorMessage(e));
      }
    } finally {
      if (mounted && requestId == _requestId) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ToolPageScaffold(
      title: '选择已有 B 站稿件',
      subtitle: 'UID ${widget.uid} · 续传只增加分P，不修改原稿件信息',
      scrollable: false,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: TextField(
              controller: _keyword,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _load(page: 1),
              decoration: InputDecoration(
                hintText: '搜索稿件标题',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  tooltip: '搜索',
                  onPressed: _loading ? null : () => _load(page: 1),
                  icon: const Icon(Icons.arrow_forward),
                ),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          if (_loading && _items.isNotEmpty) const LinearProgressIndicator(),
          Expanded(child: _buildList()),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: Row(
              children: [
                IconButton.filledTonal(
                  tooltip: '上一页',
                  onPressed: !_loading && _page > 1
                      ? () => _load(page: _page - 1)
                      : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    '第 $_page / $_pageCount 页',
                    textAlign: TextAlign.center,
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: '下一页',
                  onPressed: !_loading && _page < _pageCount
                      ? () => _load(page: _page + 1)
                      : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ),
        ],
      ),
      bottom: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: ToolPrimaryButton(
          label: _selectedAid == null ? '请先选择稿件' : '使用 AV$_selectedAid 续传',
          icon: Icons.playlist_add,
          onPressed: _selectedAid == null
              ? null
              : () => Navigator.pop(context, _selectedAid),
        ),
      ),
    );
  }

  Widget _buildList() {
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          ToolMessage(message: _error!, error: true, onRetry: () => _load()),
        ],
      );
    }
    if (_items.isEmpty) {
      return LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: SizedBox(
            height: constraints.maxHeight,
            child: ToolEmpty(
              message: '没有找到相关稿件',
              action: OutlinedButton(
                onPressed: () => _load(page: 1),
                child: const Text('重新加载'),
              ),
            ),
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _load(),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        itemCount: _items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final item = _items[index];
          final rawArchive = item['Archive'] ?? item['archive'];
          final archive = rawArchive is Map ? rawArchive : item;
          final stat = item['stat'];
          final aid =
              (archive['aid'] as num?)?.toInt() ??
              (stat is Map ? (stat['aid'] as num?)?.toInt() : null);
          final title = (archive['title'] ?? '未命名稿件').toString();
          final cover = (archive['cover'] ?? '').toString();
          final bvid = (archive['bvid'] ?? '').toString();
          final state = (archive['state_desc'] ?? item['state_desc'] ?? '')
              .toString();
          final selected = aid != null && aid == _selectedAid;
          final t = BaoTokens.of(context);
          return Material(
            color: selected ? t.navActive.withValues(alpha: .06) : t.canvas,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: selected ? t.navActive : t.line),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: aid == null
                  ? null
                  : () => setState(() => _selectedAid = aid),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: SizedBox(
                        width: 112,
                        height: 70,
                        child: cover.startsWith('http')
                            ? Image.network(
                                cover,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) =>
                                    const _CoverPlaceholder(),
                              )
                            : const _CoverPlaceholder(),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            [
                              if (aid != null) 'AV$aid',
                              if (bvid.isNotEmpty) bvid,
                              if (state.isNotEmpty) state,
                            ].join(' · '),
                            maxLines: 2,
                            style: TextStyle(fontSize: 12, color: t.ink3),
                          ),
                        ],
                      ),
                    ),
                    if (selected)
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Icon(Icons.check_circle, color: t.navActive),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CoverPlaceholder extends StatelessWidget {
  const _CoverPlaceholder();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: BaoTokens.of(context).rowHover,
      child: const Center(child: Icon(Icons.video_library_outlined)),
    );
  }
}
