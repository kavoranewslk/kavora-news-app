/// Renders article markdown as native, selectable Flutter text.
library;

import 'package:flutter/gestures.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../net_image.dart';

class MarkdownView extends StatefulWidget {
  final String data;
  final double scale;
  final void Function(String href) onLink;
  const MarkdownView(this.data, {super.key, this.scale = 1, required this.onLink});
  @override
  State<MarkdownView> createState() => _MarkdownViewState();
}

class _MarkdownViewState extends State<MarkdownView> {
  final List<TapGestureRecognizer> _rec = [];
  late List<md.Node> _nodes;

  @override
  void initState() {
    super.initState();
    _parse();
  }

  @override
  void didUpdateWidget(MarkdownView old) {
    super.didUpdateWidget(old);
    if (old.data != widget.data) _parse();
  }

  void _parse() {
    final doc = md.Document(extensionSet: md.ExtensionSet.gitHubFlavored, encodeHtml: false);
    _nodes = doc.parse(widget.data.replaceAll('\r\n', '\n'));
  }

  @override
  void dispose() {
    for (final r in _rec) {
      r.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    for (final r in _rec) {
      r.dispose();
    }
    _rec.clear();
    final children = <Widget>[];
    for (final n in _nodes) {
      final w = _block(context, n, 0);
      if (w != null) children.add(w);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }

  TextStyle _base(BuildContext c) {
    final cs = Theme.of(c).colorScheme;
    return TextStyle(fontSize: 17.5 * widget.scale, height: 1.85, color: cs.onSurface.withValues(alpha: .92), fontFamily: 'NotoSansSinhala', fontFamilyFallback: const ['Inter']);
  }

  Widget? _block(BuildContext c, md.Node n, int depth) {
    final cs = Theme.of(c).colorScheme;
    final s = widget.scale;
    if (n is md.Text) {
      final t = n.text.trim();
      return t.isEmpty ? null : _para(c, [n], _base(c));
    }
    if (n is! md.Element) return null;
    switch (n.tag) {
      case 'p':
        final only = n.children?.length == 1 ? n.children!.first : null;
        if (only is md.Element && only.tag == 'img') return _image(c, only);
        return _para(c, n.children ?? [], _base(c));
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        final size = {'h1': 25.0, 'h2': 22.0, 'h3': 19.5}[n.tag] ?? 18.0;
        final st = TextStyle(fontFamily: 'NotoSerifSinhala', fontFamilyFallback: const ['Inter'], fontSize: size * s, height: 1.5, fontWeight: FontWeight.w700, color: cs.onSurface);
        final text = _para(c, n.children ?? [], st, bottom: 0);
        return Padding(
          padding: EdgeInsets.only(top: 18 * s, bottom: 10 * s),
          child: n.tag == 'h2'
              ? IntrinsicHeight(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Container(width: 4, margin: const EdgeInsets.only(right: 12, top: 6, bottom: 6), decoration: BoxDecoration(color: Brand.red, borderRadius: BorderRadius.circular(2))),
                    Expanded(child: text),
                  ]),
                )
              : text,
        );
      case 'ul':
      case 'ol':
        var i = int.tryParse(n.attributes['start'] ?? '') ?? 1;
        final items = <Widget>[];
        for (final li in n.children ?? <md.Node>[]) {
          if (li is! md.Element || li.tag != 'li') continue;
          final bullet = n.tag == 'ol'
              ? Text('${i++}.', style: _base(c).copyWith(fontWeight: FontWeight.w800, color: Brand.red, fontFamily: 'Inter'))
              : Padding(
                  padding: EdgeInsets.only(top: 12 * s),
                  child: Container(width: 7, height: 7, decoration: BoxDecoration(color: Brand.red, borderRadius: BorderRadius.circular(2))),
                );
          final inlines = <md.Node>[];
          final blocks = <Widget>[];
          for (final ch in li.children ?? <md.Node>[]) {
            if (ch is md.Element && (ch.tag == 'ul' || ch.tag == 'ol' || ch.tag == 'p' || ch.tag == 'blockquote')) {
              if (ch.tag == 'p') {
                blocks.add(_para(c, ch.children ?? [], _base(c), bottom: 4));
              } else {
                final b = _block(c, ch, depth + 1);
                if (b != null) blocks.add(b);
              }
            } else {
              inlines.add(ch);
            }
          }
          items.add(Padding(
            padding: EdgeInsets.only(bottom: 8 * s),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: n.tag == 'ol' ? 30 : 20, child: bullet),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (inlines.isNotEmpty) _para(c, inlines, _base(c), bottom: 0),
                  ...blocks,
                ]),
              ),
            ]),
          ));
        }
        return Padding(padding: EdgeInsets.only(left: depth * 14.0, bottom: 10 * s), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: items));
      case 'blockquote':
        final inner = (n.children ?? []).map((ch) => _block(c, ch, depth + 1)).whereType<Widget>().toList();
        return Container(
          margin: EdgeInsets.only(bottom: 16 * s, top: 4),
          padding: const EdgeInsets.fromLTRB(18, 14, 16, 4),
          decoration: BoxDecoration(
            color: cs.surfaceContainer,
            border: const Border(left: BorderSide(color: Brand.red, width: 4)),
            borderRadius: const BorderRadius.horizontal(right: Radius.circular(12)),
          ),
          child: DefaultTextStyle.merge(style: const TextStyle(fontStyle: FontStyle.italic), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: inner)),
        );
      case 'hr':
        return Padding(padding: EdgeInsets.symmetric(vertical: 14 * s), child: const Divider());
      case 'pre':
        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(10)),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Text(n.textContent, style: TextStyle(fontFamily: 'monospace', fontSize: 14 * s, height: 1.5)),
          ),
        );
      case 'table':
        return _table(c, n);
      default:
        return _para(c, n.children ?? [], _base(c));
    }
  }

  Widget _para(BuildContext c, List<md.Node> nodes, TextStyle style, {double? bottom}) {
    final spans = <InlineSpan>[];
    for (final n in nodes) {
      _inline(c, n, style, spans);
    }
    // trim leading/trailing whitespace
    while (spans.isNotEmpty && spans.first is TextSpan && ((spans.first as TextSpan).text ?? 'x').trim().isEmpty && (spans.first as TextSpan).children == null) {
      spans.removeAt(0);
    }
    if (spans.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(bottom: bottom ?? 16 * widget.scale),
      child: Text.rich(TextSpan(children: spans), style: style),
    );
  }

  void _inline(BuildContext c, md.Node n, TextStyle st, List<InlineSpan> out) {
    final cs = Theme.of(c).colorScheme;
    if (n is md.Text) {
      out.add(TextSpan(text: _unescape(n.text), style: st));
      return;
    }
    if (n is! md.Element) return;
    switch (n.tag) {
      case 'strong':
      case 'b':
        for (final ch in n.children ?? <md.Node>[]) {
          _inline(c, ch, st.copyWith(fontWeight: FontWeight.w700, color: cs.onSurface), out);
        }
      case 'em':
      case 'i':
        for (final ch in n.children ?? <md.Node>[]) {
          _inline(c, ch, st.copyWith(fontStyle: FontStyle.italic), out);
        }
      case 'del':
        for (final ch in n.children ?? <md.Node>[]) {
          _inline(c, ch, st.copyWith(decoration: TextDecoration.lineThrough), out);
        }
      case 'code':
        out.add(TextSpan(text: n.textContent, style: st.copyWith(fontFamily: 'monospace', backgroundColor: cs.surfaceContainerHigh, fontSize: (st.fontSize ?? 16) * .88)));
      case 'br':
        out.add(const TextSpan(text: '\n'));
      case 'a':
        final href = n.attributes['href'] ?? '';
        final r = TapGestureRecognizer()..onTap = () => widget.onLink(href);
        _rec.add(r);
        final linkStyle = st.copyWith(color: cs.primary, decoration: TextDecoration.underline, decorationColor: cs.primary.withValues(alpha: .4));
        for (final ch in n.children ?? <md.Node>[]) {
          if (ch is md.Text) {
            out.add(TextSpan(text: _unescape(ch.text), style: linkStyle, recognizer: r));
          } else {
            _inline(c, ch, linkStyle, out);
          }
        }
      case 'img':
        out.add(WidgetSpan(child: _image(c, n)));
      default:
        for (final ch in n.children ?? <md.Node>[]) {
          _inline(c, ch, st, out);
        }
    }
  }

  Widget _image(BuildContext c, md.Element n) {
    final src = n.attributes['src'] ?? '';
    final alt = n.attributes['alt'] ?? '';
    final url = src.startsWith('/') ? '${K.site}$src' : src;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ClipRRect(borderRadius: BorderRadius.circular(12), child: NetImage(url, fit: BoxFit.fitWidth, decodeWidth: 1200)),
        if (alt.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(alt, style: TextStyle(fontSize: 13, color: Theme.of(c).colorScheme.onSurfaceVariant, fontStyle: FontStyle.italic)),
          ),
      ]),
    );
  }

  Widget _table(BuildContext c, md.Element n) {
    final cs = Theme.of(c).colorScheme;
    final rows = <TableRow>[];
    void addRows(md.Element sec, bool head) {
      for (final tr in sec.children ?? <md.Node>[]) {
        if (tr is! md.Element || tr.tag != 'tr') continue;
        rows.add(TableRow(
          decoration: BoxDecoration(color: head ? cs.surfaceContainerHigh : null),
          children: [
            for (final td in tr.children ?? <md.Node>[])
              if (td is md.Element)
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: _para(c, td.children ?? [], _base(c).copyWith(fontSize: 15 * widget.scale, height: 1.5, fontWeight: head ? FontWeight.w700 : null), bottom: 0),
                ),
          ],
        ));
      }
    }

    for (final sec in n.children ?? <md.Node>[]) {
      if (sec is md.Element) addRows(sec, sec.tag == 'thead');
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    final cols = rows.map((r) => r.children.length).reduce((a, b) => a > b ? a : b);
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].children.length < cols) {
        rows[i] = TableRow(decoration: rows[i].decoration, children: [...rows[i].children, for (var k = rows[i].children.length; k < cols; k++) const SizedBox()]);
      }
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: MediaQuery.sizeOf(c).width - 40),
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            border: TableBorder.all(color: cs.outlineVariant, borderRadius: BorderRadius.circular(10)),
            children: rows,
          ),
        ),
      ),
    );
  }

  static String _unescape(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&nbsp;', '\u00a0');
}
