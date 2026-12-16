import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/codex_models.dart';
import '../services/codex_client.dart';
import '../widgets/codex_spinner.dart';
import '../widgets/connection_sheet.dart';
import '../widgets/meta_sheets.dart';
import 'chat_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  final CodexClient client;

  const HomeScreen({super.key, required this.client});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _quickAskCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  bool _searchMode = false;
  String _searchQuery = '';
  final Set<String> _selectedHostIds = {}; // empty = all hosts
  String? _selectedProjectKey; // hostId::projectId
  String? _selectedTag;
  bool _onlyUnread = false;
  bool _onlyActive = false;
  bool _showHidden = false;
  bool _groupByProject = false;
  final Set<String> _collapsedSections = {};

  String? _newThreadHostId;
  String? _newThreadProjectPath;
  bool _creatingThread = false;
  CodexThread? _desktopSelectedThread;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _quickAskCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _openConnectionSheet() {
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.lightImpact();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ConnectionSheet(client: widget.client),
    );
  }

  void _openThread(CodexThread thread) {
    HapticFeedback.selectionClick();
    widget.client.markThreadRead(thread);
    if (MediaQuery.of(context).size.width >= 860) {
      setState(() => _desktopSelectedThread = thread);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(client: widget.client, thread: thread),
      ),
    );
  }

  void _openThreadActions(CodexThread thread) {
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.mediumImpact();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ThreadActionSheet(client: widget.client, thread: thread),
    );
  }

  void _openNewThreadForProject(HostProjectRef ref) {
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.lightImpact();
    final ctrl = TextEditingController();
    final hostLabel = widget.client.hostShortLabel(ref.hostId);
    final hostColor = widget.client.hostColor(ref.hostId);
    final projName =
        widget.client.getProjectMeta(ref.hostId, ref.project.id).alias ??
            ref.project.name;
    bool sending = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141417),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(18, 12, 18, 18 + bottomInset),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFF3A3A3C),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Icon(Icons.add_comment_outlined,
                        color: Colors.white, size: 19),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '在 $projName 新建对话',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    _microHostBadge(hostLabel, hostColor),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  minLines: 2,
                  maxLines: 5,
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                  decoration: InputDecoration(
                    hintText: '输入首条指令…',
                    hintStyle: const TextStyle(color: Color(0xFF71717A)),
                    filled: true,
                    fillColor: const Color(0xFF1C1C20),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: sending
                        ? null
                        : () async {
                            final text = ctrl.text.trim();
                            if (text.isEmpty) return;
                            setModalState(() => sending = true);
                            try {
                              final res = await widget.client.startThread(
                                ref.hostId,
                                ref.project.path,
                                text,
                              );
                              if (!ctx.mounted) return;
                              Navigator.pop(ctx);
                              final newId = res['threadId']?.toString();
                              if (newId != null && newId.isNotEmpty) {
                                _openThread(CodexThread(
                                  id: newId,
                                  hostId: ref.hostId,
                                  title: text.length > 60
                                      ? text.substring(0, 60)
                                      : text,
                                  preview: text,
                                  cwd: ref.project.path,
                                  projectId: ref.project.id,
                                  pinned: false,
                                  status: 'active',
                                  updatedAt:
                                      DateTime.now().millisecondsSinceEpoch ~/
                                          1000,
                                  createdAt:
                                      DateTime.now().millisecondsSinceEpoch ~/
                                          1000,
                                ));
                              }
                            } catch (e) {
                              if (ctx.mounted) {
                                setModalState(() => sending = false);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                        '创建失败: ${e.toString().replaceFirst("Exception: ", "")}'),
                                    backgroundColor: const Color(0xFF2A1417),
                                  ),
                                );
                              }
                            }
                          },
                    child: Text(
                      sending ? '正在创建…' : '创建并进入对话',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _openProjectActions(HostProjectRef ref) {
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.mediumImpact();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ProjectActionSheet(client: widget.client, projectRef: ref),
    );
  }

  Future<void> _startNewThread() async {
    final text = _quickAskCtrl.text.trim();
    if (text.isEmpty || _creatingThread) return;

    String? hostId = _newThreadHostId;
    if (hostId == null && _selectedHostIds.length == 1) {
      hostId = _selectedHostIds.first;
    }
    hostId ??= widget.client.defaultHostId;
    if (hostId == null) {
      _openConnectionSheet();
      return;
    }
    final hostProjects =
        widget.client.hosts[hostId]?.projects ?? widget.client.allProjects;
    final cwd = _newThreadProjectPath ??
        (hostProjects.isNotEmpty ? hostProjects.first.path : null);
    if (cwd == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('请先连接主机并选择项目'),
          backgroundColor: Color(0xFF262628),
        ),
      );
      return;
    }

    HapticFeedback.mediumImpact();
    setState(() => _creatingThread = true);
    try {
      final res = await widget.client.startThread(hostId, cwd, text);
      _quickAskCtrl.clear();
      if (!mounted) return;
      final newId = res['threadId']?.toString();
      setState(() => _creatingThread = false);
      if (newId != null && newId.isNotEmpty) {
        final tempThread = CodexThread(
          id: newId,
          hostId: hostId,
          title: text.length > 60 ? text.substring(0, 60) : text,
          preview: text,
          cwd: cwd,
          projectId: hostProjects
              .where((p) => p.path == cwd)
              .map((p) => p.id)
              .firstOrNull,
          pinned: false,
          status: 'active',
          updatedAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
          createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        );
        _openThread(tempThread);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _creatingThread = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text('创建会话失败: ${e.toString().replaceFirst("Exception: ", "")}'),
          backgroundColor: const Color(0xFF2A1417),
        ),
      );
    }
  }

  void _pickProjectForNewThread() {
    final refs = widget.client.allHostProjects;
    if (refs.isEmpty) return;
    HapticFeedback.lightImpact();
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141417),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFF3A3A3C),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 14, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '选择新会话项目与主机',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: refs.length,
                itemBuilder: (_, idx) {
                  final ref = refs[idx];
                  final p = ref.project;
                  final pMeta = widget.client.getProjectMeta(ref.hostId, p.id);
                  final hostColor = widget.client.hostColor(ref.hostId);
                  final hostLabel = widget.client.hostShortLabel(ref.hostId);
                  final selected = _newThreadHostId == ref.hostId &&
                      _newThreadProjectPath == p.path;
                  return ListTile(
                    leading: Icon(
                      Icons.folder_outlined,
                      color: selected ? Colors.white : const Color(0xFF8E8E93),
                      size: 20,
                    ),
                    title: Row(
                      children: [
                        Flexible(
                          child: Text(
                            pMeta.alias ?? p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: selected
                                  ? Colors.white
                                  : const Color(0xFFD4D4D8),
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _microHostBadge(hostLabel, hostColor),
                      ],
                    ),
                    subtitle: Text(
                      p.path,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Color(0xFF71717A), fontSize: 12),
                    ),
                    trailing: selected
                        ? const Icon(Icons.check_rounded,
                            color: Color(0xFFA5B4FC), size: 18)
                        : null,
                    onTap: () {
                      setState(() {
                        _newThreadHostId = ref.hostId;
                        _newThreadProjectPath = p.path;
                      });
                      Navigator.pop(context);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<CodexThread> _filteredThreads() {
    final c = widget.client;
    var list = c.allThreads.where((t) {
      if (t.isArchived) return false;
      final meta = c.getThreadMeta(t.hostId, t.id);
      if (_showHidden) {
        if (!meta.hidden) return false;
      } else {
        if (meta.hidden) return false;
      }
      if (_selectedHostIds.isNotEmpty && !_selectedHostIds.contains(t.hostId)) {
        return false;
      }
      if (_selectedProjectKey != null) {
        final key = '${t.hostId}::${t.projectId ?? ""}';
        if (key != _selectedProjectKey) return false;
      }
      if (_onlyActive && !t.isActive) return false;
      if (_onlyUnread && !c.isThreadUnread(t)) return false;
      if (_selectedTag != null && !meta.tags.contains(_selectedTag)) {
        return false;
      }
      return true;
    }).toList();

    if (_searchQuery.trim().isNotEmpty) {
      final q = _searchQuery.trim().toLowerCase();
      list = list.where((t) {
        final meta = c.getThreadMeta(t.hostId, t.id);
        final proj = c.findProjectForHost(t.hostId, t.projectId)?.name ?? '';
        final hostLabel = c.hostShortLabel(t.hostId);
        return t.title.toLowerCase().contains(q) ||
            t.preview.toLowerCase().contains(q) ||
            (meta.alias?.toLowerCase().contains(q) ?? false) ||
            (meta.note?.toLowerCase().contains(q) ?? false) ||
            meta.tags.any((tag) => tag.toLowerCase().contains(q)) ||
            proj.toLowerCase().contains(q) ||
            hostLabel.toLowerCase().contains(q) ||
            t.cwd.toLowerCase().contains(q);
      }).toList();
    }
    return list;
  }

  List<_ThreadSection> _buildSections(List<CodexThread> threads) {
    final c = widget.client;
    final sections = <_ThreadSection>[];

    bool isPinned(CodexThread t) =>
        c.getThreadMeta(t.hostId, t.id).pinned ?? t.pinned;

    final pinned = threads.where(isPinned).toList();
    final rest = threads.where((t) => !isPinned(t)).toList();

    if (pinned.isNotEmpty && !_groupByProject) {
      sections.add(_ThreadSection(
        key: 'pinned',
        title: '置顶',
        threads: pinned,
      ));
    }

    if (_groupByProject) {
      // Group by (hostId::projectId) so same-name projects on 126 & 168 stay cleanly separated!
      final allToGroup = [...pinned, ...rest];
      final byKey = <String, List<CodexThread>>{};
      for (final t in allToGroup) {
        final k = t.projectId != null
            ? '${t.hostId}::${t.projectId}'
            : '${t.hostId}::__none__';
        byKey.putIfAbsent(k, () => []).add(t);
      }
      for (final ref in c.allHostProjects) {
        final items = byKey.remove(ref.key);
        if (items != null && items.isNotEmpty) {
          final pMeta = c.getProjectMeta(ref.hostId, ref.project.id);
          sections.add(_ThreadSection(
            key: 'proj:${ref.key}',
            title: pMeta.alias ?? ref.project.name,
            subtitle: pMeta.note,
            hostId: ref.hostId,
            projectRef: ref,
            threads: items,
          ));
        }
      }
      for (final entry in byKey.entries) {
        if (entry.value.isEmpty) continue;
        final hid = entry.key.split('::').first;
        sections.add(_ThreadSection(
          key: 'proj:${entry.key}',
          title: '其他会话',
          hostId: hid,
          threads: entry.value,
        ));
      }
      return sections;
    }

    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final yesterdayStart = todayStart.subtract(const Duration(days: 1));
    final weekStart = todayStart.subtract(const Duration(days: 7));
    final monthStart = todayStart.subtract(const Duration(days: 30));

    final today = <CodexThread>[];
    final yesterday = <CodexThread>[];
    final week = <CodexThread>[];
    final month = <CodexThread>[];
    final earlier = <CodexThread>[];

    for (final t in rest) {
      final dt = t.updatedDateTime;
      if (!dt.isBefore(todayStart)) {
        today.add(t);
      } else if (!dt.isBefore(yesterdayStart)) {
        yesterday.add(t);
      } else if (!dt.isBefore(weekStart)) {
        week.add(t);
      } else if (!dt.isBefore(monthStart)) {
        month.add(t);
      } else {
        earlier.add(t);
      }
    }

    if (today.isNotEmpty) {
      sections.add(_ThreadSection(key: 'today', title: '今天', threads: today));
    }
    if (yesterday.isNotEmpty) {
      sections.add(
          _ThreadSection(key: 'yesterday', title: '昨天', threads: yesterday));
    }
    if (week.isNotEmpty) {
      sections.add(_ThreadSection(key: 'week', title: '过去 7 天', threads: week));
    }
    if (month.isNotEmpty) {
      sections
          .add(_ThreadSection(key: 'month', title: '过去 30 天', threads: month));
    }
    if (earlier.isNotEmpty) {
      sections
          .add(_ThreadSection(key: 'earlier', title: '更早', threads: earlier));
    }
    return sections;
  }

  String _formatTime(int unixTs) {
    if (unixTs <= 0) return '';
    final ms = unixTs > 1000000000000 ? unixTs : unixTs * 1000;
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    if (widget.client.exactTime) {
      String two(int n) => n.toString().padLeft(2, '0');
      return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
    }
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return '刚刚';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h';
    if (diff.inDays == 1) return '昨天';
    if (diff.inDays < 30) return '${diff.inDays}d';
    return '${dt.month}/${dt.day}';
  }

  Color _transportDotColor() {
    switch (widget.client.transport) {
      case ActiveTransport.direct:
        return const Color(0xFF34D399);
      case ActiveTransport.relay:
        return const Color(0xFF60A5FA);
      case ActiveTransport.connecting:
        return const Color(0xFFFBBF24);
      case ActiveTransport.disconnected:
        return const Color(0xFF636366);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.client,
      builder: (context, _) {
        final threads = _filteredThreads();
        final sections = _buildSections(threads);
        final activeThreads = widget.client.allThreads
            .where((t) =>
                t.isActive &&
                !t.isArchived &&
                !widget.client.getThreadMeta(t.hostId, t.id).hidden)
            .toList();

        final isDesktop = MediaQuery.of(context).size.width >= 860;
        final leftPane = Stack(
          children: [
            Column(
              children: [
                _buildHeader(),
                _buildFilterPills(),
                if (activeThreads.isNotEmpty && !_onlyActive && !_searchMode)
                  _buildLiveActiveBanner(activeThreads),
                if (_showHidden) _buildHiddenBanner(),
                Expanded(
                  child: RefreshIndicator(
                    color: const Color(0xFFA5B4FC),
                    backgroundColor: const Color(0xFF1C1C1E),
                    onRefresh: () => widget.client.reconnectNow(),
                    child: _buildThreadList(sections),
                  ),
                ),
              ],
            ),
            Positioned(
              left: 14,
              right: 14,
              bottom: 12,
              child: _buildFloatingAskBar(),
            ),
          ],
        );

        return Scaffold(
          key: _scaffoldKey,
          backgroundColor: Colors.black,
          drawer: _buildDrawer(),
          body: SafeArea(
            child: isDesktop
                ? Row(
                    children: [
                      SizedBox(width: 390, child: leftPane),
                      const VerticalDivider(
                          width: 1, thickness: 1, color: Color(0xFF1E1E24)),
                      Expanded(
                        child: _desktopSelectedThread != null
                            ? ChatScreen(
                                key: ValueKey(
                                    '${_desktopSelectedThread!.hostId}::${_desktopSelectedThread!.id}'),
                                client: widget.client,
                                thread: _desktopSelectedThread!,
                                embedded: true,
                              )
                            : const Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.hub_outlined,
                                        size: 42, color: Color(0xFF3F3F46)),
                                    SizedBox(height: 12),
                                    Text(
                                      'Codex Hub',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      '在左侧选择任意主机的对话开始协作',
                                      style: TextStyle(
                                        color: Color(0xFF71717A),
                                        fontSize: 13.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ],
                  )
                : leftPane,
          ),
        );
      },
    );
  }

  Widget _buildLiveActiveBanner(List<CodexThread> activeThreads) {
    final first = activeThreads.first;
    final hostLabel = widget.client.hostShortLabel(first.hostId);
    final hostColor = widget.client.hostColor(first.hostId);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
      child: GestureDetector(
        onTap: () => _openThread(first),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF13131A),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: const Color(0xFF312E81).withValues(alpha: 0.7),
                width: 0.8),
          ),
          child: Row(
            children: [
              const CodexArcSpinner(size: 14, strokeWidth: 1.8),
              const SizedBox(width: 9),
              _microHostBadge(hostLabel, hostColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  activeThreads.length == 1
                      ? first.title
                      : '${first.title} 等 ${activeThreads.length} 个任务运行中',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFE0E7FF),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const Icon(Icons.chevron_right_rounded,
                  size: 16, color: Color(0xFF818CF8)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHiddenBanner() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C20),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const Icon(Icons.visibility_off_outlined,
                size: 15, color: Color(0xFFA1A1AA)),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                '正在查看本地隐藏的对话（长按可恢复显示）',
                style: TextStyle(color: Color(0xFFA1A1AA), fontSize: 12),
              ),
            ),
            GestureDetector(
              onTap: () => setState(() => _showHidden = false),
              child: const Text(
                '退出',
                style: TextStyle(
                    color: Color(0xFFA5B4FC),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    if (_searchMode) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        child: Row(
          children: [
            Expanded(
              child: Container(
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFF1C1C1E),
                  borderRadius: BorderRadius.circular(22),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    const Icon(Icons.search_rounded,
                        color: Color(0xFF8E8E93), size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _searchCtrl,
                        focusNode: _searchFocus,
                        autofocus: true,
                        style:
                            const TextStyle(color: Colors.white, fontSize: 15),
                        decoration: const InputDecoration(
                          hintText: '搜索对话、备注、标签、项目或机器…',
                          hintStyle: TextStyle(color: Color(0xFF8E8E93)),
                          border: InputBorder.none,
                          isDense: true,
                        ),
                        onChanged: (v) => setState(() => _searchQuery = v),
                      ),
                    ),
                    if (_searchQuery.isNotEmpty)
                      GestureDetector(
                        onTap: () {
                          _searchCtrl.clear();
                          setState(() => _searchQuery = '');
                        },
                        child: const Icon(Icons.close_rounded,
                            color: Color(0xFF8E8E93), size: 18),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            GestureDetector(
              onTap: () {
                _searchCtrl.clear();
                setState(() {
                  _searchMode = false;
                  _searchQuery = '';
                });
              },
              child: const Text(
                '取消',
                style: TextStyle(color: Color(0xFFD4D4D8), fontSize: 15),
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Row(
        children: [
          GestureDetector(
            onTap: () {
              HapticFeedback.lightImpact();
              _scaffoldKey.currentState?.openDrawer();
            },
            child: Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(
                color: Color(0xFF1C1C1E),
                shape: BoxShape.circle,
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 18,
                      height: 2,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Container(
                      width: 12,
                      height: 2,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Spacer(),
          GestureDetector(
            onTap: _openConnectionSheet,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Codex',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.keyboard_arrow_down_rounded,
                      color: Color(0xFFA1A1AA), size: 18),
                ],
              ),
            ),
          ),
          const Spacer(),
          GestureDetector(
            onTap: () {
              HapticFeedback.lightImpact();
              setState(() => _searchMode = true);
            },
            child: Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(
                color: Color(0xFF1C1C1E),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.search_rounded,
                  color: Colors.white, size: 22),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterPills() {
    final c = widget.client;
    final hosts = c.hostList;
    final unreadCount = c.allThreads
        .where((t) => !t.isArchived && c.isThreadUnread(t))
        .length;
    final activeCount = c.allThreads
        .where((t) =>
            t.isActive &&
            !t.isArchived &&
            !c.getThreadMeta(t.hostId, t.id).hidden)
        .length;
    final userTags = c.allUserTags.toList()..sort();

    final isAllSelected = _selectedHostIds.isEmpty &&
        _selectedProjectKey == null &&
        _selectedTag == null &&
        !_onlyUnread &&
        !_onlyActive;

    HostProjectRef? activeProjRef;
    if (_selectedProjectKey != null) {
      activeProjRef = c.allHostProjects
          .where((r) => r.key == _selectedProjectKey)
          .firstOrNull;
    }

    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          _pill(
            selected: isAllSelected,
            onTap: () => setState(() {
              _selectedHostIds.clear();
              _selectedProjectKey = null;
              _selectedTag = null;
              _onlyUnread = false;
              _onlyActive = false;
            }),
            child: const Text('全部'),
          ),
          const SizedBox(width: 6),
          if (activeProjRef != null) ...[
            _pill(
              selected: true,
              accentColor: c.hostColor(activeProjRef.hostId),
              onTap: () => setState(() => _selectedProjectKey = null),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.folder_outlined,
                      size: 14, color: Colors.white),
                  const SizedBox(width: 5),
                  Text(c
                          .getProjectMeta(
                              activeProjRef.hostId, activeProjRef.project.id)
                          .alias ??
                      activeProjRef.project.name),
                  const SizedBox(width: 5),
                  _microHostBadge(c.hostShortLabel(activeProjRef.hostId),
                      c.hostColor(activeProjRef.hostId)),
                  const SizedBox(width: 4),
                  const Icon(Icons.close_rounded,
                      size: 14, color: Color(0xFFA1A1AA)),
                ],
              ),
            ),
            const SizedBox(width: 6),
          ],
          // Multi-select Host Pills (tap to toggle each machine in/out!)
          ...hosts.map((h) {
            final selected = _selectedHostIds.contains(h.id);
            final hostTransport = c.transportForHost(h.id);
            final rtt = c.rttForHost(h.id);
            final hColor = c.hostColor(h.id);
            final hShort = c.hostShortLabel(h.id);
            final modeTag = hostTransport == ActiveTransport.direct
                ? (rtt != null ? '直连 ${rtt}ms' : '直连')
                : hostTransport == ActiveTransport.relay
                    ? (rtt != null ? '中转 ${rtt}ms' : '中转')
                    : '离线';
            return Padding(
              padding: const EdgeInsets.only(right: 6),
              child: GestureDetector(
                onLongPress: _openConnectionSheet,
                child: _pill(
                  selected: selected,
                  accentColor: selected ? hColor : null,
                  onTap: () {
                    setState(() {
                      if (selected) {
                        _selectedHostIds.remove(h.id);
                      } else {
                        _selectedHostIds.add(h.id);
                      }
                    });
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: hostTransport != ActiveTransport.disconnected
                              ? hColor
                              : const Color(0xFF636366),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(hShort),
                      const SizedBox(width: 5),
                      Text(
                        modeTag,
                        style: TextStyle(
                          color: hostTransport == ActiveTransport.direct
                              ? const Color(0xFF34D399)
                              : hostTransport == ActiveTransport.relay
                                  ? const Color(0xFF60A5FA)
                                  : const Color(0xFF71717A),
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
          if (unreadCount > 0 || _onlyUnread) ...[
            _pill(
              selected: _onlyUnread,
              accentColor: const Color(0xFF818CF8),
              onTap: () => setState(() => _onlyUnread = !_onlyUnread),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: Color(0xFF818CF8),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text('未读 $unreadCount'),
                ],
              ),
            ),
            const SizedBox(width: 6),
          ],
          _pill(
            selected: _onlyActive,
            onTap: () => setState(() => _onlyActive = !_onlyActive),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (activeCount > 0) ...[
                  const CodexArcSpinner(size: 13, strokeWidth: 1.7),
                  const SizedBox(width: 6),
                ],
                Text(activeCount > 0 ? '进行中 $activeCount' : '进行中'),
              ],
            ),
          ),
          const SizedBox(width: 6),
          _pill(
            selected: _groupByProject,
            onTap: () => setState(() => _groupByProject = !_groupByProject),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _groupByProject
                      ? Icons.folder_rounded
                      : Icons.folder_outlined,
                  size: 14,
                  color: _groupByProject
                      ? Colors.white
                      : const Color(0xFFA1A1AA),
                ),
                const SizedBox(width: 5),
                const Text('按项目'),
              ],
            ),
          ),
          ...userTags.map((tag) {
            final sel = _selectedTag == tag;
            return Padding(
              padding: const EdgeInsets.only(left: 6),
              child: _pill(
                selected: sel,
                accentColor: const Color(0xFFA5B4FC),
                onTap: () =>
                    setState(() => _selectedTag = sel ? null : tag),
                child: Text('#$tag'),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _pill({
    required bool selected,
    Color? accentColor,
    required VoidCallback onTap,
    required Widget child,
  }) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF28282D) : const Color(0xFF141417),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected
                ? (accentColor ?? const Color(0xFF52525B)).withValues(alpha: 0.7)
                : const Color(0xFF222227),
            width: 0.9,
          ),
        ),
        alignment: Alignment.center,
        child: DefaultTextStyle(
          style: TextStyle(
            color: selected ? Colors.white : const Color(0xFFD4D4D8),
            fontSize: 13.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _buildThreadList(List<_ThreadSection> sections) {
    if (!widget.client.initialized) {
      return const Center(child: CodexArcSpinner(size: 26, strokeWidth: 2.4));
    }

    if (sections.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 120),
          Center(
            child: Column(
              children: [
                if (widget.client.transport == ActiveTransport.connecting)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 14),
                    child: CodexArcSpinner(size: 24, strokeWidth: 2.2),
                  ),
                Text(
                  widget.client.transport == ActiveTransport.connecting
                      ? '正在连接主机…'
                      : (_searchQuery.isNotEmpty
                          ? '没有匹配的对话'
                          : '当前筛选下暂无对话'),
                  style: const TextStyle(
                    color: Color(0xFF8E8E93),
                    fontSize: 14.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return ListView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics()),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 98),
      itemCount: sections.length,
      itemBuilder: (context, idx) {
        final section = sections[idx];
        final collapsed = _collapsedSections.contains(section.key);
        final unreadInSection = section.threads
            .where((t) => widget.client.isThreadUnread(t))
            .length;
        final activeInSection =
            section.threads.where((t) => t.isActive).length;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() {
                  if (collapsed) {
                    _collapsedSections.remove(section.key);
                  } else {
                    _collapsedSections.add(section.key);
                  }
                });
              },
              onLongPress: section.projectRef != null
                  ? () => _openProjectActions(section.projectRef!)
                  : null,
              child: Padding(
                padding: EdgeInsets.fromLTRB(2, idx == 0 ? 10 : 20, 2, 6),
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        section.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (section.hostId != null) ...[
                      const SizedBox(width: 7),
                      _microHostBadge(
                        widget.client.hostShortLabel(section.hostId!),
                        widget.client.hostColor(section.hostId!),
                      ),
                    ],
                    if (unreadInSection > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: const Color(0xFF312E81),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          '$unreadInSection',
                          style: const TextStyle(
                            color: Color(0xFFC7D2FE),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    if (activeInSection > 0) ...[
                      const SizedBox(width: 7),
                      const CodexArcSpinner(size: 13, strokeWidth: 1.7),
                    ],
                    const SizedBox(width: 4),
                    AnimatedRotation(
                      turns: collapsed ? -0.25 : 0,
                      duration: const Duration(milliseconds: 160),
                      child: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: Color(0xFFA1A1AA),
                        size: 18,
                      ),
                    ),
                    const Spacer(),
                    if (section.projectRef != null)
                      GestureDetector(
                        onTap: () =>
                            _openNewThreadForProject(section.projectRef!),
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: const Color(0xFF1C1C20),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.add_rounded,
                              color: Color(0xFFD4D4D8), size: 17),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (section.subtitle != null &&
                section.subtitle!.isNotEmpty &&
                !collapsed)
              Padding(
                padding: const EdgeInsets.only(left: 2, bottom: 4),
                child: Text(
                  section.subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Color(0xFF71717A), fontSize: 11.5),
                ),
              ),
            if (!collapsed) ...section.threads.map((t) => _buildThreadRow(t)),
          ],
        );
      },
    );
  }

  Widget _buildThreadRow(CodexThread thread) {
    final c = widget.client;
    final meta = c.getThreadMeta(thread.hostId, thread.id);
    final isUnread = c.isThreadUnread(thread);
    final isPinned = meta.pinned ?? thread.pinned;
    final rawTitle = meta.alias ?? thread.title;
    final displayTitle =
        isPinned && !rawTitle.startsWith('★') ? '★ $rawTitle' : rawTitle;
    final proj = c.findProjectForHost(thread.hostId, thread.projectId);
    final projName = proj != null
        ? (c.getProjectMeta(thread.hostId, proj.id).alias ?? proj.name)
        : null;
    final hostLabel = c.hostShortLabel(thread.hostId);
    final hostColor = c.hostColor(thread.hostId);
    final relTime = _formatTime(thread.updatedAt);

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      splashColor: const Color(0x18FFFFFF),
      highlightColor: const Color(0x12FFFFFF),
      onTap: () => _openThread(thread),
      onLongPress: () => _openThreadActions(thread),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Unread dot slot
            Padding(
              padding: const EdgeInsets.only(top: 8, right: 8),
              child: Container(
                width: 6.5,
                height: 6.5,
                decoration: BoxDecoration(
                  color: isUnread
                      ? const Color(0xFF818CF8)
                      : Colors.transparent,
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isUnread ? Colors.white : const Color(0xFFE4E4E7),
                      fontSize: 16,
                      fontWeight:
                          isUnread ? FontWeight.w600 : FontWeight.w400,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Container(
                        width: 5.5,
                        height: 5.5,
                        decoration: BoxDecoration(
                          color: hostColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          projName != null
                              ? '$projName · $hostLabel'
                              : hostLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF71717A),
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                      if (meta.tags.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        ...meta.tags.take(2).map((tag) => Container(
                              margin: const EdgeInsets.only(right: 4),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5.5, vertical: 1),
                              decoration: BoxDecoration(
                                color: const Color(0xFF232234),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                '#$tag',
                                style: const TextStyle(
                                  color: Color(0xFFA5B4FC),
                                  fontSize: 10.5,
                                ),
                              ),
                            )),
                      ],
                      if (c.exactTime && relTime.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            c.setExactTime(false);
                          },
                          child: Text(
                            relTime,
                            style: const TextStyle(
                              color: Color(0xFF636366),
                              fontSize: 10.5,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (meta.note != null && meta.note!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      meta.note!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF9CA3AF),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (thread.isActive || !c.exactTime) ...[
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: thread.isActive
                    ? const CodexArcSpinner(size: 18, strokeWidth: 2.0)
                    : GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          c.setExactTime(true);
                        },
                        child: Text(
                          relTime,
                          style: const TextStyle(
                            color: Color(0xFF636366),
                            fontSize: 11.5,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFloatingAskBar() {
    final hasText = _quickAskCtrl.text.trim().isNotEmpty;
    final refs = widget.client.allHostProjects;
    final selectedRef = refs
        .where((r) =>
            r.hostId == _newThreadHostId &&
            r.project.path == _newThreadProjectPath)
        .firstOrNull;

    final hint = selectedRef != null
        ? '在 ${selectedRef.project.name} (${widget.client.hostShortLabel(selectedRef.hostId)}) 问问 Codex'
        : '问问 Codex';

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xEB1C1C1E),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0xFF323236), width: 0.9),
        boxShadow: const [
          BoxShadow(
            color: Color(0x99000000),
            blurRadius: 20,
            offset: Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(6, 4, 8, 4),
      child: Row(
        children: [
          GestureDetector(
            onTap: _pickProjectForNewThread,
            child: Container(
              width: 38,
              height: 38,
              decoration: const BoxDecoration(shape: BoxShape.circle),
              child: const Icon(Icons.add_rounded,
                  color: Colors.white, size: 24),
            ),
          ),
          Expanded(
            child: TextField(
              controller: _quickAskCtrl,
              style: const TextStyle(color: Colors.white, fontSize: 15.5),
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _startNewThread(),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: const TextStyle(
                  color: Color(0xFFA1A1AA),
                  fontSize: 15.5,
                ),
                border: InputBorder.none,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              ),
            ),
          ),
          if (hasText)
            GestureDetector(
              onTap: _creatingThread ? null : _startNewThread,
              child: Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: _creatingThread
                    ? const Padding(
                        padding: EdgeInsets.all(9),
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.black,
                        ),
                      )
                    : const Icon(Icons.arrow_upward_rounded,
                        color: Colors.black, size: 20),
              ),
            )
          else
            GestureDetector(
              onTap: _openConnectionSheet,
              child: Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                child: Icon(
                  widget.client.transport == ActiveTransport.direct
                      ? Icons.bolt_rounded
                      : Icons.cloud_outlined,
                  color: _transportDotColor(),
                  size: 21,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDrawer() {
    final c = widget.client;
    final refs = c.allHostProjects;
    final hiddenCount = c.threadMeta.values.where((m) => m.hidden).length;

    return Drawer(
      backgroundColor: const Color(0xFF0E0E10),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
              child: Row(
                children: [
                  const Text(
                    'Codex 项目',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${refs.length}',
                    style: const TextStyle(
                      color: Color(0xFF8E8E93),
                      fontSize: 13,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: '全部标为已读',
                    icon: const Icon(Icons.done_all_rounded,
                        color: Color(0xFFA1A1AA), size: 20),
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      c.markAllRead();
                      Navigator.pop(context);
                    },
                  ),
                ],
              ),
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.chat_bubble_outline_rounded,
                  color: Colors.white, size: 19),
              title: const Text('全部对话',
                  style: TextStyle(color: Colors.white, fontSize: 14.5)),
              selected: _selectedProjectKey == null && !_showHidden,
              selectedTileColor: const Color(0xFF1C1C1E),
              onTap: () {
                setState(() {
                  _selectedProjectKey = null;
                  _showHidden = false;
                });
                Navigator.pop(context);
              },
            ),
            const Divider(color: Color(0xFF222226), height: 1),
            Expanded(
              child: ListView.builder(
                itemCount: refs.length,
                itemBuilder: (_, idx) {
                  final ref = refs[idx];
                  final p = ref.project;
                  final pMeta = c.getProjectMeta(ref.hostId, p.id);
                  final selected = _selectedProjectKey == ref.key;
                  final hostColor = c.hostColor(ref.hostId);
                  final hostLabel = c.hostShortLabel(ref.hostId);
                  final isPinned = pMeta.pinned ?? p.pinned;
                  final unreadCnt = (c.hosts[ref.hostId]?.threads.values ?? const [])
                      .where((t) =>
                          t.projectId == p.id &&
                          !t.isArchived &&
                          c.isThreadUnread(t))
                      .length;

                  return ListTile(
                    dense: true,
                    leading: Icon(
                      isPinned
                          ? Icons.push_pin_rounded
                          : Icons.folder_outlined,
                      color: selected
                          ? const Color(0xFFA5B4FC)
                          : const Color(0xFF8E8E93),
                      size: 18,
                    ),
                    title: Row(
                      children: [
                        Flexible(
                          child: Text(
                            pMeta.alias ?? p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: selected
                                  ? Colors.white
                                  : const Color(0xFFD4D4D8),
                              fontSize: 14,
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        _microHostBadge(hostLabel, hostColor),
                      ],
                    ),
                    subtitle: pMeta.note != null && pMeta.note!.isNotEmpty
                        ? Text(
                            pMeta.note!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Color(0xFF71717A), fontSize: 11.5),
                          )
                        : null,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (unreadCnt > 0) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF312E81),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              '$unreadCnt',
                              style: const TextStyle(
                                color: Color(0xFFC7D2FE),
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        GestureDetector(
                          onTap: () {
                            Navigator.pop(context);
                            _openNewThreadForProject(ref);
                          },
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: const Color(0xFF1E1E24),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(Icons.add_rounded,
                                color: Color(0xFFD4D4D8), size: 17),
                          ),
                        ),
                      ],
                    ),
                    selected: selected,
                    selectedTileColor: const Color(0xFF1C1C1E),
                    onTap: () {
                      setState(() {
                        _selectedProjectKey = ref.key;
                        _showHidden = false;
                        _newThreadHostId = ref.hostId;
                        _newThreadProjectPath = p.path;
                      });
                      Navigator.pop(context);
                    },
                    onLongPress: () {
                      Navigator.pop(context);
                      _openProjectActions(ref);
                    },
                  );
                },
              ),
            ),
            const Divider(color: Color(0xFF222226), height: 1),
            if (hiddenCount > 0)
              ListTile(
                dense: true,
                leading: const Icon(Icons.visibility_off_outlined,
                    color: Color(0xFF8E8E93), size: 18),
                title: Text(
                  '已隐藏对话 ($hiddenCount)',
                  style: const TextStyle(
                      color: Color(0xFFA1A1AA), fontSize: 13.5),
                ),
                onTap: () {
                  setState(() => _showHidden = !_showHidden);
                  Navigator.pop(context);
                },
              ),
            ListTile(
              leading: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: _transportDotColor(),
                  shape: BoxShape.circle,
                ),
              ),
              title: Text(
                '${c.hostList.where((h) => h.online).length}/${c.hostList.length} 台主机在线',
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
              subtitle: Text(
                '模式: ${c.mode.label}${c.rttMs != null ? " · ${c.rttMs}ms" : ""}',
                style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 12),
              ),
              trailing: IconButton(
                icon: const Icon(Icons.settings_outlined,
                    color: Color(0xFFA1A1AA), size: 20),
                onPressed: () {
                  Navigator.pop(context);
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => SettingsScreen(client: c),
                    ),
                  );
                },
              ),
              onTap: () {
                Navigator.pop(context);
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => SettingsScreen(client: c),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

Widget _microHostBadge(String label, Color color) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: color.withValues(alpha: 0.35), width: 0.6),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: color,
        fontSize: 10,
        fontWeight: FontWeight.w600,
        height: 1.1,
      ),
    ),
  );
}

class _ThreadSection {
  final String key;
  final String title;
  final String? subtitle;
  final String? hostId;
  final HostProjectRef? projectRef;
  final List<CodexThread> threads;

  _ThreadSection({
    required this.key,
    required this.title,
    this.subtitle,
    this.hostId,
    this.projectRef,
    required this.threads,
  });
}
