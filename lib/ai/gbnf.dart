import 'dart:convert';

/// Convertit un schéma JSON (le sous-ensemble utilisé par l'assistant) en
/// grammaire GBNF pour llama.cpp : la sortie du modèle est alors forcément
/// un JSON conforme, et se décode toujours.
///
/// Pris en charge : objets (toutes les propriétés, dans l'ordre déclaré),
/// tableaux (`items`, `minItems`, `maxItems`), chaînes (`enum`,
/// `maxLength`, motif de date `AAAA-MM-JJ`), entiers, nombres, booléens,
/// `null` et listes de types (`['string', 'null']`). Les bornes des entiers
/// ne sont pas imposées par la grammaire : l'assistant vérifie les valeurs.
String schemaToGbnf(Map<String, Object?> schema) {
  final b = _Builder();
  final root = b.visit(schema, 'root');
  return b.build(root);
}

class _Builder {
  final _rules = <String, String>{};

  static const _base = {
    'ws': r'[ \t\n]{0,20}',
    'char': r'[^"\\\x00-\x1f] | "\\" (["\\/bfnrt] | "u" [0-9a-fA-F]{4})',
    'string': r'"\"" char* "\""',
    'integer': r'"-"? ([0-9] | [1-9] [0-9]{1,15})',
    'number':
        r'"-"? ([0-9] | [1-9] [0-9]{1,15}) ("." [0-9]{1,15})? '
        r'([eE] [-+]? [0-9]{1,3})?',
    'boolean': r'"true" | "false"',
    'null': r'"null"',
    'date': r'"\"" [0-9]{4} "-" [0-9]{2} "-" [0-9]{2} "\""',
  };

  String build(String root) {
    final out = StringBuffer();
    if (root != 'root') out.writeln('root ::= $root');
    _rules.forEach((k, v) => out.writeln('$k ::= $v'));
    return out.toString();
  }

  String _use(String base) {
    _rules[base] ??= _base[base]!;
    if (base == 'string') _use('char');
    return base;
  }

  String _add(String name, String body) {
    var n = name.replaceAll(RegExp(r'[^a-zA-Z0-9-]'), '-');
    if (_rules.containsKey(n) && _rules[n] != body) {
      var i = 2;
      while (_rules.containsKey('$n$i')) {
        i++;
      }
      n = '$n$i';
    }
    _rules[n] = body;
    return n;
  }

  static String _lit(String s) => jsonEncode(jsonEncode(s));

  String visit(Map<String, Object?> s, String name) {
    final type = s['type'];
    if (type is List) {
      final alts = [
        for (final t in type) visit({...s, 'type': t}, '$name-${t as String}'),
      ];
      return _add(name, alts.join(' | '));
    }
    final en = s['enum'];
    if (en is List) {
      return _add(
        name,
        en.map((e) => e == null ? '"null"' : _lit('$e')).join(' | '),
      );
    }
    switch (type) {
      case 'object':
        final props = (s['properties'] as Map?)?.cast<String, Object?>() ?? {};
        _use('ws');
        if (props.isEmpty) return _add(name, r'"{" ws "}"');
        final parts = <String>[];
        props.forEach((k, v) {
          final r = visit((v as Map).cast<String, Object?>(), '$name-$k');
          parts.add('${_lit(k)} ws ":" ws $r');
        });
        return _add(name, '"{" ws ${parts.join(' ws "," ws ')} ws "}"');
      case 'array':
        final items = (s['items'] as Map?)?.cast<String, Object?>() ?? {};
        final item = visit(items, '$name-item');
        final min = (s['minItems'] as int?) ?? 0;
        final max = s['maxItems'] as int?;
        _use('ws');
        final sep = '"," ws $item ws';
        String rest;
        if (max != null) {
          if (max == 0) return _add(name, r'"[" ws "]"');
          final lo = (min - 1).clamp(0, max - 1);
          rest = '($sep){$lo,${max - 1}}';
        } else {
          rest = '($sep){${(min - 1).clamp(0, 1 << 20)},}';
        }
        final body = '"[" ws $item ws $rest "]"';
        return _add(name, min == 0 ? '$body | "[" ws "]"' : body);
      case 'string':
        if (s['pattern'] == r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$') {
          return _use('date');
        }
        final max = s['maxLength'] as int?;
        if (max == null) return _use('string');
        _use('char');
        return _add(name, '"\\"" char{0,$max} "\\""');
      case 'integer':
        return _use('integer');
      case 'number':
        return _use('number');
      case 'boolean':
        return _use('boolean');
      case 'null':
        return _use('null');
      default:
        // Valeur quelconque : rare dans nos schémas, on accepte une chaîne.
        return _use('string');
    }
  }
}
