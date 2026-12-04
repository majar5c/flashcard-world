import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_markdown_plus_latex/flutter_markdown_plus_latex.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

/// Renders untrusted card-back Markdown with LaTeX support.
///
/// Security rules (`docs/data-models.md`):
/// - Raw HTML is not rendered.
/// - Remote images are never fetched (replaced with plain alt text).
class CardBackMarkdown extends StatelessWidget {
  const CardBackMarkdown({
    super.key,
    required this.data,
    this.selectable = true,
  });

  final String data;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    return MarkdownBody(
      data: data,
      selectable: selectable,
      extensionSet: md.ExtensionSet(
        <md.BlockSyntax>[
          const md.FencedCodeBlockSyntax(),
          const md.HeaderWithIdSyntax(),
          const md.SetextHeaderWithIdSyntax(),
          const md.TableSyntax(),
          const md.UnorderedListSyntax(),
          const md.OrderedListSyntax(),
          const md.BlockquoteSyntax(),
          const md.HorizontalRuleSyntax(),
          LatexBlockSyntax(),
        ],
        <md.InlineSyntax>[
          md.InlineHtmlSyntax(),
          md.StrikethroughSyntax(),
          md.AutolinkExtensionSyntax(),
          LatexInlineSyntax(),
        ],
      ),
      builders: <String, MarkdownElementBuilder>{
        'latex': LatexElementBuilder(
          textStyle: Theme.of(context).textTheme.bodyLarge,
        ),
      },
      // Never load remote images (prevents IP leaks and untrusted fetches).
      // ignore: deprecated_member_use
      imageBuilder: (Uri uri, String? title, String? alt) {
        final label = (alt != null && alt.isNotEmpty) ? alt : uri.toString();
        return Text('[Image: $label]');
      },
    );
  }
}
