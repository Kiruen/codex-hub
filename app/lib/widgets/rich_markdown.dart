import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

/// Preprocesses AI Markdown + LaTeX math so formulas and CJK bold render cleanly
/// without raw `\[`, `\frac`, `\boxed`, or broken `**text **。` markers.
String preprocessMarkdownForDisplay(String raw) {
  if (raw.isEmpty) return raw;
  var s = raw;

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
