import 'package:flutter/foundation.dart';
import 'package:htmltopdfwidgets/htmltopdfwidgets.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../models/document_model.dart';
import 'markdown_alerts.dart';

/// Service responsible for converting Markdown documents to clean, print-ready
/// HTML and sending them to the operating system's native print dialog.
class PrintService {
  const PrintService();

  /// Converts a [DocumentModel] into a complete HTML document with clean,
  /// print-optimized styling (GitHub-flavored Markdown, typography, tables,
  /// code blocks, and page-break rules).
  String generateHtml(DocumentModel document) {
    final bodyHtml = md.markdownToHtml(
      document.content,
      extensionSet: md.ExtensionSet.gitHubFlavored,
      blockSyntaxes: extraBlockSyntaxes,
    );

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>${_escapeHtml(document.fileName)}</title>
  <style>
    @page {
      margin: 18mm 16mm;
      size: auto;
    }
    body {
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
      color: #24292f;
      line-height: 1.5;
      font-size: 11pt;
      margin: 0;
      padding: 0;
    }
    h1, h2, h3, h4, h5, h6 {
      color: #1f2328;
      font-weight: 600;
      margin-top: 1.4em;
      margin-bottom: 0.6em;
      page-break-after: avoid;
      break-after: avoid;
    }
    h1 {
      font-size: 20pt;
      border-bottom: 1px solid #d0d7de;
      padding-bottom: 0.3em;
      margin-top: 0;
    }
    h2 {
      font-size: 15pt;
      border-bottom: 1px solid #d0d7de;
      padding-bottom: 0.25em;
    }
    h3 { font-size: 13pt; }
    h4 { font-size: 11.5pt; }
    h5 { font-size: 10pt; }
    h6 { font-size: 9.5pt; color: #57606a; }

    p, ul, ol, blockquote, table, pre {
      margin-top: 0;
      margin-bottom: 12px;
    }

    ul, ol {
      padding-left: 24px;
    }

    /* htmltopdfwidgets 2.2 never applies an li's own margin, and turns
       line-height into space between wrapped lines only, never after the last
       one. A tighter line-height keeps a wrapped item's lines about as far
       apart as separate items, and keeps the bullet level with the text. */
    li {
      line-height: 1.3;
    }

    /* Without this, a list with blank lines between its items prints a bullet
       as well as the checkbox. */
    li.task-list-item {
      list-style-type: none;
    }

    code {
      font-family: "SFMono-Regular", Consolas, "Liberation Mono", Menlo, Courier, monospace;
      font-size: 9.5pt;
      background-color: rgba(175, 184, 193, 0.2);
      padding: 0.2em 0.4em;
      border-radius: 4px;
    }

    pre {
      background-color: #f6f8fa;
      border: 1px solid #d0d7de;
      border-radius: 6px;
      padding: 12px;
      overflow-x: auto;
      page-break-inside: avoid;
      break-inside: avoid;
    }

    pre code {
      background-color: transparent;
      padding: 0;
      font-size: 9pt;
      border-radius: 0;
    }

    blockquote {
      padding: 0 1em;
      color: #57606a;
      border-left: 0.25em solid #d0d7de;
      margin: 0 0 12px 0;
    }

    table {
      border-collapse: collapse;
      width: 100%;
      margin-bottom: 16px;
      page-break-inside: avoid;
      break-inside: avoid;
    }

    th, td {
      border: 1px solid #d0d7de;
      padding: 6px 12px;
      text-align: left;
    }

    th {
      background-color: #f6f8fa;
      font-weight: 600;
    }

    tr:nth-child(even) td {
      background-color: #fcfcfc;
    }

    hr {
      height: 1px;
      background-color: #d0d7de;
      border: none;
      margin: 18px 0;
    }

    img {
      max-width: 100%;
      page-break-inside: avoid;
      break-inside: avoid;
    }

    a {
      color: #0969da;
      text-decoration: underline;
    }
  </style>
</head>
<body>
  $bodyHtml
</body>
</html>
''';
  }

  Future<pw.Font> _loadFont(String asset) async =>
      pw.Font.ttf(await rootBundle.load(asset));

  /// Sends the document to the native print dialog as a PDF.
  Future<bool> printDocument(DocumentModel document) async {
    try {
      return await Printing.layoutPdf(
        name: document.fileName,
        onLayout: (format) => buildPdf(document, format),
      );
    } catch (e) {
      debugPrint('Error invoking native print: $e');
      rethrow;
    }
  }

  /// Lays the document out as a PDF on [format] pages.
  ///
  /// Body text uses the same Inter faces as the screen, so printouts match the
  /// app. Code is set in the PDF library's built-in Courier: htmltopdfwidgets'
  /// new engine hardcodes it and ignores any font resolver. Courier only covers
  /// Latin-1, so JetBrains Mono comes first in the fallback list: box-drawing
  /// trees, arrows, Greek and Cyrillic in code blocks then print in a font of
  /// the same character width instead of as empty boxes. Symbols and emoji
  /// fall back to the bundled Noto faces.
  @visibleForTesting
  Future<Uint8List> buildPdf(
    DocumentModel document,
    PdfPageFormat format,
  ) async {
    // U+FE0F is an invisible emoji-presentation selector; no font draws it.
    final html = generateHtml(document).replaceAll('\uFE0F', '');

    final regular = await _loadFont('assets/fonts/Inter-Regular.ttf');
    final bold = await _loadFont('assets/fonts/Inter-Bold.ttf');
    final italic = await _loadFont('assets/fonts/Inter-Italic.ttf');
    final boldItalic = await _loadFont('assets/fonts/Inter-BoldItalic.ttf');
    final mono = await _loadFont('assets/fonts/JetBrainsMono-Regular.ttf');
    final symbols = await _loadFont(
      'assets/fonts/NotoSansSymbols2-Regular.ttf',
    );
    final emoji = await _loadFont('assets/fonts/NotoEmoji-Regular.ttf');
    final fallback = [mono, symbols, emoji];

    final widgets = await HTMLToPdf().convert(
      html,
      fontFallback: fallback,
      tagStyle: const HtmlTagStyle(checkboxBuilder: _buildCheckbox),
    );
    final pdf = pw.Document()
      ..addPage(
        pw.MultiPage(
          pageFormat: format,
          theme: pw.ThemeData.withFont(
            base: regular,
            bold: bold,
            italic: italic,
            boldItalic: boldItalic,
            fontFallback: fallback,
          ),
          build: (context) => widgets,
        ),
      );
    return pdf.save();
  }

  /// A task-list checkbox drawn in dark lines only.
  ///
  /// htmltopdfwidgets' own box is a white X on solid blue, so a printer that is
  /// low on colour ink prints a ticked item as an empty box.
  static pw.Widget _buildCheckbox(bool isChecked) {
    const size = 10.0;
    const color = PdfColor.fromInt(0xff24292f); // the body text colour
    return pw.Padding(
      // The bottom space lifts the box to the middle of the text line.
      padding: const pw.EdgeInsets.only(right: 5, bottom: 2),
      child: pw.CustomPaint(
        size: const PdfPoint(size, size),
        painter: (canvas, _) {
          canvas
            ..setStrokeColor(color)
            ..setLineWidth(0.9)
            ..drawRRect(0.5, 0.5, size - 1, size - 1, 1.5, 1.5)
            ..strokePath();
          if (isChecked) {
            canvas
              ..setLineWidth(1.5)
              ..moveTo(2.4, 5)
              ..lineTo(4.3, 2.9)
              ..lineTo(7.7, 7.2)
              ..strokePath();
          }
        },
      ),
    );
  }

  String _escapeHtml(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;');
  }
}
