# frozen_string_literal: true

module AcceptLanguage
  # Parses an +Accept-Language+ field value (RFC 9110 Section 12.5.4) into the
  # ranges {Matcher} works with, as specified by Section 3 of
  # SPECIFICATION.md.
  #
  # The result maps each language range, lowercased, to
  # <tt>[quality, position]</tt>:
  #
  # - +quality+ is the qvalue as an Integer from 0 to 1000 (1000 when the
  #   weight is omitted), which keeps comparisons exact;
  # - +position+ is the zero-based index of the element in the field, the
  #   tie-breaker between ranges of equal quality.
  #
  # The field is handled as bytes. Invalid elements are ignored, and no String
  # makes the parser raise.
  #
  # @api private
  module Parser
    # A field longer than this is treated as absent.
    MAX_FIELD_BYTES = 4096

    # Only the first elements of a field are considered.
    MAX_ELEMENTS = 50

    # Quality of a range that carries no weight.
    DEFAULT_QUALITY = 1000

    # Separator of the elements of a field.
    SEPARATOR = ","

    # Decimal point of a qvalue.
    DOT = "."

    # Digit a qvalue is padded with, up to three decimals.
    DIGIT_ZERO = "0"

    # Error message raised when the field is neither a String nor +nil+.
    FIELD_TYPE_ERROR = "Field must be a String or nil"

    # An element made only of optional whitespace.
    EMPTY = /\A[\x20\t]*\z/

    # An element, in any letter case:
    #
    #   element        = OWS language-range [ OWS ";" OWS "q=" qvalue ] OWS
    #   language-range = (1*8ALPHA *("-" 1*8alphanum)) / "*"
    #   qvalue         = ( "0" [ "." 0*3DIGIT ] ) / ( "1" [ "." 0*3("0") ] )
    #   OWS            = *( SP / HTAB )
    ELEMENT = /
      \A [\x20\t]*
      (?<range> \* | [A-Za-z]{1,8} (?: - [A-Za-z0-9]{1,8} )* )
      (?: [\x20\t]* ; [\x20\t]* [Qq]= (?<qvalue> 0 (?: \. [0-9]{0,3} )? | 1 (?: \. 0{0,3} )? ) )?
      [\x20\t]* \z
    /x

    class << self
      # @param field [String, nil] the Accept-Language field value
      # @return [Hash{String => Array(Integer, Integer)}] the ranges of the
      #   field, each of them unique
      # @raise [TypeError] if +field+ is neither a String nor +nil+
      #
      # @example
      #   Parser.parse("da, en-GB;q=0.8, en;q=0.7")
      #   # => {"da" => [1000, 0], "en-gb" => [800, 1], "en" => [700, 2]}
      def parse(field)
        raise ::TypeError, FIELD_TYPE_ERROR unless field.nil? || field.is_a?(::String)

        elements(field).each_with_index.with_object({}) do |(element, position), ranges|
          range, qvalue = ELEMENT.match(element)&.captures
          next if range.nil?

          # Case conversion only ever sees a validated range: ASCII letters,
          # digits and hyphens, never the raw bytes sent by the client.
          weight = [quality(qvalue), position]
          ranges.merge!(range.downcase(:ascii) => weight) { |_range, current, candidate| retain(current, candidate) }
        end
      end

      private

      # The elements of a field that are considered. The field is copied as
      # bytes, so that text in a broken encoding cannot raise.
      def elements(field)
        return [] if field.nil? || field.bytesize > MAX_FIELD_BYTES

        field.b.split(SEPARATOR).grep_v(EMPTY).first(MAX_ELEMENTS)
      end

      # A validated qvalue as an Integer from 0 to 1000: "0.85" gives 850.
      def quality(qvalue)
        return DEFAULT_QUALITY if qvalue.nil?

        qvalue.delete(DOT).ljust(4, DIGIT_ZERO).to_i
      end

      # The occurrence retained for a range listed more than once: an
      # exclusion (quality 0) if there is one, otherwise the highest quality,
      # at its earliest position.
      def retain(current, candidate)
        return current if current.first.zero?
        return candidate if candidate.first.zero?

        candidate.first > current.first ? candidate : current
      end
    end
  end
end
