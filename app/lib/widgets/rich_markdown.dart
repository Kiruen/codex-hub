import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

/// Preprocesses AI Markdown + LaTeX math + ChatGPT internal PUA tokens (`\uE200..\uE202`)
/// so formulas, links, citations, chart widgets, and CJK bold render cleanly.
String preprocessMarkdownForDisplay(String raw) {
  if (raw.isEmpty) return raw;
  var s = raw;

  // 0a. ChatGPT internal URL tokens: \uE200url\uE202LABEL\uE202HREF\uE201 -> [LABEL](HREF)
  s = s.replaceAllMapped(
    RegExp('\uE200url\uE202([^\uE201\uE202]+)\uE202([^\uE201\uE202]+)\uE201'),
    (m) => '[${m.group(1)!.trim()}](${m.group(2)!.trim()})',
  );

  // 0b. ChatGPT internal cite / navlist / entity tokens: strip cleanly
  s = s.replaceAll(
    RegExp('\uE200(?:cite|navlist|search|filecite)\uE202[^\uE201]*\uE201'),
    '',
  );

  // 0c. ChatGPT internal genui chart widget JSON -> readable Markdown summary/table
  s = s.replaceAllMapped(
    RegExp('\uE200genui\uE202([^\uE201]*)\uE201'),
    (m) => _formatGenUiWidget(m.group(1) ?? ''),
  );

  // 0d. Strip any remaining stray OpenAI PUA delimiter glyphs (\uE200-\uE20F)
  s = s.replaceAll(RegExp('[\uE200-\uE20F]'), '');

  // 1. Convert \[ ... \] display math blocks into clean formatted formula blocks
  s = s.replaceAllMapped(RegExp(r'\\\[\s*([\s\S]*?)\s*\\\]'), (m) {
    final expr = _prettyLatex(m.group(1) ?? '');
    return '\n```math\n$expr\n```\n';
  });

  // 2. Convert \( ... \) inline math into clean inline code
  s = s.replaceAllMapped(RegExp(r'\\\(\s*([\s\S]*?)\s*\\\)'), (m) {
    final expr = _prettyLatex(m.group(1) ?? '');
    return '`$expr`';
  });

  // 3. Fix CJK bold edge-case like `**text (Foo) **。` where trailing space breaks CommonMark
  s = s.replaceAllMapped(RegExp(r'\*\*([^\n*]+?)\s+\*\*'), (m) {
    return '**${m.group(1)!.trim()}**';
  });

  return s;
}

String _formatGenUiWidget(String jsonStr) {
  try {
    final obj = jsonDecode(jsonStr);
    if (obj is Map && obj['charts_widget_v2'] is Map) {
      final content = obj['charts_widget_v2']['content'];
      if (content is Map) {
        final xKey = (content['xKey'] ?? 'x').toString();
        final series = ((content['series'] as List?) ?? const [])
            .whereType<Map>()
            .toList();
        final data = ((content['data'] as List?) ?? const [])
            .whereType<Map>()
            .toList();
        if (series.isNotEmpty && data.isNotEmpty) {
          final headers = [
            xKey,
            ...series.map((s) => (s['label'] ?? s['dataKey'] ?? '').toString()),
          ];
          final buf = StringBuffer('\n| ${headers.join(' | ')} |\n');
          buf.writeln('| ${headers.map((_) => '---').join(' | ')} |');
          for (final row in data.take(15)) {
            final cells = [
              (row[xKey] ?? '').toString(),
              ...series.map((s) {
                final dk = s['dataKey']?.toString() ?? '';
                final prefix = s['valuePrefix']?.toString() ?? '';
                final v = row[dk];
                return v != null ? '$prefix$v' : '-';
              }),
            ];
            buf.writeln('| ${cells.join(' | ')} |');
          }
          if (data.length > 15) {
            buf.writeln('\n*（共 ${data.length} 条数据，点右上角「网页继续」可看完整交互图表）*\n');
          }
          return buf.toString();
        }
      }
    }
  } catch (_) {}
  return '\n> 📊 交互式图表组件（点右上角「网页继续」可查看完整图表）\n';
}

