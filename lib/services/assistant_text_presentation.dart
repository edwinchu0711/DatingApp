/// A display projection only. Never persist this text or use it as action data.
/// Keep code/links and non-distance parentheses intact.
String formatAssistantPresentation(String text) {
  final output = <String>[];
  String? fence;
  var fenceLength = 0;
  for (final rawLine in text.replaceAll('\r\n', '\n').split('\n')) {
    final marker = RegExp(r'^ {0,3}(`{3,}|~{3,})').firstMatch(rawLine);
    if (marker != null) {
      final value = marker.group(1)!;
      if (fence == null) {
        fence = value[0];
        fenceLength = value.length;
      } else if (value[0] == fence &&
          value.length >= fenceLength &&
          rawLine.substring(marker.end).trim().isEmpty) {
        fence = null;
      }
      output.add(rawLine);
      continue;
    }
    if (fence != null ||
        rawLine.startsWith('    ') ||
        rawLine.startsWith('\t')) {
      output.add(rawLine);
      continue;
    }
    output.add(_formatAssistantLine(rawLine));
  }
  return output.join('\n');
}

final _protectedInline = RegExp(
  r'(`+)(.*?)\1|!?\[[^\]]*\]\((?:[^()]|\([^()]*\))*\)|<[^>]+>|https?://[^\s<>]+',
  caseSensitive: false,
);
final _listPrefix = RegExp(r'^(\s{0,3})(?:[-*+] |\d{1,3}[.)] )');
final _distance = RegExp(
  r'[（(]\s*('
  r'(?:距離(?:你|您|目前位置|這裡)?\s*[:：]?\s*)?'
  r'(?:(?:步行|走路|開車|駕車|騎車|直線)\s*)?'
  r'(?:大約|大概|約莫|約|不到|少於|~|≈)?\s*'
  r'\d+(?:,\d{3})*(?:\.\d+)?\s*(?:公里|公尺|千米|米|km|m)'
  r'(?:\s*[，,、·/／]\s*(?:步行|走路|開車|駕車|騎車)?\s*'
  r'(?:約|大約)?\s*\d+(?:\.\d+)?\s*(?:分鐘|分|小時))?'
  r')\s*[）)]',
  caseSensitive: false,
);

String _formatAssistantLine(String source) {
  final protected = <String>[];
  var line = source.replaceAllMapped(_protectedInline, (match) {
    protected.add(match.group(0)!);
    return '\uE000${protected.length - 1}\uE001';
  });
  String restore(String value) =>
      value.replaceAllMapped(RegExp('\uE000(\\d+)\uE001'), (match) {
        final index = int.parse(match.group(1)!);
        return index < protected.length ? protected[index] : match.group(0)!;
      });

  // Preserve table rows and column associations. Inline code and URL pipes
  // have already been masked above; escaped pipes are ordinary text.
  if (RegExp(r'(?<!\\)\|').hasMatch(line)) return restore(line);

  if (RegExp(r'^\s*--\s*$').hasMatch(line)) return '\n---\n';
  // A bare --flag or a command inside prose is not a list marker.
  line = line.replaceFirstMapped(
    RegExp(r'^(\s{0,3})(?:-{2,}|[•●▪‣])\s+'),
    (match) => '${match.group(1)}- ',
  );
  final distances = _distance.allMatches(line).toList();
  // Multiple distances in a sentence must remain beside their own subjects.
  if (distances.length != 1) return restore(line);
  final distance = distances.single;
  final before = line.substring(0, distance.start);
  final after = line.substring(distance.end);
  final prefix = _listPrefix.firstMatch(line);
  final explicitDistance = distance.group(1)!.trimLeft().startsWith('距離');
  final namedItem = before.contains('**') || before.contains('\uE000');
  if (prefix == null && !explicitDistance && !namedItem) return restore(line);
  // Moving a fragment out of an open emphasis span would break its syntax.
  if (RegExp(r'\*\*').allMatches(before).length.isOdd ||
      RegExp(r'__').allMatches(before).length.isOdd) {
    return restore(line);
  }

  final title = before.trimRight();
  final label = _distanceLabel(distance.group(1)!);
  if (title.replaceFirst(_listPrefix, '').trim().isEmpty) {
    return restore('$before$label$after');
  }
  final description = after
      .replaceFirst(RegExp(r'^\s*(?:--+|—|–|[|｜·])\s*'), '')
      .trimLeft();
  // Inline prose keeps its grammar; the separate metadata line is reserved
  // for a trailing distance or the common "name (distance) — description".
  if (after.trim().isNotEmpty && description == after.trimLeft()) {
    return restore(line);
  }
  final indent = ''.padLeft(prefix?.group(0)?.length ?? 0);
  return restore(
    [
      title,
      '$indent$label',
      if (description.isNotEmpty) '$indent$description',
    ].join('  \n'),
  );
}

String _distanceLabel(String value) {
  var label = value.trim().replaceAll(RegExp(r'\s+'), ' ');
  label = label.replaceAllMapped(
    RegExp(r'(\d)\s*(公里|公尺|千米|米|km|m)', caseSensitive: false),
    (match) => '${match.group(1)} ${match.group(2)}',
  );
  label = label.replaceAll(RegExp(r'\s*[，,、·/／]\s*(?=[步走開駕騎])'), ' · ');
  if (!label.startsWith('距離')) {
    label = RegExp(r'^\d').hasMatch(label) ? '距離 $label' : '距離$label';
  }
  return label;
}
