import 'dart:math' as math;

final class FarmDocument {
  final String id, title, source, rights, digest;
  const FarmDocument(
    this.id,
    this.title,
    this.source,
    this.rights,
    this.digest,
  );
}

final class DocumentHit {
  final String title, source, rights, body;
  final String id, digest;
  final int section;
  final double score;
  const DocumentHit(
    this.title,
    this.source,
    this.rights,
    this.body,
    this.section,
    this.score, {
    this.id = '',
    this.digest = '',
  });
}

final class LibraryText {
  static List<String> terms(String value) {
    final normalized = value
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ü', 'u');
    return RegExp(r'[a-zñ0-9]{2,40}', unicode: true)
        .allMatches(normalized)
        .map((m) => m.group(0)!)
        .where(
          (t) => !const {
            'de',
            'la',
            'el',
            'en',
            'un',
            'una',
            'los',
            'las',
            'del',
            'que',
            'por',
            'con',
            'para',
            'es',
            'al',
            'se',
          }.contains(t),
        )
        .toList();
  }

  static List<String> chunks(String text) {
    if (text.trim().isEmpty || text.length > 20000 || text.contains('\u0000')) {
      throw const FormatException('Document size');
    }
    final out = <String>[];
    // Repeat the extracted page/section label on every fragment of that section.
    final pages = text.trim().split(
      RegExp(r'\n\n(?=\[(?:Página|Sección|Texto) \d+\])'),
    );
    for (final page in pages) {
      final m = RegExp(r'^\[(?:Página|Sección|Texto) \d+\] ').firstMatch(page),
          prefix = m?.group(0) ?? '';
      final body = page.substring(prefix.length);
      var part = '';
      for (final word in body.trim().split(RegExp(r'\s+'))) {
        if (word.length + prefix.length > 900) {
          throw const FormatException('Unbroken content');
        }
        if (part.length + word.length + prefix.length + 1 > 900) {
          out.add('$prefix$part');
          part = '';
        }
        part = part.isEmpty ? word : '$part $word';
      }
      if (part.isNotEmpty) out.add('$prefix$part');
    }
    if (out.length > 50 || out.any((s) => terms(s).isEmpty)) {
      throw const FormatException('Document cannot be indexed');
    }
    return out;
  }

  static double bm25(int tf, int df, int length, int total, double average) {
    if (tf < 1 || df < 1 || df > total || length < 1 || average <= 0) {
      throw const FormatException('Index');
    }
    const k = 1.2, b = .75;
    return math.log(1 + (total - df + .5) / (df + .5)) *
        tf *
        (k + 1) /
        (tf + k * (1 - b + b * length / average));
  }
}
