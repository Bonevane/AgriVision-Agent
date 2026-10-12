import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

/// Ports the desktop agent's `search` tool (`DuckDuckGoSearchRun` from
/// langchain_community). There's no official DuckDuckGo search API — the
/// desktop tool itself works by scraping DDG's HTML results, so this does
/// the same against the no-JS HTML endpoint. Flagged as the most brittle of
/// the ported tools: DDG can change result markup or rate-limit at any time
/// with no contract to rely on.
class WebSearchService {
  static const _searchUrl = 'https://html.duckduckgo.com/html/';
  static const _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36';

  /// Returns up to [maxResults] "Title: snippet" lines for [query], or an
  /// explanatory message if nothing could be parsed (blocked, rate-limited,
  /// markup changed, or genuinely no results).
  Future<String> search(String query, {int maxResults = 5}) async {
    final http.Response response;
    try {
      response = await http
          .post(
            Uri.parse(_searchUrl),
            headers: {
              'User-Agent': _userAgent,
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body: {'q': query},
          )
          .timeout(const Duration(seconds: 20));
    } catch (e) {
      return 'Web search failed: $e';
    }

    if (response.statusCode != 200) {
      return 'Web search failed with HTTP status ${response.statusCode}.';
    }

    final document = html_parser.parse(response.body);
    final titles = document.querySelectorAll('.result__title');
    final snippets = document.querySelectorAll('.result__snippet');

    if (titles.isEmpty) {
      return 'No web search results found for "$query".';
    }

    final buffer = StringBuffer();
    final count = titles.length < maxResults ? titles.length : maxResults;
    for (var i = 0; i < count; i++) {
      final title = titles[i].text.trim();
      final snippet = i < snippets.length ? snippets[i].text.trim() : '';
      if (title.isEmpty) continue;
      buffer.writeln('- $title${snippet.isEmpty ? '' : ': $snippet'}');
    }

    final formatted = buffer.toString().trim();
    return formatted.isEmpty
        ? 'No web search results found for "$query".'
        : formatted;
  }
}
