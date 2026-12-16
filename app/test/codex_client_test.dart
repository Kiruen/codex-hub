import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:codex_mobile/models/codex_models.dart';
import 'package:codex_mobile/services/codex_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('exactTime persists immediately to SharedPreferences', () async {
    final client = CodexClient();
    expect(client.exactTime, false);
    await client.setExactTime(true);
    expect(client.exactTime, true);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('codex_exact_time_v1'), true);
    client.dispose();
  });

  test('recordModelUsage sorts most-used models first and remembers preferred effort', () async {
    final client = CodexClient();
    await client.recordModelUsage('codex', 'gpt-6-sol', 'low');
    await client.recordModelUsage('codex', 'gpt-6-luna', 'high');
    await client.recordModelUsage('codex', 'gpt-6-luna', 'high');
    await client.recordModelUsage('codex', 'gpt-6-luna', 'medium');

    expect(client.getModelUsageCount('codex', 'gpt-6-luna'), 3);
    expect(client.getPreferredEffort('codex', 'gpt-6-luna'), 'high');

    final sorted = client.sortModelsByUsage('codex', [
      {'slug': 'gpt-5.6-sol', 'name': 'GPT-5.6 Sol'},
      {'slug': 'gpt-6-sol', 'name': 'GPT-6 Sol'},
      {'slug': 'gpt-6-luna', 'name': 'GPT-6 Luna'},
    ]);
    expect(sorted.map((m) => m['slug']).toList(), [
      'gpt-6-luna',
      'gpt-6-sol',
      'gpt-5.6-sol',
    ]);
    client.dispose();
  });

  test('recordMentionUsage tracks frequency and timestamps for @ mentions', () async {
    final client = CodexClient();
    expect(client.getMentionUsageCount('skill', 'deploy'), 0);
    await client.recordMentionUsage('skill', 'deploy');
    await client.recordMentionUsage('skill', 'deploy');
    expect(client.getMentionUsageCount('skill', 'deploy'), 2);
    expect(client.getMentionLastUsedAt('skill', 'deploy') > 0, true);
    client.dispose();
  });

  test('preferredChatGptHostId auto-routes to online host with ChatGPT logged in', () {
    final client = CodexClient();
    client.hosts['host-a'] = CodexHost(
      id: 'host-a',
      name: 'Host-A',
      online: true,
      chatgptLoggedIn: false,
      projects: const [],
      threads: const {},
    );
    client.hosts['host-b'] = CodexHost(
      id: 'host-b',
      name: 'Host-B',
      online: true,
      chatgptLoggedIn: true,
      projects: const [],
      threads: const {},
    );

    expect(client.preferredChatGptHostId(currentHostId: 'host-a'), 'host-b');
    expect(client.preferredChatGptHostId(currentHostId: 'host-b'), 'host-b');
    client.dispose();
  });
}
