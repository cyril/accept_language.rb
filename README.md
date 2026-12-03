# AcceptLanguage

[![Version](https://img.shields.io/github/v/tag/cyril/accept_language.rb?label=Version&logo=github)](https://github.com/cyril/accept_language.rb/tags)
[![Yard documentation](https://img.shields.io/badge/Yard-documentation-blue.svg?logo=github)](https://rubydoc.info/github/cyril/accept_language.rb/main)
![Ruby](https://github.com/cyril/accept_language.rb/actions/workflows/ruby.yml/badge.svg?branch=main)
![RuboCop](https://github.com/cyril/accept_language.rb/actions/workflows/rubocop.yml/badge.svg?branch=main)
[![License](https://img.shields.io/github/license/cyril/accept_language.rb?label=License&logo=github)](https://github.com/cyril/accept_language.rb/raw/main/LICENSE.md)

A lightweight, thread-safe Ruby library for parsing the `Accept-Language` HTTP header field.

This implementation conforms to:

- [RFC 9110 Section 12.5.4](https://www.rfc-editor.org/rfc/rfc9110#section-12.5.4) — Accept-Language header field definition
- [RFC 9110 Section 12.4.2](https://www.rfc-editor.org/rfc/rfc9110#section-12.4.2) — Quality values syntax
- [RFC 4647 Section 3.3.1](https://www.rfc-editor.org/rfc/rfc4647#section-3.3.1) — Basic Filtering matching scheme
- [BCP 47](https://www.rfc-editor.org/info/bcp47) — Tags for Identifying Languages

Its behavior is defined by a [specification](SPECIFICATION.md) and a set of test vectors shared with the [Elixir implementation](https://github.com/cyril/accept_language.ex): both return the same result for the same input.

## Installation

```ruby
gem "accept_language", "~> 3.0"
```

Ruby 3.3 or later is required.

Version 3 replaces `AcceptLanguage.parse(header).match(*locales)` with `AcceptLanguage.negotiate(header, locales)`. See [Upgrading from 2.x](#upgrading-from-2x).

## Usage

`AcceptLanguage.negotiate` takes the value of the header and the languages your application supports. It returns the supported language the user prefers, or `nil` when none is acceptable:

```ruby
AcceptLanguage.negotiate("da, en-GB;q=0.8, en;q=0.7", %i[en da])
# => :da

AcceptLanguage.negotiate("da, en-GB;q=0.8, en;q=0.7", %i[fr de])
# => nil

AcceptLanguage.negotiate(nil, %i[en da]) || :en
# => :en  (no header: fall back to a default)
```

The supported languages are an Array of Symbols or Strings, such as `I18n.available_locales`. The result is one of them, exactly as given:

```ruby
AcceptLanguage.negotiate("da, en-GB;q=0.8, en;q=0.7", %w[en da])
# => "da"
```

The library keeps no state and is safe to call from any thread. No part of the header is ever turned into a Symbol.

## Behavior

### Quality values

Quality values (q-values) indicate relative preference, ranging from `0` (not acceptable) to `1` (most preferred). When omitted, the default is `1`.

```ruby
AcceptLanguage.negotiate("da, en-GB;q=0.8, en;q=0.7", %i[en da])
# => :da       (q=1 beats q=0.8)

AcceptLanguage.negotiate("da, en-GB;q=0.8, en;q=0.7", %i[en en-GB])
# => :"en-GB"  (q=0.8 beats q=0.7)
```

Per RFC 9110 Section 12.4.2, a q-value has at most three decimal places: `0`, `0.7`, `0.85`, `1.000`. A trailing dot without digits (`0.`, `1.`) is allowed by the grammar and accepted.

### Basic Filtering

A language range matches a language tag if, in a case-insensitive comparison, it exactly equals the tag, or if it exactly equals a prefix of the tag such that the first character following the prefix is `-` (RFC 4647 Section 3.3.1).

```ruby
AcceptLanguage.negotiate("zh", %i[zh-TW])
# => :"zh-TW"  ("zh" matches "zh-TW")

AcceptLanguage.negotiate("zh", %i[zhx])
# => nil  ("zh" does not match "zhx", a different language)

AcceptLanguage.negotiate("zh-TW", %i[zh])
# => nil  (a specific range does not match a less specific tag)

AcceptLanguage.negotiate("de-de", %i[de-DE-1996])
# => :"de-DE-1996"

AcceptLanguage.negotiate("de-de", %i[de-Latn-DE])
# => nil  ("de-de" is not a prefix of "de-Latn-DE")
```

### Longest match

When several ranges match the same tag, the longest one decides the tag's q-value, so that a specific range overrides a general one.

```ruby
AcceptLanguage.negotiate("en-US, en;q=0", %i[en-GB en-US])
# => :"en-US"  ("en-US" takes q=1 from its own range, "en-GB" takes q=0 from "en")

AcceptLanguage.negotiate("en;q=0.9, en-US;q=0.5", %i[en-US en-GB])
# => :"en-GB"  ("en-US" takes q=0.5 from its own range, "en-GB" takes q=0.9 from "en")
```

This is the rule RFC 2616 Section 14.4 spelled out ("the quality value of the longest language-range in the field that matches the language-tag"). Later revisions of HTTP dropped the sentence without replacing it.

### Wildcards

The wildcard `*` matches every tag and counts as the shortest range: it only speaks for the tags no other range matches.

```ruby
AcceptLanguage.negotiate("de, *;q=0.5", %i[ja])
# => :ja  (matched by the wildcard)

AcceptLanguage.negotiate("de, *;q=0.5", %i[ja de])
# => :de  ("de" has q=1, "ja" has q=0.5)
```

### Exclusions

A q-value of `0` marks a language as not acceptable. It applies to the tags the range matches, unless a longer range claims them (see [Longest match](#longest-match)).

```ruby
AcceptLanguage.negotiate("*, en;q=0", %i[en en-GB])
# => nil  (English is excluded, with its variants)

AcceptLanguage.negotiate("*, en;q=0", %i[en ja])
# => :ja

AcceptLanguage.negotiate("*, en;q=0, en-GB", %i[en en-GB])
# => :"en-GB"  ("en-GB" is the longest match and takes q=1)
```

### Ties

Among acceptable tags, the highest q-value wins. When several tags share it, the one whose range comes first in the header wins:

```ruby
AcceptLanguage.negotiate("en;q=0.8, fr;q=0.8", %i[fr en])
# => :en  (declared first)

AcceptLanguage.negotiate("fr;q=0.8, en;q=0.8", %i[en fr])
# => :fr  (declared first)
```

A tag is ranked by the earliest range that matches it with its q-value, so adding a more specific range for a language the header already prefers never demotes that language. If a tie remains, the order of the available languages decides:

```ruby
AcceptLanguage.negotiate("en, fr, en-US", %i[fr en-US])
# => :"en-US"  (q=1 was stated for "en-US" by "en", first in the header)

AcceptLanguage.negotiate("en", %i[en-GB en-US])
# => :"en-GB"  (same range, same q-value: first available)
```

### Case insensitivity

Matching ignores case, and the result keeps the case of the available tag:

```ruby
AcceptLanguage.negotiate("EN-GB", %i[en-gb])
# => :"en-gb"

AcceptLanguage.negotiate("en-gb", %w[EN-GB])
# => "EN-GB"
```

### Repeated ranges

HTTP gives no meaning to a range listed more than once. A single occurrence is retained: an exclusion (`q=0`) if there is one, otherwise the highest q-value.

```ruby
AcceptLanguage.negotiate("en;q=0, fr, en", %i[en fr])
# => :fr  (the exclusion of "en" wins)

AcceptLanguage.negotiate("en;q=0.5, fr;q=0.8, en;q=0.9", %i[en fr])
# => :en  ("en" is considered at q=0.9)

AcceptLanguage.negotiate("*, *;q=0", %i[fr])
# => nil
```

### Malformed elements

The header comes from the client and is handled as untrusted bytes, whatever the encoding of the String. An element that does not follow the grammar is ignored, and the rest of the header is still used. This is the case when:

- its language range is not a valid basic language range (`en_US`, `123`, `toolongprimary`, any non-ASCII character)
- its q-value is out of range, has more than three decimals, or is abbreviated (`1.5`, `0.1234`, `.5`)
- its q-value is empty (`en;q=`), or it carries anything but a single weight (`en;q=0.8;q=0.1`, `en;level=1`)
- it contains whitespace where the grammar allows none (`e n`, `en;q= 0.8`); spaces and tabs are only allowed around `,` and `;`

```ruby
AcceptLanguage.negotiate("en;q=, fr;q=0.5", %i[en fr])
# => :fr  ("en;q=" is ignored; it does not default to q=1)
```

### Limits

Two limits bound the work done for a single header. They are far above legitimate usage (browsers send 2 to 10 ranges in under 200 bytes):

- a header longer than 4096 bytes is treated as absent, and `negotiate` returns `nil`
- only the first 50 elements of a header are considered

### BCP 47 language tags

Script, region and variant subtags are supported:

```ruby
# Script subtags
AcceptLanguage.negotiate("zh-Hant, zh-Hans;q=0.9", %i[zh-Hans-CN zh-Hant-TW])
# => :"zh-Hant-TW"

# Variant subtags
AcceptLanguage.negotiate("de-CH-1996, de-CH;q=0.9", %i[de-CH de-CH-1996])
# => :"de-CH-1996"
```

The available tags are not validated: they are compared as they are. A tag such as `:pt_BR`, which no language range can equal or prefix, can only be matched by `*`.

### Errors

The arguments are checked on every call, including when the header is `nil`, so that a misuse shows up on the first request. `negotiate` raises `TypeError` when the header is neither a String nor `nil`, or when the available languages are not an Array of Symbols or Strings.

## Integration examples

### Rack

```ruby
# config.ru
class LocaleMiddleware
  def initialize(app, available_locales:, default_locale:)
    @app = app
    @available_locales = available_locales
    @default_locale = default_locale
  end

  def call(env)
    header = env["HTTP_ACCEPT_LANGUAGE"]
    env["rack.locale"] = AcceptLanguage.negotiate(header, @available_locales) || @default_locale
    @app.call(env)
  end
end
```

### Ruby on Rails

```ruby
# app/controllers/application_controller.rb
class ApplicationController < ActionController::Base
  before_action :best_locale_from_request!

  def best_locale_from_request!
    I18n.locale = best_locale_from_request
  end

  def best_locale_from_request
    # HTTP_ACCEPT_LANGUAGE is the standardized key for the Accept-Language header in Rack/Rails.
    # Its value is nil when the request has no such header.
    header = request.headers["HTTP_ACCEPT_LANGUAGE"]

    # If the server cannot serve any matching language,
    # it can theoretically send back a 406 (Not Acceptable) error code.
    # But, for a better user experience, this is rarely done and more
    # common way is to ignore the Accept-Language header in this case.
    AcceptLanguage.negotiate(header, I18n.available_locales) || I18n.default_locale
  end
end
```

## Upgrading from 2.x

Replace the two-step call with a single one, and pass the available languages as an Array:

```ruby
# 2.x
AcceptLanguage.parse(header).match(*I18n.available_locales)

# 3.x
AcceptLanguage.negotiate(header, I18n.available_locales)
```

`AcceptLanguage.parse`, `AcceptLanguage::Parser` and `AcceptLanguage::Matcher` are no longer part of the public interface.

A few results change, all of them for headers that browsers do not send by default. The [changelog](CHANGELOG.md) lists them; the main ones are:

- a specific range now overrides a general one: `en-US, en;q=0` accepts `en-US` (it accepted no English at all)
- `en;q=` is ignored (it was read as `en`), and so is `e n` (it was read as `en`)
- a tab is accepted wherever a space is (the element next to it was ignored)
- a header longer than 4096 bytes is treated as absent, and elements after the 50th are ignored

## Standards compliance

### Supported specifications

| Specification | Description | Status |
|---------------|-------------|--------|
| RFC 9110 §12.5.4 | Accept-Language header field | ✅ Supported |
| RFC 9110 §12.4.2 | Quality values (qvalues) | ✅ Supported |
| RFC 9110 §5.6.3 | Optional whitespace (OWS) | ✅ Supported |
| RFC 4647 §2.1 | Basic Language Range syntax | ✅ Supported |
| RFC 4647 §3.3.1 | Basic Filtering scheme | ✅ Supported |
| RFC 2616 §14.4 | Longest matching range decides a tag's q-value | ✅ Followed (the rule was dropped from later HTTP revisions without replacement) |
| BCP 47 | Language tag structure | ✅ Supported |

RFC 9110 obsoletes [RFC 7231](https://www.rfc-editor.org/rfc/rfc7231), which itself obsoleted [RFC 2616](https://www.rfc-editor.org/rfc/rfc2616). The header syntax is unchanged across these revisions.

### Not implemented

| Specification | Description | Reason |
|---------------|-------------|--------|
| RFC 4647 §2.2 | Extended Language Range | Not used by HTTP |
| RFC 4647 §3.3.2 | Extended Filtering | Not used by HTTP |
| RFC 4647 §3.4 | Lookup scheme | Design choice — Basic Filtering is the scheme HTTP has always described |

## Documentation

- [API documentation](https://rubydoc.info/github/cyril/accept_language.rb/main)
- [Specification](SPECIFICATION.md) and [test vectors](spec/vectors.tsv) shared with the Elixir implementation
- [RFC 9110 — HTTP Semantics](https://www.rfc-editor.org/rfc/rfc9110)
- [RFC 4647 — Matching of Language Tags](https://www.rfc-editor.org/rfc/rfc4647)
- [BCP 47 — Tags for Identifying Languages](https://www.rfc-editor.org/info/bcp47)

## See also

- [accept_language.ex](https://github.com/cyril/accept_language.ex) — Elixir equivalent of this library

## Versioning

This library follows [Semantic Versioning 2.0](https://semver.org/).

## License

Available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).
