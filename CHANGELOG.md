# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [3.0.0] - 2026-12-03

This release aligns the library with its
[Elixir counterpart](https://github.com/cyril/accept_language.ex): both now
implement the same [specification](SPECIFICATION.md) and pass the same test
vectors.

### Added

- `AcceptLanguage.negotiate(field, available_langtags)`, the single entry
  point of the library. It takes the header value (or `nil`) and an Array of
  Symbols or Strings, and returns the best match, exactly as it was given, or
  `nil`. It raises `TypeError` when the header is neither a String nor `nil`,
  or when the available languages are not an Array of Symbols or Strings.
- Available language tags can be Strings as well as Symbols (2.x accepted
  Symbols only), and both can be mixed.
- Two limits bound the work done for a header sent by a client: a field longer
  than 4096 bytes is treated as absent, and only the first 50 elements of a
  field are considered. A header of 1 MB used to take seconds to process.
- `SPECIFICATION.md`, the normative description of the behavior, and
  `spec/vectors.tsv`, the test vectors shared by every implementation.
- This changelog.

### Removed

- **Breaking**: support for Ruby 3.2, which reached its end of life and no
  longer receives security fixes. Ruby 3.3 or later is required.
- **Breaking**: `AcceptLanguage.parse` and `AcceptLanguage::Parser#match`.
  Replace `AcceptLanguage.parse(header).match(*locales)` with
  `AcceptLanguage.negotiate(header, locales)`.
- **Breaking**: `AcceptLanguage::Parser`, `AcceptLanguage::Matcher`, their
  constants and `Parser#languages_range` are no longer part of the public
  interface. Both modules are private constants.

### Changed

- **Breaking**: when several ranges match an available tag, the longest one
  now decides the tag's q-value (the rule of RFC 2616 Section 14.4, dropped
  without replacement by later HTTP revisions). Previously exclusions were
  applied by prefix before any matching, and a less specific range could
  promote a more specific tag. Results change only when a header lists a range
  and one of its prefixes with different q-values, for example:
  - `"en-US, en;q=0"` with `%i[en-US]` now returns `:"en-US"` (was `nil`)
  - `"en;q=0.9, en-US;q=0.5"` with `%i[en-US en-GB]` now returns `:"en-GB"`
    (was `:"en-US"`)

  Ties on equal q-values are still broken by declaration order, measured at
  the earliest range that matches the tag with its q-value.
- **Breaking**: a range listed more than once now has a specified meaning: an
  exclusion (`q=0`) wins over any other occurrence, otherwise the highest
  q-value is retained. Previously the last occurrence replaced the others:
  `"en;q=0, fr, en"` with `%i[en fr]` now returns `:fr` (was `:en`).
- **Breaking**: whitespace is accepted only where the grammar allows it,
  around `,` and `;`. Previously every space was removed before parsing, so
  `e n` was read as `en`. Such elements are now ignored.
- **Breaking**: an element with an empty q-value (`en;q=`) is ignored; it was
  read as `en` with a q-value of 1. An element with more than one weight
  (`en;q=0.8;q=0.1`) is ignored; its first weight was used.
- A horizontal tab is accepted wherever a space is, as RFC 9110 Section 5.6.3
  requires. Previously an element next to a tab was ignored.
- Quality values with a trailing dot and no digits (`q=0.`, `q=1.`) are now
  accepted, as allowed by the `0*3DIGIT` production in RFC 9110 Section 12.4.2.
- The implementation was rewritten for simplicity: the parser returns a Hash
  of unique ranges, and the matcher looks up each available tag and its
  prefixes in that Hash instead of scanning the ranges.
- Documentation references updated to RFC 9110, which obsoletes RFC 7231.

### Fixed

- A header that is not valid in its encoding (such as a UTF-8 String holding
  the byte `0xFF`) raised `ArgumentError`. The field is now handled as bytes,
  and no String makes negotiation raise.
- Case was folded with Unicode rules, so a non-ASCII character could be read
  as an ASCII letter (U+212A KELVIN SIGN as `k`). Only ASCII letters are
  lowercased now, in the header and in the available tags, which are both
  handled as bytes. In the header, case conversion is applied to the ranges
  that passed validation, never to the raw bytes sent by the client.
- The documentation stated that parser instances were frozen; they were not.
  The library no longer has any instance or state.
- The README example on variant subtags (`"de-1996, de;q=0.9"`) suggested
  that `de-1996` matches `de-CH-1996`. It does not under Basic Filtering; the
  example has been replaced.

## Earlier versions

See the [tags](https://github.com/cyril/accept_language.rb/tags) of the
repository.

[3.0.0]: https://github.com/cyril/accept_language.rb/compare/v2.2.0...v3.0.0
