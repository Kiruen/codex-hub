import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/codex_client.dart';

class MentionItem {
  final String kind; // thread, file, skill, project
  final String hostId;
  final String id;
  final String title;
  final String subtitle;
  final String? path;

  const MentionItem({
    required this.kind,
    required this.hostId,
    required this.id,
    required this.title,
    required this.subtitle,
    this.path,
  });

  String get uniqueKey => '$kind::$hostId::$id';
}

class MentionPickerSheet extends StatefulWidget {
  final CodexClient client;
  final String currentHostId;
  final String currentCwd;
  final String? currentThreadId;
  final ValueChanged<MentionItem> onSelect;

  const MentionPickerSheet({
    super.key,
    required this.client,
    required this.currentHostId,
    required this.currentCwd,
    this.currentThreadId,
    required this.onSelect,
  });

  @override
  State<MentionPickerSheet> createState() => _MentionPickerSheetState();
}

class _MentionPickerSheetState extends State<MentionPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _tab = 'all'; // all, thread, file, skill, project
  String _query = '';
  bool _loadingRemote = true;
  List<MentionItem> _remoteFiles = [];
  List<MentionItem> _remoteSkills = [];

  @override
  void initState() {
    super.initState();
    _loadCatalog();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    try {
      final res = await widget.client.fetchMentionCatalog(
        widget.currentHostId,
        widget.currentCwd,
      );
      if (!mounted) return;
      final files = ((res['files'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => MentionItem(
                kind: 'file',
                hostId: widget.currentHostId,
                id: (e['path'] ?? '').toString(),
                title: (e['name'] ?? '').toString(),
                subtitle: (e['relPath'] ?? '').toString(),
                path: (e['path'] ?? '').toString(),
              ))
          .toList();
      final skills = ((res['skills'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => MentionItem(
                kind: 'skill',
                hostId: widget.currentHostId,
                id: (e['name'] ?? e['id'] ?? '').toString(),
                title: (e['name'] ?? e['id'] ?? '').toString(),
                subtitle: (e['description'] ?? 'Codex Skill').toString(),
                path: e['path']?.toString(),
              ))
          .toList();
      setState(() {
        _remoteFiles = files;
        _remoteSkills = skills;
        _loadingRemote = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingRemote = false);
    }
  }

  List<MentionItem> _buildItems() {
    final c = widget.client;
    final q = _query.trim().toLowerCase();
    final out = <MentionItem>[];

    bool match(String a, String b) =>
        q.isEmpty || a.toLowerCase().contains(q) || b.toLowerCase().contains(q);

    // 1. Cross-host Codex threads
    if (_tab == 'all' || _tab == 'thread') {
      for (final t in c.allThreads) {
        if (t.isArchived || t.id == widget.currentThreadId) continue;
        final meta = c.getThreadMeta(t.hostId, t.id);
        if (meta.hidden) continue;
        final title = meta.alias ?? t.title;
        final proj = c.findProjectForHost(t.hostId, t.projectId)?.name ?? '未分组';
        final hostLabel = c.hostShortLabel(t.hostId);
        final crossTag = t.hostId != widget.currentHostId ? '跨设备 · ' : '';
        final sub = '$crossTag$proj · $hostLabel';
        if (match(title, '$sub ${meta.note ?? ""} ${meta.tags.join(" ")}')) {
          out.add(MentionItem(
            kind: 'thread',
            hostId: t.hostId,
            id: t.id,
            title: title,
            subtitle: sub,
            path: t.cwd,
          ));
        }
        if (_tab == 'all' && out.length >= 12) break;
      }
    }

    // 2. Workspace files
    if (_tab == 'all' || _tab == 'file') {
      var added = 0;
      for (final f in _remoteFiles) {
        if (match(f.title, f.subtitle)) {
          out.add(f);
          added++;
          if (_tab == 'all' && added >= 10) break;
        }
      }
    }

    // 3. Skills
    if (_tab == 'all' || _tab == 'skill') {
      var added = 0;
      for (final s in _remoteSkills) {
        if (match(s.title, s.subtitle)) {
          out.add(s);
          added++;
          if (_tab == 'all' && added >= 8) break;
        }
      }
    }

    // 4. Cross-host Projects
    if (_tab == 'all' || _tab == 'project') {
      var added = 0;
      for (final ref in c.allHostProjects) {
        final pMeta = c.getProjectMeta(ref.hostId, ref.project.id);
        final title = pMeta.alias ?? ref.project.name;
        final hostLabel = c.hostShortLabel(ref.hostId);
        final sub = '$hostLabel · ${ref.project.path}';
        if (match(title, sub)) {
          out.add(MentionItem(
            kind: 'project',
            hostId: ref.hostId,
            id: ref.project.id,
            title: title,
            subtitle: sub,
            path: ref.project.path,
          ));
          added++;
          if (_tab == 'all' && added >= 8) break;
        }
      }
    }
    return out;
  }

  IconData _iconFor(MentionItem item) {
    switch (item.kind) {
      case 'thread':
        return Icons.chat_bubble_outline_rounded;
      case 'file':
        return Icons.description_outlined;
      case 'skill':
        return Icons.extension_outlined;
      case 'project':
        return Icons.folder_outlined;
      default:
        return Icons.link_rounded;
    }
  }

  Color _colorFor(MentionItem item) {
    switch (item.kind) {
      case 'thread':
        return widget.client.hostColor(item.hostId);
      case 'file':
        return const Color(0xFF60A5FA);
      case 'skill':
        return const Color(0xFFFBBF24);
      case 'project':
        return const Color(0xFFA5B4FC);
      default:
        return const Color(0xFFA1A1AA);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _buildItems();
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      height: MediaQuery.of(context).size.height * 0.72 + bottomInset,
      decoration: const BoxDecoration(
        color: Color(0xFF141417),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Column(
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
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Container(
              height: 42,
              decoration: BoxDecoration(
                color: const Color(0xFF1E1E24),
                borderRadius: BorderRadius.circular(14),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  const Text('@',
                      style: TextStyle(
                          color: Color(0xFFA5B4FC),
                          fontSize: 16,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      autofocus: true,
                      style: const TextStyle(color: Colors.white, fontSize: 14.5),
                      decoration: const InputDecoration(
                        hintText: '引用跨机对话、项目文件、Skills 或项目…',
                        hintStyle:
                            TextStyle(color: Color(0xFF71717A), fontSize: 14),
                        border: InputBorder.none,
                        isDense: true,
                      ),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _tabChip('all', '全部'),
                _tabChip('thread', '跨机对话'),
                _tabChip('file', '项目文件'),
                _tabChip('skill', 'Skills'),
                _tabChip('project', '跨机项目'),
              ],
            ),
          ),
          const SizedBox(height: 6),
          const Divider(color: Color(0xFF232328), height: 1),
          Expanded(
            child: _loadingRemote && (_tab == 'file' || _tab == 'skill')
                ? const Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFFA5B4FC),
                      ),
                    ),
                  )
                : items.isEmpty
                    ? const Center(
                        child: Text(
                          '没有匹配的可引用内容',
                          style: TextStyle(
                              color: Color(0xFF71717A), fontSize: 13.5),
                        ),
                      )
                    : ListView.builder(
                        itemCount: items.length,
                        itemBuilder: (_, idx) {
                          final item = items[idx];
                          final isCrossHost = item.kind == 'thread' &&
                              item.hostId != widget.currentHostId;
                          final color = _colorFor(item);
                          return ListTile(
                            dense: true,
                            leading: Icon(_iconFor(item), color: color, size: 19),
                            title: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    item.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                if (isCrossHost) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 5.5, vertical: 1.5),
                                    decoration: BoxDecoration(
                                      color: color.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Text(
                                      '跨设备 · ${widget.client.hostShortLabel(item.hostId)}',
                                      style: TextStyle(
                                        color: color,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            subtitle: Text(
                              item.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Color(0xFF71717A), fontSize: 11.5),
                            ),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              Navigator.pop(context);
                              widget.onSelect(item);
                            },
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _tabChip(String id, String label) {
    final sel = _tab == id;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _tab = id);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: sel ? const Color(0xFF2B2B34) : const Color(0xFF1A1A1F),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: sel ? const Color(0xFFA5B4FC) : const Color(0xFF27272D),
              width: 0.8,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: sel ? Colors.white : const Color(0xFFA1A1AA),
              fontSize: 12.5,
              fontWeight: sel ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
        ),
      ),
    );
  }
}
