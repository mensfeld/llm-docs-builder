# Changelog

## [Unreleased]
- [Breaking] **Non-UTF-8 Content Is Decoded or Rejected** - Content fetched with `transform --url` is now decoded with the charset the response declares (e.g. `charset=iso-8859-1`) or, for a page served as `text/html` or `application/xhtml+xml` whose header declares none, or declares a charset Ruby cannot use and whose bytes are not valid UTF-8, the one its `<meta charset>` or `<meta http-equiv="Content-Type">` tag declares in the first 1024 bytes, and converted to UTF-8 before transformation. Before, the raw bytes were transformed as-is.
  - Transforming fetched content that declares no charset in its header or, for an HTML page, in a meta tag, and is not valid UTF-8 now fails with `Content from <url> is not valid UTF-8 and declares no charset` (exit 1). Before, it was transformed with its raw bytes.
  - Transforming fetched content whose declared charset cannot decode its bytes (e.g. `charset=utf-8` with a Latin-1 byte) now fails with `Content from <url> is not valid <charset>` (exit 1). Before, it was transformed with its raw bytes.
  - Transforming fetched content that declares a charset Ruby cannot use (one it does not know, e.g. `charset=bogus-charset`, an empty one (`charset=`, `charset=""` or a valueless `charset`), a dummy one such as `charset=utf-7`, one it resolves to no encoding (`charset=internal`), or one it has no UTF-8 converter for, e.g. `charset=windows-1258`), and whose bytes are not valid UTF-8 and, for an HTML page, whose meta tags declare no usable charset, now fails with `Content from <url> is not valid UTF-8 and declares an unsupported charset <charset>` or, for an empty declaration, `Content from <url> is not valid UTF-8 and declares an empty charset` (exit 1). Before, it was transformed with its raw bytes.
  - Transforming fetched HTML content whose header declares no charset and whose meta charset Ruby does not know, resolves to no encoding (e.g. `<meta charset="internal">`) or cannot decode (e.g. `<meta charset="utf-7">`) and whose bytes are not valid UTF-8 now fails with `Content from <url> is not valid UTF-8 and declares an unsupported charset <charset>` (exit 1). Before, it was transformed with its raw bytes.
  - `compare --url` on an HTML page that declares its charset only in a meta tag now estimates tokens from the decoded text; before, its raw bytes were counted, inflating the estimate for non-ASCII text.
  - A `content:` string tagged as binary whose bytes are not valid UTF-8 now fails with `ArgumentError`. Before, it was transformed as-is.
