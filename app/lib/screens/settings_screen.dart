import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/codex_models.dart';
import '../services/codex_client.dart';

class SettingsScreen extends StatefulWidget {
  final CodexClient client;

  const SettingsScreen({super.key, required this.client});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _directUrlsCtrl;
  late final TextEditingController _relayCtrl;
  late final TextEditingController _tokenCtrl;
  bool _obscureToken = true;

  @override
  void initState() {
    super.initState();
    _directUrlsCtrl =
        TextEditingController(text: widget.client.directUrls.join('\n'));
    _relayCtrl = TextEditingController(text: widget.client.relayUrl);
    _tokenCtrl = TextEditingController(text: widget.client.token);
  }

  @override
  void dispose() {
    _directUrlsCtrl.dispose();
    _relayCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    HapticFeedback.lightImpact();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: const Duration(seconds: 2),
        backgroundColor: const Color(0xFF262628),
      ),
    );
  }

  Future<void> _saveConnection() async {
    final urls = _directUrlsCtrl.text
        .split(RegExp(r'[\n,]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    await widget.client.updateSettings(
      newDirectUrls: urls.isNotEmpty ? urls : null,
      newRelayUrl: _relayCtrl.text,
      newToken: _tokenCtrl.text,
    );
    if (mounted) _toast('连接配置已保存并重新连接');
  }

  void _showImportDialog() {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF18181B),
        title: const Text('导入配置 JSON',
            style: TextStyle(color: Colors.white, fontSize: 16)),
        content: TextField(
          controller: ctrl,
          maxLines: 7,
          style: const TextStyle(
              color: Colors.white, fontSize: 12, fontFamily: 'monospace'),
          decoration: InputDecoration(
            hintText: '粘贴导出的 JSON 配置…',
            hintStyle: const TextStyle(color: Color(0xFF71717A)),
            filled: true,
            fillColor: const Color(0xFF111114),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消', style: TextStyle(color: Color(0xFFA1A1AA))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: Colors.black,
            ),
            onPressed: () async {
              try {
                await widget.client.importConfigJson(ctrl.text.trim());
                _directUrlsCtrl.text = widget.client.directUrls.join('\n');
                _relayCtrl.text = widget.client.relayUrl;
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) _toast('配置与元数据已导入并同步云端');
              } catch (e) {
                if (mounted) {
                  _toast('导入失败: ${e.toString().replaceFirst("Exception: ", "")}');
                }
              }
            },
            child: const Text('导入'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.client,
      builder: (context, _) {
        final c = widget.client;
        final onlineHosts = c.hostList.where((h) => h.online).length;
        return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: const Text(
              '设置',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            centerTitle: true,
          ),
          body: ListView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
            children: [
              _sectionTitle('连接与路由'),
              _card(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1F1F24),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          _modeBtn(c, ConnectionMode.auto, '自动降级'),
                          _modeBtn(c, ConnectionMode.direct, '仅直连'),
                          _modeBtn(c, ConnectionMode.relay, '仅中转'),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _inputField(
                          'Tailscale 直连主机列表（每行一个地址）',
                          _directUrlsCtrl,
                          maxLines: 3,
                        ),
                        const SizedBox(height: 12),
                        _inputField('HTTPS 中转服务地址', _relayCtrl),
                        const SizedBox(height: 12),
                        _inputField(
                          '访问令牌 (Token)',
                          _tokenCtrl,
                          obscure: _obscureToken,
                          suffix: IconButton(
                            icon: Icon(
                              _obscureToken
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 18,
                              color: const Color(0xFF8E8E93),
                            ),
                            onPressed: () =>
                                setState(() => _obscureToken = !_obscureToken),
                          ),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed: _saveConnection,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                            ),
                            child: const Text('保存连接配置并重连',
                                style: TextStyle(fontWeight: FontWeight.w600)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              _sectionTitle('显示与交互'),
              _card(
                children: [
                  SwitchListTile.adaptive(
                    activeColor: const Color(0xFFA5B4FC),
                    title: const Text('精确时间显示（年月日时分秒）',
                        style: TextStyle(color: Colors.white, fontSize: 14.5)),
                    subtitle: const Text('关闭时显示相对时间，也可直接点击列表时间秒切',
                        style: TextStyle(
                            color: Color(0xFF71717A), fontSize: 12)),
                    value: c.exactTime,
                    onChanged: (v) {
                      HapticFeedback.selectionClick();
                      c.setExactTime(v);
                    },
                  ),
                  const Divider(color: Color(0xFF232328), height: 1),
                  SwitchListTile.adaptive(
                    activeColor: const Color(0xFFA5B4FC),
                    title: const Text('演示模式（虚拟数据）',
                        style: TextStyle(color: Colors.white, fontSize: 14.5)),
                    subtitle: const Text('展示虚构主机与对话，便于宣传截屏/录屏',
                        style: TextStyle(
                            color: Color(0xFF71717A), fontSize: 12)),
                    value: c.demoMode,
                    onChanged: (v) {
                      HapticFeedback.selectionClick();
                      c.setDemoMode(v);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 20),
              _sectionTitle('云端备份与配置迁移'),
              _card(
                children: [
                  ListTile(
                    leading: const Icon(Icons.cloud_upload_outlined,
                        color: Color(0xFF34D399), size: 21),
                    title: const Text('一键备份到云端',
                        style: TextStyle(color: Colors.white, fontSize: 14.5)),
                    subtitle: const Text('将所有备注、标签、置顶、未读与别名备份至中转服务',
                        style: TextStyle(
                            color: Color(0xFF71717A), fontSize: 12)),
                    onTap: () {
                      final ok = c.backupToCloud();
                      _toast(ok ? '已一键备份到云端' : '中转未连接，无法备份');
                    },
                  ),
                  const Divider(color: Color(0xFF232328), height: 1),
                  ListTile(
                    leading: const Icon(Icons.cloud_download_outlined,
                        color: Color(0xFF60A5FA), size: 21),
                    title: const Text('从云端恢复',
                        style: TextStyle(color: Colors.white, fontSize: 14.5)),
                    subtitle: const Text('拉取云端最新元数据并同步到本地',
                        style: TextStyle(
                            color: Color(0xFF71717A), fontSize: 12)),
                    onTap: () {
                      final ok = c.restoreFromCloud();
                      _toast(ok ? '已从云端恢复最新数据' : '中转未连接，无法恢复');
                    },
                  ),
                  const Divider(color: Color(0xFF232328), height: 1),
                  ListTile(
                    leading: const Icon(Icons.ios_share_rounded,
                        color: Color(0xFFA5B4FC), size: 20),
                    title: const Text('导出配置 JSON',
                        style: TextStyle(color: Colors.white, fontSize: 14.5)),
                    subtitle: const Text('复制全部配置与标记到剪贴板（不含访问令牌）',
                        style: TextStyle(
                            color: Color(0xFF71717A), fontSize: 12)),
                    onTap: () {
                      Clipboard.setData(
                          ClipboardData(text: c.exportConfigJson()));
                      _toast('配置 JSON 已复制到剪贴板');
                    },
                  ),
                  const Divider(color: Color(0xFF232328), height: 1),
                  ListTile(
                    leading: const Icon(Icons.download_rounded,
                        color: Color(0xFFFBBF24), size: 21),
                    title: const Text('导入配置 JSON',
                        style: TextStyle(color: Colors.white, fontSize: 14.5)),
                    subtitle: const Text('粘贴导出的 JSON 配置快速迁移或恢复',
                        style: TextStyle(
                            color: Color(0xFF71717A), fontSize: 12)),
                    onTap: _showImportDialog,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              _sectionTitle('关于 Codex Hub'),
              _card(
                children: [
                  ListTile(
                    title: const Text('运行状态',
                        style: TextStyle(color: Colors.white, fontSize: 14.5)),
                    trailing: Text(
                      '$onlineHosts/${c.hostList.length} 主机 · ${c.allHostProjects.length} 项目 · ${c.allThreads.length} 对话',
                      style: const TextStyle(
                          color: Color(0xFF8E8E93), fontSize: 12.5),
                    ),
                  ),
                  const Divider(color: Color(0xFF232328), height: 1),
                  const ListTile(
                    title: Text('版本',
                        style: TextStyle(color: Colors.white, fontSize: 14.5)),
                    trailing: Text('Codex Hub v1.2.3',
                        style: TextStyle(
                            color: Color(0xFF8E8E93), fontSize: 12.5)),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 6, bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          color: Color(0xFF8E8E93),
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  Widget _card({required List<Widget> children}) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF141417),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF232328), width: 0.8),
      ),
      child: Column(children: children),
    );
  }

  Widget _modeBtn(CodexClient c, ConnectionMode m, String label) {
    final selected = c.mode == m;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          c.setMode(m);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF34343B) : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : const Color(0xFF8E8E93),
              fontSize: 13,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }

  Widget _inputField(
    String label,
    TextEditingController ctrl, {
    int maxLines = 1,
    bool obscure = false,
    Widget? suffix,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 12)),
        const SizedBox(height: 5),
        TextField(
          controller: ctrl,
          maxLines: obscure ? 1 : maxLines,
          obscureText: obscure,
          style: const TextStyle(
              color: Colors.white, fontSize: 13, fontFamily: 'monospace'),
          decoration: InputDecoration(
            filled: true,
            fillColor: const Color(0xFF1C1C20),
            suffixIcon: suffix,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ],
    );
  }
}
