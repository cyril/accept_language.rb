# frozen_string_literal: true

module AcceptLanguage
  # Selects the best available language tag for the ranges of an
  # +Accept-Language+ field, as specified by Sections 4 and 5 of
  # SPECIFICATION.md.
  #
  # Every available tag is scored on its own, then the best score wins:
  #
  # 1. A range matches a tag it equals, or that it prefixes at a hyphen
  #    (Basic Filtering, RFC 4647 Section 3.3.1). <tt>*</tt> matches every
  #    tag.
  # 2. The quality of a tag is the quality of the longest range matching it.
  #    <tt>*</tt> is the shortest range, so it only speaks for the tags no
  #    other range matches.
  # 3. A tag is acceptable when a range matches it and its quality is
  #    positive.
  # 4. The rank of a tag is the lowest position among the ranges that match
  #    it and carry its quality.
  # 5. The acceptable tag with the highest quality wins. Ties go to the lowest
  #    rank, then to the earliest tag in the available list.
  #
  # The ranges of a field are unique, so the ranges matching a tag are found
  # by looking up the tag and each of its prefixes, without scanning them.
  #
  # @api private
  module Matcher
    # The range that matches every tag.
    WILDCARD = "*"

    # Separator of the subtags of a language tag.
    HYPHEN = "-"

    # Error message raised when the available language tags are not an Array.
    LANGTAGS_TYPE_ERROR = "Available language tags must be an Array"

    # Error message raised when an available language tag is neither a Symbol
    # nor a String.
    LANGTAG_TYPE_ERROR = "Language tag must be a Symbol or a String"

    class << self
      # @param ranges [Hash{String => Array(Integer, Integer)}] the ranges
      #   returned by {Parser.parse}
      # @param available_langtags [Array<Symbol, String>] the supported
      #   languages
      # @return [Symbol, String, nil] the best match, or +nil+
      # @raise [TypeError] if +available_langtags+ is not an Array of Symbols
      #   or Strings
      #
      # @example
      #   Matcher.call({"en" => [1000, 0], "fr" => [800, 1]}, %i[fr en])
      #   # => :en
      def call(ranges, available_langtags)
        raise ::TypeError, LANGTAGS_TYPE_ERROR unless available_langtags.is_a?(::Array)

        # Every tag is visited, so an invalid one raises whatever the ranges
        # are. The index makes each key unique: on a tie, the earliest tag in
        # the list wins.
        candidates = available_langtags.each_with_index.filter_map do |langtag, index|
          quality, priority = score(ranges, normalize(langtag))
          [[quality, priority, -index], langtag] unless quality.nil?
        end

        candidates.max_by(&:first)&.last
      end

      private

      # The form of a tag used for matching: its bytes, lowercased. Like the
      # field, a tag is handled as bytes, so that no encoding can raise.
      def normalize(langtag)
        raise ::TypeError, LANGTAG_TYPE_ERROR unless langtag.is_a?(::Symbol) || langtag.is_a?(::String)

        langtag.to_s.b.downcase(:ascii)
      end

      # The score of a tag is <tt>[quality, -rank]</tt>, so that the best
      # score is the greatest. An unacceptable tag has no score.
      def score(ranges, tag)
        weights = matching(ranges, tag)
        quality = weights.first&.first
        return if quality.nil? || quality.zero?

        rank = weights.filter_map { |range_quality, position| position if range_quality == quality }.min
        [quality, -rank]
      end

      # The weights of the ranges matching a tag, longest range first. The
      # wildcard is one of them only when no other range matches.
      def matching(ranges, tag)
        weights = prefixes(tag).filter_map { |prefix| ranges[prefix] }
        weights.empty? ? [ranges[WILDCARD]].compact : weights
      end

      # The tag and its prefixes ending before a hyphen, longest first:
      # "zh-hant-tw" gives ["zh-hant-tw", "zh-hant", "zh"]. These are the
      # only ranges that can match the tag.
      def prefixes(tag)
        subtags = tag.split(HYPHEN, -1)
        subtags.size.downto(1).map { |size| subtags.first(size).join(HYPHEN) }
      end
    end
  end
end