- [Fix] **`remove_comments` Keeps an Unclosed Inline `<!--` as Text** - A `<!--` outside code with no `-->` before the end of the block holding it is text, as in CommonMark. A paragraph ends at a blank line, a fenced code block, an ATX heading (`# Title`), a line starting with `<!--` indented at most three spaces, a list item (`- item`; an ordered item only when it starts at 1 or follows another item), a blockquote (`> quoted`), a thematic break (`***`), a setext heading underline (`===`), or an HTML block that can interrupt a paragraph (such as `<div>`); a comment inside an HTML block ends where the block does: at its closer (`</pre>`, `-->`, `?>`, `>`, `]]>`), at a blank line for `<div>`-style blocks, or where its container ends; a `<!--` in an ATX heading ends at the end of the heading line. Before, a `-->` in a later paragraph closed it, so the text in between was removed, including part of a later inline code span such as `` `<!-- note -->` ``. A comment that starts its own line still runs across blank lines up to its `-->`, unless it is indented four or more columns past the start of its line or, in a list item, past the item's text, where it continues the paragraph above it or is indented code, or unless it starts right after a list marker (`- <!-- TODO`), where it ends with its item.
- [Fix] **`convert_urls` Converts Absolute URLs Before Punctuation** - An absolute `.html`/`.htm` URL followed by `.`, `,`, `;`, `:`, `!`, `>` or `]` (`See https://example.com/page.html.`, `<https://example.com/page.html>`) is now converted to `.md`. The punctuation stays unchanged. Before, only URLs followed by `?`, `#`, `)`, whitespace or a line end were converted.
- [Fix] **`convert_urls` Converts Absolute URLs Before Punctuation, Emphasis and Quotes** - An absolute `.html`/`.htm` URL followed by `.`, `,`, `;`, `:`, `!`, `>`, `]`, `|`, a quote or the emphasis and strikethrough markers `*`, `_`, `~` (`See https://example.com/page.html.`, `<https://example.com/page.html>`, `**https://example.com/page.html**`, `"https://example.com/page.html"`) is now converted to `.md`. The characters after it stay unchanged. Before, only URLs followed by `?`, `#`, `)`, whitespace or a line end were converted. `*`, `_` and `~` count only at the end of a URL, so `https://example.com/page.html_old` stays unchanged.
- [Fix] **`convert_urls` Converts Absolute URLs Inside Typographic Quotes** - An absolute `.html`/`.htm` URL followed by a typographic closing quote (`”`, `’`, `»`, `›` or the German closing `“`, as in `“https://example.com/page.html”` and `«https://example.com/page.html»`) is now converted to `.md`, the quote unchanged. Punctuation may come between the URL and the quote (`“https://example.com/page.html.”`), as with the other terminators. Before, only straight quotes were converted.
- [Fix] **`generate` Puts One Blank Line After `body` and the Title** - A `body` that ends with a newline (as YAML `body: |` does) no longer gives two blank lines before the first section, and without a description there is one blank line after the title instead of two, as the README example shows.
- [Fix] **`transform --url` Honors a Quoted Response Charset** - A response that declares its charset with quotes (`Content-Type: text/markdown; charset="utf-8"`, valid HTTP) is now decoded like an unquoted one: the body is converted from that charset to UTF-8, and bytes it cannot decode fail with `Content from <url> is not valid <charset>` (exit 1). A quoted name Ruby does not know or cannot decode is treated as unknown, like an unquoted name. Before, the quotes made the name unknown: a body that was not valid UTF-8 failed with `Unexpected error: invalid byte sequence in UTF-8` (exit 1), and a valid one was transformed with its raw bytes.
- [Fix] **`--url` Fetches Match the Charset Parameter Name in Any Case** - A response that declares its charset with a parameter name in another case (`Content-Type: text/markdown; CHARSET=iso-8859-1`, valid per RFC 9110) is now decoded like a lowercase one: `transform --url` converts the body from that charset to UTF-8 and `compare --url` estimates tokens from the decoded text. Before, the declaration was ignored: a body that was not valid UTF-8 failed with `Content from <url> is not valid UTF-8 and declares no charset` (exit 1), a body that was valid UTF-8 was decoded as UTF-8 even when it declared another charset, and `compare --url` counted the raw bytes, inflating the estimate for non-ASCII text.
- [Fix] **`--url` Fails Cleanly on a Body-less Response** - A success response with no body (e.g. `204 No Content`) now fails with `Response from <url> has no body` (exit 1) on `transform --url` and `compare --url`. Before, `transform --url` failed with `Unexpected error: no implicit conversion of nil into String` and `compare --url` with `Unexpected error: undefined method 'bytesize' for nil`.
- [Fix] **Cleanup Classifies Lines Around a Blockquote in a List Item by the Item's Text** - A line after a blockquote in a list item is judged against the item's text column, also when the list sits in a blockquote or the quote holds a fenced code block (backtick or tilde, closed or unclosed): up to three columns past the item's text the line belongs to the item, so `remove_code_examples` keeps it and `remove_comments` removes a `<!--` comment starting on it; four or more columns past, it is indented code and stays. Indented code inside a blockquote stays code even when the quote sits in a list item. A line that does not reach the item's text, such as a blockquote indented less than the item's text, ends the item's list once the item's paragraph has ended, and closes the items nested in it; while that paragraph is still open such a line only continues it lazily and stays in the item. Before, a fence opened inside a blockquote in a list item swallowed the next indented line into the code block (`remove_code_examples` deleted it, `remove_comments` kept its comment), while any blockquote line kept the item's list open whatever its indentation: `remove_comments` deleted comments inside code and `remove_code_examples` published code that CommonMark keeps hidden.

