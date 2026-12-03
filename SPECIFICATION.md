# Accept-Language negotiation: shared specification

This document specifies the behavior shared by the implementations of
`accept_language` ([Elixir](https://github.com/cyril/accept_language.ex),
[Ruby](https://github.com/cyril/accept_language.rb)). Given the same input,
every implementation returns the same result. The file `vectors.tsv` that
ships next to each test suite is the executable form of this document, and it
is byte-for-byte identical in every implementation.

The key words "MUST", "MUST NOT" and "MAY" are to be interpreted as described
in [RFC 2119](https://www.rfc-editor.org/rfc/rfc2119).

## 1. Interface

An implementation exposes a single pure function:

    negotiate(field, available) -> tag | none

- `field` is the value of the `Accept-Language` header field, or the absence
  of that field.
- `available` is the ordered list of language tags the application supports,
  each in a representation that is idiomatic for the host language.
- The result is one element of `available`, exactly as it was provided, or
  the host language's representation of "no result".

Arguments of the wrong type are programming errors. An implementation MUST
report them with the exception that is idiomatic for the host language, and
MUST do so whatever the value of `field`, so that a misuse surfaces on the
first call rather than on the first call that carries a header.

Language tags in `available` are not validated: they are compared as they
are (Section 4). Like the field, they are handled as bytes, and no tag of a
valid type makes negotiation fail.

## 2. Limits

Two limits bound the work done on behalf of a remote client:

| Limit | Value | Effect when exceeded |
|-------|-------|----------------------|
| Field size | 4096 bytes | The field is treated as absent |
| Elements | 50 | Elements after the 50th are discarded |

## 3. Parsing

The field is processed as a sequence of bytes. It is never decoded as text in
any character encoding, and parsing MUST NOT fail for any byte sequence.

1. If the field is absent, or longer than 4096 bytes, there are no ranges.
2. The field is split on `,`. Elements that are empty or made only of
   optional whitespace are dropped
   ([RFC 9110 Section 5.6.1.2](https://www.rfc-editor.org/rfc/rfc9110#section-5.6.1.2)).
   Of the remaining elements, only the first 50 are considered. Their
   zero-based index is their *position*.
3. Each considered element is matched, case-insensitively, against:

       element        = OWS language-range [ OWS ";" OWS "q=" qvalue ] OWS
       language-range = ( 1*8ALPHA *( "-" 1*8alphanum ) ) / "*"
       alphanum       = ALPHA / DIGIT
       qvalue         = ( "0" [ "." 0*3DIGIT ] ) / ( "1" [ "." 0*3("0") ] )
       OWS            = *( SP / HTAB )

   (`element` is `language-range [ weight ]` from
   [RFC 9110 Section 12.5.4](https://www.rfc-editor.org/rfc/rfc9110#section-12.5.4)
   with the list whitespace of Section 5.6.1; `language-range` is from
   [RFC 4647 Section 2.1](https://www.rfc-editor.org/rfc/rfc4647#section-2.1);
   `qvalue` is from
   [RFC 9110 Section 12.4.2](https://www.rfc-editor.org/rfc/rfc9110#section-12.4.2);
   `OWS` is from
   [RFC 9110 Section 5.6.3](https://www.rfc-editor.org/rfc/rfc9110#section-5.6.3).)

   An element that does not match is ignored. It keeps its position: an
   invalid element still counts toward the limit of 50.
4. A valid element yields a *range*: its language range lowercased (ASCII
   only), its *quality* (the qvalue multiplied by 1000, as an integer from 0
   to 1000; 1000 when the weight is omitted), and its position.
5. When the same range occurs more than once, a single occurrence is
   retained:
   - an occurrence with quality 0, if there is one;
   - otherwise the occurrence with the highest quality, the earliest one if
     several share it.

After parsing, each range is therefore unique.

## 4. Matching

Matching is case-insensitive: each available tag is lowercased (ASCII only)
before it is compared.

1. A range other than `*` *matches* a tag when it equals the tag, or when it
   equals a prefix of the tag such that the first character following the
   prefix is `-`. This is Basic Filtering
   ([RFC 4647 Section 3.3.1](https://www.rfc-editor.org/rfc/rfc4647#section-3.3.1)).
   The range `*` matches every tag.
2. The *quality of a tag* is the quality of the longest range that matches
   it. The range `*` is shorter than every other range.
3. A tag is *acceptable* when at least one range matches it and its quality
   is greater than 0
   ([RFC 9110 Sections 12.4.2 and 12.4.3](https://www.rfc-editor.org/rfc/rfc9110#section-12.4.2):
   a quality of 0 means "not acceptable", and without a wildcard the values
   that the field does not mention are unacceptable).
4. The *rank of an acceptable tag* is the lowest position among the ranges
   that match it and carry its quality. The range `*` takes part in this only
   when no other range matches the tag.

## 5. Selection

The result is the acceptable tag with the highest quality. Ties are broken by
the lowest rank, then by the earliest place in `available`. When no tag is
acceptable, there is no result.

## 6. Rationale

- **Absent field.** A request without the field expresses no preference
  ([RFC 9110 Section 12.4.1](https://www.rfc-editor.org/rfc/rfc9110#section-12.4.1)).
  Returning no result, rather than the first available tag, leaves the choice
  of the default language to the caller. A caller that receives the field on
  several lines joins them with commas before negotiating
  ([RFC 9110 Section 5.3](https://www.rfc-editor.org/rfc/rfc9110#section-5.3)).
- **Longest match.** [RFC 2616 Section 14.4](https://www.rfc-editor.org/rfc/rfc2616#section-14.4)
  assigned to a tag "the quality value of the longest language-range in the
  field that matches the language-tag". RFC 7231 and RFC 9110 dropped that
  sentence and refer to RFC 4647 instead, which defines which ranges match a
  tag but not how to weight a tag matched by several ranges. RFC 9110 notes
  that Basic Filtering is identical to the scheme of RFC 2616 Section 14.4.
  Keeping the longest-match rule is the only reading under which
  `en-US, en;q=0` means "American English, and no other English".
- **Wildcard.** Counting `*` as the shortest range gives it the HTTP meaning
  recalled by RFC 4647 Section 3.3.1 (it matches the tags no other range
  matches) without a special case.
- **Rank.** RFC 9110 leaves the order of equally weighted ranges without
  meaning, and warns that it cannot be relied upon. Declaration order is
  nonetheless what most senders intend. Ranking a tag by the earliest
  matching range that carries its quality keeps negotiation monotonic: adding
  `en-US` to a header that already prefers `en` never makes `en-US` lose a
  tie it was winning.
- **Duplicates.** HTTP gives no meaning to a range listed twice. Letting an
  exclusion win is the conservative choice: a language the sender refused
  once is never served.
- **Strict whitespace.** Whitespace is accepted exactly where the grammar
  allows it. `e n` is not a spelling of `en`.
- **Bytes.** Every valid field is ASCII. Working on bytes keeps case
  conversion from mapping a non-ASCII character to an ASCII letter (U+212A
  KELVIN SIGN lowercases to `k`), and keeps malformed text from raising.
- **Not implemented.** Extended language ranges and Extended Filtering
  (RFC 4647 Sections 2.2 and 3.3.2) are not used by HTTP. The Lookup scheme
  (RFC 4647 Section 3.4) returns a single best tag by truncating the range;
  Basic Filtering is the scheme HTTP has always described.

## 7. Test vectors

`vectors.tsv` holds one vector per line, as three columns separated by a
single horizontal tab:

    field <TAB> available <TAB> expected

- `field` is the header field value. The two characters `\t` stand for a
  horizontal tab. Leading and trailing spaces are significant.
- `available` is the list of available tags, separated by single spaces. It
  may be empty.
- `expected` is the expected result, or `-` when there is none.

Lines that are empty or start with `#` are ignored. The file is UTF-8.

Behaviors that cannot be written in this format (an absent field, the two
limits, bytes that are not valid UTF-8, argument types) are covered by each
implementation's own test suite.
