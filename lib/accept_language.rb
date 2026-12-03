# frozen_string_literal: true

require_relative "accept_language/matcher"
require_relative "accept_language/parser"

# Negotiates a language from the +Accept-Language+ HTTP header field
# ({RFC 9110 Section 12.5.4}[https://www.rfc-editor.org/rfc/rfc9110#section-12.5.4]).
#
# {AcceptLanguage.negotiate} takes the value of the header and the languages
# your application supports, and returns the supported language the user
# prefers:
#
#   AcceptLanguage.negotiate("da, en-GB;q=0.8, en;q=0.7", %i[en da])
#   # => :da
#
#   AcceptLanguage.negotiate("da, en-GB;q=0.8, en;q=0.7", %w[en fr])
#   # => "en"
#
#   AcceptLanguage.negotiate("ja, zh;q=0.9", %i[en fr])
#   # => nil
#
# The library has no dependencies, keeps no state, and never turns a part of
# the header into a Symbol. It is safe to call from any thread.
#
# == Rules
#
# [Matching]
#   A language range matches a tag it equals, or that it prefixes at a
#   hyphen: +en+ matches +en+ and +en-US+, not +eng+ (Basic Filtering,
#   {RFC 4647 Section 3.3.1}[https://www.rfc-editor.org/rfc/rfc4647#section-3.3.1]).
#   The comparison ignores case. <tt>*</tt> matches every tag.
# [Quality]
#   When several ranges match a tag, the longest one decides its quality
#   value, so that a specific range overrides a general one. <tt>*</tt> is the
#   shortest range.
# [Exclusion]
#   A tag with a quality of +0+, or that no range matches, is never returned.
# [Selection]
#   The tag with the highest quality wins. Ties go to the range declared
#   first in the header, then to the tag listed first in the available
#   languages.
#
# For example:
#
#   AcceptLanguage.negotiate("en-US, en;q=0", %i[en-GB en-US])
#   # => :"en-US"
#
#   AcceptLanguage.negotiate("*, en;q=0", %i[en fr])
#   # => :fr
#
#   AcceptLanguage.negotiate("fr;q=0.8, en;q=0.8", %i[en fr])
#   # => :fr
#
# == Robustness
#
# The header is sent by the client, so it is handled as untrusted bytes:
#
# - an element that does not follow the grammar (an invalid range, an invalid
#   quality value, whitespace where none is allowed) is ignored, and the rest
#   of the header is still used;
# - a header longer than 4096 bytes is treated as absent;
# - only the first 50 elements of a header are considered.
#
# The complete behavior, including repeated ranges and the exact tie-breaking
# rule, is defined in the
# {specification}[https://github.com/cyril/accept_language.rb/blob/main/SPECIFICATION.md]
# shared with the
# {Elixir implementation}[https://github.com/cyril/accept_language.ex].
module AcceptLanguage
  private_constant :Matcher, :Parser

  # Returns the element of +available_langtags+ that best matches the
  # +Accept-Language+ header value +field+, or +nil+ when none is acceptable.
  #
  # The arguments are checked on every call, including when +field+ is +nil+,
  # so that a misuse shows up on the first request.
  #
  # @param field [String, nil] the value of the header, or +nil+ when the
  #   request has none. With Rack, that is <tt>env["HTTP_ACCEPT_LANGUAGE"]</tt>.
  # @param available_langtags [Array<Symbol, String>] the languages the
  #   application supports, such as +I18n.available_locales+
  #
  # @return [Symbol, String, nil] one of the elements of +available_langtags+,
  #   exactly as given, or +nil+
  #
  # @raise [TypeError] if +field+ is neither a String nor +nil+
  # @raise [TypeError] if +available_langtags+ is not an Array of Symbols or
  #   Strings
  #
  # @example The result keeps the case of the available tag
  #   AcceptLanguage.negotiate("EN-gb", %i[en-GB fr])
  #   # => :"en-GB"
  #
  # @example A specific range is preferred to a general one
  #   AcceptLanguage.negotiate("fr-CH, fr;q=0.9", %i[fr fr-CH])
  #   # => :"fr-CH"
  #
  # @example The wildcard matches any other language
  #   AcceptLanguage.negotiate("de, *;q=0.5", %i[ja])
  #   # => :ja
  #
  # @example Falling back to a default language
  #   AcceptLanguage.negotiate(nil, %i[en fr]) || :en
  #   # => :en
  def self.negotiate(field, available_langtags)
    Matcher.call(Parser.parse(field), available_langtags)
  end
end