String _prettyLatex(String input) {
  var expr = input.trim();
  // Unwrap \boxed{...} and \text{...}
  for (var i = 0; i < 3; i++) {
    expr = expr.replaceAllMapped(
        RegExp(r'\\(?:boxed|text|mathrm|mathbf)\{([^{}]*)\}'),
        (m) => m.group(1) ?? '');
    expr = expr.replaceAllMapped(
        RegExp(r'\\frac\{([^{}]*)\}\{([^{}]*)\}'),
        (m) => '${m.group(1)} / ${m.group(2)}');
    expr = expr.replaceAllMapped(
        RegExp(r'\\sqrt\{([^{}]*)\}'), (m) => '√(${m.group(1)})');
  }
  const replacements = <String, String>{
    r'\approx': '≈',
    r'\times': '×',
    r'\div': '÷',
    r'\pm': '±',
    r'\le': '≤',
    r'\leq': '≤',
    r'\ge': '≥',
    r'\geq': '≥',
    r'\neq': '≠',
    r'\ne': '≠',
    r'\cdot': '·',
    r'\infty': '∞',
    r'\to': '→',
    r'\rightarrow': '→',
    r'\Rightarrow': '⇒',
    r'\alpha': 'α',
    r'\beta': 'β',
    r'\gamma': 'γ',
    r'\delta': 'δ',
    r'\pi': 'π',
    r'\theta': 'θ',
    r'\lambda': 'λ',
    r'\mu': 'μ',
    r'\sigma': 'σ',
    r'\omega': 'ω',
    r'\,': ' ',
    r'\;': ' ',
    r'\quad': '  ',
    r'\%': '%',
  };
  for (final e in replacements.entries) {
    expr = expr.replaceAll(e.key, e.value);
  }
  return expr.replaceAll(RegExp(r'\s+\n'), '\n').trim();
}

MarkdownStyleSheet codexMarkdownStyleSheet({double fontSize = 15.0}) {
  return MarkdownStyleSheet(
    p: TextStyle(
      color: const Color(0xFFF4F4F5),
      fontSize: fontSize,
      height: 1.55,
    ),
    h1: TextStyle(
      color: Colors.white,
      fontSize: fontSize + 5,
      fontWeight: FontWeight.w700,
      height: 1.4,
    ),
    h2: TextStyle(
      color: Colors.white,
      fontSize: fontSize + 3,
      fontWeight: FontWeight.w700,
      height: 1.4,
    ),
    h3: TextStyle(
      color: Colors.white,
      fontSize: fontSize + 1.5,
      fontWeight: FontWeight.w600,
      height: 1.4,
    ),
    strong: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
    listBullet: TextStyle(color: const Color(0xFFA1A1AA), fontSize: fontSize),
    code: TextStyle(
      color: const Color(0xFFE5E5EA),
      backgroundColor: const Color(0xFF1F1F23),
      fontFamily: 'monospace',
      fontSize: fontSize - 1.5,
    ),
    codeblockDecoration: BoxDecoration(
      color: const Color(0xFF141417),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFF27272A)),
    ),
    codeblockPadding: const EdgeInsets.all(12),
    blockquoteDecoration: const BoxDecoration(
      border: Border(left: BorderSide(color: Color(0xFF3F3F46), width: 3)),
    ),
    blockquotePadding: const EdgeInsets.only(left: 12),
    tableBorder: TableBorder.all(color: const Color(0xFF2E2E34), width: 0.8),
    tableHead: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
    tableBody: TextStyle(color: const Color(0xFFE4E4E7), fontSize: fontSize - 1),
    a: const TextStyle(
      color: Color(0xFF60A5FA),
      decoration: TextDecoration.underline,
    ),
  );
}