## 1.1.1 (2026-12-03)
- [Fix] **`bulk-transform` Resolves Relative Links From `base_url` Again** - 1.1.0 made `bulk-transform` resolve relative links from each file's directory, so sites that keep each page in `<Page>/index.md` with links written relative to the docs root got every link nested under the page (`<base_url>/Getting-Started/Kafka-Setup` instead of `<base_url>/Kafka-Setup`), which return 404. The default is back to resolving from `base_url`, as before 1.1.0.
  - Set `relative_links: file` to keep the 1.1.0 behavior (links and query-only links resolve from each file's directory). Any value other than `base_url` or `file` fails with `Invalid relative_links: <value> (use base_url or file)`.
- [Fix] **`transform` No Longer Overwrites the Generated `llms.txt`** - `transform` writes a file only when `-o/--output` is given, and prints to stdout otherwise. Before, it wrote to the config's `output` (the `generate` target, e.g. `public/llms.txt`), and `-o llms.txt` printed to stdout instead of writing the file.
  - If you relied on the config's `output` for `transform`, pass `-o` instead.
- [Fix] **Compression Options Keep Code Unchanged** - `remove_duplicates` and `remove_stopwords` no longer edit fenced code, indented code or inline code.
  - `remove_duplicates` no longer drops the last lines and the closing fence of a code block that ends like an earlier one, so the rest of the document no longer turns into code.
  - `remove_stopwords` also keeps `~~~` and indented code blocks and bare URLs (`https://example.com/how-to/use-the-api`) unchanged.
  - `remove_duplicates` keeps repeated paragraphs that hold inline code.
  - `normalize_headings` skips every code block the other options detect, so a `#` line in a ```` block that holds a ``` line no longer counts as a heading.
- [Fix] **Cleanup Options Keep Code Unchanged** - `remove_comments`, `remove_badges`, `remove_images` and `remove_blockquotes` no longer edit fenced code, indented code or inline code, so HTML and Markdown examples stay intact. With `remove_blockquotes`, code inside a blockquote loses its quote markers like the text around it.
- [Fix] **Missing `--config` File Fails the Run** - `generate`, `transform` and `bulk-transform` now exit 1 with `Config file not found: <path>` when the file given with `--config` does not exist, and write nothing. Before, they ran with the defaults (`docs: .`), so `bulk-transform` wrote `*.llm.md` next to every Markdown file under the current directory. Without `--config`, a missing `llm-docs-builder.yml` still means the defaults. `Config.new` with a missing file is unchanged.
- [Fix] **CLI Errors Go to stderr** - Error messages are now printed to stderr instead of stdout, so `transform -d missing.md > out.md` no longer writes the error into `out.md`. The `validate` report ("Invalid llms.txt file" and its errors) stays on stdout, as the command's result. Only CLI output changes, not the Ruby API.
- [Fix] **Unknown Options Are Usage Errors** - An unknown option (e.g. `transform --foo`) now prints `Error: invalid option: --foo` and a pointer to `--help` instead of `Unexpected error: ...`.
- [Fix] **`parse` Prints Its Summary Without `--verbose`** - `parse` now always prints the title, description and link counts; `--verbose` also lists each link.
- [Fix] **`transform --output` Ends the File With a Newline** - The output file now ends with `\n`; one is added only if the content lacks it.
- [Fix] **`--config` No Longer Mixes In `llm-docs-builder.yml`** - With `--config other.yml`, keys that `other.yml` leaves out (`title`, `description`, `base_url`, `body`, `custom_instruction`) are no longer taken from `llm-docs-builder.yml` in the current directory. The config is now loaded once.
- [Fix] **`remove_code_examples` No Longer Truncates Documents** - The first line indented by four spaces or a tab no longer deletes everything after it. Only indented code blocks are removed; nested list items and list continuation lines stay.
  - A heading or a fence that is not indented now ends a list, so indented code after it counts as code. `base_url` and `convert_urls` no longer rewrite links in such code either.
- [Fix] **`parse` and `validate` Read `llms.txt` by Default** - Without `--docs`, both commands now read `llms.txt` in the current directory, as documented. Before, they took the config's `docs` setting (the docs directory for `generate`, `.` by default) and failed with "Is a directory".
- [Fix] **`bulk-transform` Skips Nested Excludes and Hidden Directories** - `bulk-transform` now picks files like `generate` does.
  - A trailing `/**` in `excludes` matches files at any depth (`**/private/**` now skips `private/sub/b.md`), and patterns also match the path relative to the docs directory.
  - Hidden directories (e.g. `.github/`) are skipped unless `include_hidden` is set, as documented in 0.9.4.
- [Fix] **llms.txt Sections Match the Documented Priorities** - `generate` now sorts pages into sections as the README describes.
  - Pages that match no rule (e.g. `configuration.md`, `install.md`) go to `Documentation` (`priority:medium`) instead of `Optional` (`priority:low`).
  - API docs (`api.md`) go to `Documentation` instead of `Examples`.
  - Example files (`examples.md`) go to `Examples`.
  - Only reference and advanced pages (`reference.md`, `advanced.md`) stay in `Optional`.

## 1.1.0 (2026-11-02)
- [Enhancement] **Relative Link Resolution** - `base_url` link expansion now resolves relative links like a browser would.
  - `../` and `./` segments are normalized (`../other.md` → `https://example.com/other.md` instead of `https://example.com/docs/../other.md`).
  - `bulk-transform` resolves each link from its file's own directory, so `./setup.md` in `guides/intro.md` expands to `<base_url>/guides/setup.md`.
  - Links starting with `/` resolve from `base_url`; anchors, query strings, absolute URLs and `mailto:`/`tel:`/`ftp:` links are unchanged.
- [Fix] **llms.txt Paths Are Percent-Encoded** - `generate` now percent-encodes each path segment in `llms.txt` entries, with and without `base_url`.
  - `docs/my docs/a b.md` gives `my%20docs/a%20b.md`, so names with spaces or parentheses no longer break the Markdown link.
  - Non-ASCII names are encoded as UTF-8 (`zażółć.md` → `za%C5%BC%C3%B3%C5%82%C4%87.md`).
- [Fix] **llms.txt Descriptions** - A page description is now always a single line, and the 200-character limit no longer cuts a Markdown link or image in half; a link or image that does not fit is left out.
- [Fix] **Transformed Files Picked Up as Sources** - `bulk-transform` and `generate` now skip files ending with the transform suffix (`*.llm.md` by default, or `*<suffix>.md`).
  - A second `bulk-transform` run no longer writes `*.llm.llm.md` files.
  - `generate` lists each page once, from its source file, instead of listing both `README.md` and `README.llm.md`.
  - Source files whose names end with the suffix (e.g. `notes.llm.md`) are skipped too. An empty suffix skips nothing.
- [Fix] **Angle-Bracket Link Destinations** - `base_url` link expansion now resolves CommonMark `[text](<path with spaces>)` links like other relative links: the brackets are dropped and spaces are percent-encoded (`<../my docs/a b.md>` → `<base_url>/my%20docs/a%20b.md`) instead of producing a broken URL with a stray `>`.
- [Fix] **Query-Only Links** - `base_url` link expansion now resolves a query-only link like `[q](?tab=2)` to the current page (`guides/sub/page.md` gives `<base_url>/guides/sub/page.md?tab=2`, as RFC 3986 does) instead of the page's directory (`<base_url>/guides/sub/?tab=2`). Anchor-only links like `#self` are unchanged.
- [Fix] **`simplify_links` Strips Only One Prefix** - repeated filler prefixes are now all removed, so `Click here to see the docs` becomes `docs` (as documented) instead of `see the`.
- [Fix] **Links Inside Code Are Rewritten** - link transformations (`base_url` expansion, `convert_urls`, `simplify_links`) no longer change links in fenced code blocks, indented code blocks and inline code spans.
- [Fix] **`convert_urls` Skips Anchors, Queries and Relative Links** - `.html`/`.htm` URLs followed by an anchor or a query are now converted (`doc.html#sec` → `doc.md#sec`, `doc.html?x=1` → `doc.md?x=1`).
  - Relative link targets are converted too, also without `base_url` (`[Intro](../intro.html)` → `[Intro](../intro.md)`).
  - `.html` inside a query or an anchor and targets with a non-HTTP scheme (`mailto:`, `ftp:`, `sftp:`, `file:`, ...) are left unchanged.
- [Fix] **Links With Brackets in Their Text** - `base_url` link expansion now expands links whose text holds brackets, nested up to two levels deep (`[a [b] c](../intro.md)`), and linked images like `[![alt](../img/a.png)](../intro.md)`, where both the image and the outer link are now expanded. Before, such links stayed relative, and a linked image got only its image expanded.
- [Fix] **Links With Any URI Scheme** - `base_url` link expansion now leaves every link with a URI scheme unchanged, in any case (`HTTPS://`, `Mailto:`, `sftp:`, `ssh:`, `git:`, `irc:`, `urn:`, `data:`, `javascript:`, ...). Before, only lowercase `http`, `https`, `mailto`, `ftp` and `tel` links were kept, and others became broken URLs like `<base_url>/guides/sftp:/host/x`.
- [Fix] **Link Reference Definitions** - `base_url` link expansion now expands reference-style link definitions (`[id]: ../intro.md "Title"`) like inline links, so `[text][id]`, `[id][]` and `[id]` links no longer stay relative while inline links in the same file are expanded. Titles are kept; definitions with a URI scheme, anchors, footnotes (`[^1]: ...`) and definitions in code are unchanged.
  - `convert_urls` converts `.html`/`.htm` definition targets too (`[id]: ../intro.html` → `[id]: ../intro.md`).
- [Fix] **`compare` Web Server Link** - The "Configure your web server" link in the `compare` output now points at the README section "Serving Optimized Docs to AI Bots" (`#serving-optimized-docs-to-ai-bots`) instead of a missing `#serving-optimized-docs` anchor.

## 1.0.0 (2026-08-24)
- [Fix] **Link Expansion Corrupts Non-HTTP URI Schemes** - `LinkTransformer#expand_relative_links` no longer rewrites `mailto:`, `tel:`, and `ftp:` links into dead `https://...` URLs when `base_url` is set (#165).
  - Any link whose scheme is in the known absolute-scheme list (`http`, `https`, `mailto`, `ftp`, `tel`) is now left untouched, matching `HtmlToMarkdownConverter`'s `SAFE_URI_SCHEMES`.
  - Relative links (e.g. `./guide.md`) continue to expand as before.
- [Enhancement] Add Ruby warning category opt-in to test helpers

## 0.13.0 (2026-05-11)
- [Breaking] Dropped Ruby 3.2 support. Minimum required Ruby version is now 3.3.
- [Fix] **Heading Nesting in Normalize Mode** - Fixed `normalize_headings` producing incorrect heading levels when same-level headings are nested under a parent.
  - Consecutive same-level headings (e.g., two `##` headings) now correctly adjust the child's markdown level to be deeper than the parent's (e.g., `##` → `###`)
  - Effective level formula: `max(parent_effective_level + 1, original_level)`
  - ATX closing hashes (`## Title ##`) are now stripped from titles before building hierarchical paths
- [Fix] **HTML-to-Markdown Section Nesting** - Headings inside nested `<section>` elements now receive adjusted markdown levels based on section nesting depth.
  - `<h2>` inside a nested `<section>` under another `<section>` with its own `<h2>` is now correctly rendered as `###` instead of `##`

## 0.12.0 (2025-11-12)
- [Feature] **HTML to Markdown Reverse Converter** - Added support for converting HTML content to markdown format.
  - Enables processing of HTML documentation sources
  - Integrates seamlessly with the transformer pipeline
  - Useful for converting web-based docs to markdown for further processing
  - By @Eric-Guo in PR #32.

## 0.11.0 (2025-11-03)
- [Feature] **Transform from URL** - The `transform` command now accepts a remote URL via `--url` and processes fetched content through the standard transformer pipeline.
  - Example: `llm-docs-builder transform --url https://example.com/docs/page.html`
  - Applies all configured transformations and output options identically to local files
  - By @Eric-Guo and @codex in PR #28.

## 0.10.0 (2025-10-27)
- [Feature] **llms.txt Specification Compliance** - Updated output format to fully comply with the llms.txt specification from llmstxt.org.
  - **Metadata Format**: Metadata now appears within the description field using parentheses and comma separators: `- [title](url): description (tokens:450, updated:2025-10-13, priority:high)`
  - **Optional Descriptions**: Parser now correctly handles links without descriptions: `- [title](url)` per spec
  - **Multi-Section Support**: Documents automatically organized into `Documentation`, `Examples`, and `Optional` sections based on priority
  - **Body Content Support**: Added optional `body` config parameter for custom content between description and sections
  - Priority-based categorization: 1-3 → Documentation, 4-5 → Examples, 6-7 → Optional
  - Empty sections are automatically omitted from output
  - Updated parser regex from `/^[-*]\s*\[([^\]]+)\]\(([^)]+)\):\s*(.*)$/m` to `/^[-*]\s*\[([^\]]+)\]\(([^)]+)\)(?::\s*([^\n]*))?$/` to make descriptions optional
  - Fixed multiline regex greedy matching issue that was capturing only one link per section
- [Test] Added comprehensive test suite for spec compliance (8 new parser tests, 7 new generator tests)
- [Docs] Updated README with multi-section organization examples and body content usage
- **Breaking Change**: Metadata format has changed from `tokens:450 updated:2025-10-13` to `(tokens:450, updated:2025-10-13)` for spec compliance

## 0.9.4 (2025-10-27)
- [Feature] **Auto-Exclude Hidden Directories** - Hidden directories (starting with `.`) are now automatically excluded by default to prevent noise from `.git`, `.lint`, `.github`, etc.
  - Adds `include_hidden: false` as default behavior
  - Set `include_hidden: true` in config to include hidden directories if needed
  - Uses `Find.prune` for efficient directory tree traversal
  - Prevents scanning of common directories like `.lint`, `.gh`, `.git`, `node_modules` (if hidden)
  - Fixed bug where root directory `.` was being pruned when used as docs_path
- [Fix] **Excludes Pattern Matching** - Fixed fnmatch pattern handling for better glob pattern support.
  - Fixed `**/.dir/**` patterns now correctly match root-level directories
  - Normalized patterns ending with `/**` to `/**/*` for proper fnmatch behavior
  - Handles `**/` prefix matching for zero-directory cases
  - Fixed relative path calculation to avoid "different prefix" errors
- [Test] Added unit tests for hidden directory exclusion feature (5 tests)
- [Test] Added integration tests for hidden directory behavior (3 tests)

## 0.9.3 (2025-10-27)
- [Fix] **Generate Command Excludes Support** - The `generate` command now properly respects the `excludes` configuration option to filter out files from llms.txt generation.
  - Added `should_exclude?` method to Generator class that matches files against glob patterns
  - Supports both simple patterns (e.g., `draft.md`) and glob patterns (e.g., `**/private/**`, `draft-*.md`)
  - Uses `File.fnmatch` with `FNM_PATHNAME` and `FNM_DOTMATCH` flags for proper pattern matching
  - Checks patterns against both absolute and relative paths from docs_path
  - Excludes configuration works consistently with bulk-transform command
- [Fix] **Token Count from Transformed Content** - Token counts in metadata now accurately reflect the actual content after applying transformations.
  - Token count is now calculated from transformed content when any transformation options are enabled
  - Adds `has_transformations?` helper method to detect if transformations are active
  - Ensures token metadata represents the actual size of processed content, not raw files
  - Falls back to raw content token count when no transformations are enabled
- [Fix] **Boolean Config Options** - Fixed config merging bug where explicitly setting transformation options to `false` in YAML was being overridden to `true`.
  - Updated `Config#merge_with_options` to properly handle `false` values for boolean options
  - Fixed the `|| true` pattern that was incorrectly treating `false` config values as falsy
  - Now correctly uses `!self['option'].nil?` check before falling back to defaults
  - Applies to all boolean transformation options: `remove_comments`, `normalize_whitespace`, `remove_badges`, `remove_frontmatter`
- [Test] Added comprehensive unit tests for excludes functionality in Generator
- [Test] Added integration tests for generate command with excludes and token counting

## 0.9.2 (2025-10-17)
- [Fix] Tackle one more block boundaries tracking edge-case.

## 0.9.1 (2025-10-17)
- [Fix] Fixed HeadingTransformer incorrectly treating hash symbols in code blocks as headings.
  - Now properly tracks code block boundaries (fenced with ``` or ~~~)
  - Fixed regex pattern from `/^```|^~~~/` to `/^(```|~~~)/` for correct operator precedence
  - Skips heading processing for lines inside code blocks
  - Prevents Ruby/Python/Shell comments from being interpreted as markdown headings
  - Added 5 comprehensive test cases covering multiple scenarios to prevent regression
  - Skips heading processing for lines inside code blocks
  - Prevents Ruby/Python/Shell comments from being interpreted as markdown headings
  - Added comprehensive test coverage for code block handling

## 0.9.0 (2025-10-17)
- [Feature] **No AI Version Detection** - The `compare` command now detects when websites don't serve AI-optimized versions.
  - Triggers when reduction is <5% (nearly identical content for human and AI User-Agents)
  - Displays prominent warning: "WARNING: NO DEDICATED AI VERSION DETECTED"
  - Shows potential savings estimates based on typical 83% reduction rate
  - Provides page-specific calculations (estimated token savings, potential size)
  - Includes implementation guide with actionable steps
  - Helps identify opportunities to optimize documentation
- [Enhancement] Updated `OutputFormatter#display_comparison_results` to include marketing message for unoptimized sites.
- [Enhancement] Added utility script `probe_karafka_simple.rb` for batch comparison testing.

## 0.8.2 (2025-10-17)
- [Fix] Fixed Docker workflow test to properly invoke help command (use `generate --help` instead of `--help`).

## 0.8.1 (2025-10-17)
- [Enhancement] Ship the docker container.

## 0.8.0 (2025-10-14)
- [Feature] **RAG Enhancement: Heading Normalization** - Transform headings to include hierarchical context for better RAG retrieval.
  - Adds parent context to H2-H6 headings (e.g., "Configuration / Consumer Settings / auto_offset_reset")
  - Makes each section self-contained when documents are chunked
  - Configurable separator (default: " / ")
  - Enable with `normalize_headings: true`
  - Perfect for vector databases and RAG systems
- [Feature] **RAG Enhancement: Enhanced llms.txt Metadata** - Generate enriched llms.txt files with machine-readable metadata.
  - Token counts per document (helps AI agents manage context windows)
  - Last modified timestamps (helps prefer recent docs)
  - Priority labels: high/medium/low (helps guide which docs to fetch first)
  - Optional compression ratios (shows optimization effectiveness)
  - Enable with `include_metadata: true`, `include_tokens: true`, `include_timestamps: true`, `include_priority: true`
- [Enhancement] Added `HeadingTransformer` class with comprehensive heading hierarchy tracking.
- [Enhancement] Added priority calculation in Generator (README=high, getting started=high, tutorials=medium, etc.).
- [Enhancement] Updated `Config#merge_with_options` to support all new RAG options.
- [Testing] Added 10 comprehensive tests for HeadingTransformer covering edge cases.
- [Testing] All 303 tests passing with 96.94% line coverage and 85.59% branch coverage.
- [Documentation] Added "RAG Enhancement Features" section to README with examples and use cases.
- [Documentation] Added detailed implementation guide in RAG_FEATURES.md.
- [Documentation] Added example RAG configuration in examples/rag-config.yml.

## 0.7.0 (2025-10-09)
- [Feature] **Advanced Token Optimization** - Added 8 new compression options to reduce token consumption:
  - `remove_code_examples`: Remove code blocks and inline code
  - `remove_images`: Remove all image syntax
  - `simplify_links`: Simplify verbose link text (e.g., "Click here to see the docs" → "docs")
  - `remove_blockquotes`: Remove blockquote formatting while preserving content
  - `generate_toc`: Generate table of contents from headings with anchor links
  - `custom_instruction`: Inject AI context messages at document top
  - `remove_stopwords`: Remove common stopwords from prose (preserves code blocks)
  - `remove_duplicates`: Remove duplicate paragraphs using fuzzy matching
- [Feature] **Compression Presets** - 6 built-in presets for easy usage:
  - `conservative`: 15-25% reduction (safest transformations)
  - `moderate`: 30-45% reduction (balanced approach)
  - `aggressive`: 50-70% reduction (maximum compression)
  - `documentation`: 35-50% reduction (preserves code examples)
  - `tutorial`: 20% reduction (minimal compression for learning materials)
  - `api_reference`: 40% reduction (optimized for API documentation)
- [Enhancement] **Refactored Architecture** - Split monolithic `MarkdownTransformer` into focused transformer classes following SRP:
  - `BaseTransformer`: Common interface for all transformers
  - `LinkTransformer`: Link expansion, URL conversion, link simplification
  - `ContentCleanupTransformer`: All removal operations
  - `EnhancementTransformer`: TOC generation and custom instructions
  - `WhitespaceTransformer`: Whitespace normalization
  - `MarkdownTransformer`: Pipeline orchestrator
- [Enhancement] Added `TextCompressor` class for advanced text compression (stopwords, duplicates).
- [Enhancement] Added `TokenEstimator` class for token count estimation.
- [Enhancement] Added `OutputFormatter` class for formatted output (extracted from CLI).
- [Enhancement] Added `CompressionPresets` class with preset configurations.
- [Enhancement] Custom instructions now adapt to blockquote removal setting (no blockquote format when `remove_blockquotes: true`).
- [Enhancement] Updated `Config#merge_with_options` to support all new compression options.
- [Testing] Added 20 new integration tests for compression features and presets.
- [Testing] Added automatic config file backup/restore in test suite to prevent interference.
- [Testing] All 110 tests passing with 79.44% code coverage.
- [Documentation] **Shortened README.md by 47%** (729 → 381 lines) while adding all new features.
- [Documentation] Added comprehensive compression examples and use cases.
- [Documentation] Added preset comparison table showing what each preset does.

## 0.6.0 (2025-10-09)
- [Breaking] **Project renamed from `llms-txt-ruby` to `llm-docs-builder`** to better reflect expanded functionality beyond just llms.txt generation.
  - Gem name: `llms-txt-ruby` → `llm-docs-builder`
  - Module name: `LlmsTxt` → `LlmDocsBuilder`
  - CLI command: `llms-txt` → `llm-docs-builder`
  - Config file: `llms-txt.yml` → `llm-docs-builder.yml`
  - Docker images: `mensfeld/llms-txt-ruby` → `mensfeld/llm-docs-builder`
  - Repository: `llms-txt-ruby` → `llm-docs-builder`
  - Updated all documentation, examples, and tests
- [Feature] Added Docker support for easy CLI usage without Ruby installation.
  - Multi-stage Dockerfile for minimal image size (~78MB)
  - Multi-architecture support (linux/amd64, linux/arm64)
  - Published to Docker Hub (`mensfeld/llm-docs-builder`) and GitHub Container Registry
  - GitHub Actions workflow for automated Docker builds and publishing
  - Comprehensive Docker usage documentation with examples for all commands
  - CI/CD integration examples (GitHub Actions, GitLab CI, Jenkins)
- [Feature] Added `compare` command to measure context window savings by comparing content sizes between human and AI versions.
  - Compare remote URL with different User-Agents (human browser vs AI bot)
  - Compare remote URL with local markdown file
  - Display reduction percentage, bytes saved, and compression factor
  - Support for custom User-Agents and verbose output
- [Enhancement] Added `Comparator` class with comprehensive specs for HTTP fetching and size comparison.
- [Enhancement] Added `-u/--url` and `-f/--file` CLI flags for compare command.
- [Security] Added redirect depth limiting (MAX_REDIRECTS = 10) to prevent infinite redirect loops.
- [Security] Added URL validation to reject non-HTTP/HTTPS schemes (prevents file://, javascript:, ftp://, etc.).
- [Security] Added URL format validation to ensure proper host and scheme presence.
- [Enhancement] Added verbose redirect logging to show redirect chains when --verbose flag is used.

## 0.2.0 (2025-10-07)
- [Breaking] Removed positional argument support for all CLI commands. All file paths must now be specified using flags:
  - `transform`: use `-d/--docs` flag instead of positional argument
  - `parse`: use `-d/--docs` flag instead of positional argument (defaults to `llms.txt` if not specified)
  - `validate`: use `-d/--docs` flag instead of positional argument (defaults to `llms.txt` if not specified)
- [Enhancement] Improved CLI consistency by requiring explicit flags for all file paths.
- [Enhancement] Added comprehensive CLI integration tests in `spec/integrations/` directory.
  - Each command has its own dedicated integration test file
  - Tests verify actual CLI binary execution, not just Ruby API
  - All tests (unit and integration) run together with `bin/rspecs`
- [Enhancement] Added convenient test runner script `bin/rspecs` for running all tests.
- [Enhancement] Added comprehensive YARD documentation to all CLI methods.
- [Enhancement] Resolved all RuboCop offenses (0 offenses detected).
- [Fix] Fixed validator bug where `each_value` was incorrectly called on Array.

## 0.1.3 (2025-10-07)
- [Fix] Fixed `transform` command to accept file path from `-d/--docs` flag in addition to positional arguments.

## 0.1.2 (2025-10-07)
- [Fix] Fixed CLI error handling to use correct `LlmsTxt::Errors::BaseError` instead of non-existent `LlmsTxt::Error`.
- [Enhancement] Extracted CLI class to `lib/llms_txt/cli.rb` for better testability.
- [Enhancement] Added comprehensive CLI error handling specs.

## 0.1.1 (2025-10-07)
- [Change] Updated repository metadata to use `master` branch instead of `main`.

## 0.1.0 (2025-10-07)
- [Feature] Generate `llms.txt` files from markdown documentation.
- [Feature] Transform individual markdown files to be AI-friendly.
- [Feature] Bulk transformation of entire documentation directories.
- [Feature] CLI with commands: `generate`, `transform`, `bulk-transform`, `parse`, `validate`.
- [Feature] Configuration file support (`llms-txt.yml`).
- [Feature] Automatic link expansion from relative to absolute URLs.
- [Feature] File prioritization (README first, then guides, APIs, etc.).
- [Feature] Exclusion patterns for bulk transformations.
- [Feature] Ruby API for programmatic usage.
