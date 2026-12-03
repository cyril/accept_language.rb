#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "spec_helper"
require_relative File.join("..", "lib", "accept_language")

# The negotiation rules are covered by the test vectors shared with the other
# implementations (see Section 7 of SPECIFICATION.md). The rest of this file
# covers what the vectors cannot express: an absent field, argument types, the
# two limits, and bytes that are not text.
RSpec.describe AcceptLanguage do
  describe ".negotiate" do
    context "with the shared test vectors" do
      vectors = File.readlines(File.join(__dir__, "vectors.tsv"), chomp: true, encoding: "UTF-8").each_with_index.filter_map do |line, index|
        next if line.empty? || line.start_with?("#")

        field, available, expected = line.split("\t", -1)

        [index + 1, field.gsub("\\t", "\t"), available.split, (expected unless expected == "-")]
      end

      vectors.each do |number, field, available, expected|
        it "returns #{expected.inspect} for line #{number} with Strings: #{field.inspect}" do
          expect(described_class.negotiate(field, available)).to eq expected
        end

        it "returns #{expected.inspect} for line #{number} with Symbols: #{field.inspect}" do
          expect(described_class.negotiate(field, available.map(&:to_sym))).to be expected&.to_sym
        end
      end
    end

    context "with an absent field" do
      it "returns nil" do
        expect(described_class.negotiate(nil, %i[en fr])).to be_nil
      end

      it "returns nil without available tags" do
        expect(described_class.negotiate(nil, [])).to be_nil
      end
    end

    context "with a matching tag" do
      it "returns the available Symbol itself" do
        expect(described_class.negotiate("en-gb", %i[en-GB])).to be :"en-GB"
      end

      it "returns the available String itself" do
        available = %w[fr en-GB]

        expect(described_class.negotiate("en-gb", available)).to be available.last
      end

      it "accepts Symbols and Strings together" do
        expect(described_class.negotiate("fr, en;q=0.5", [:en, "fr"])).to eq "fr"
      end

      it "returns the first of two spellings of the same tag" do
        expect(described_class.negotiate("en", ["en", :en])).to eq "en"
      end

      it "keeps the case of the available tag" do
        expect(described_class.negotiate("EN-GB", %i[en-gb])).to be :"en-gb"
      end

      it "reads a frozen field" do
        expect(described_class.negotiate("EN, FR;Q=0.5", %i[fr en])).to be :en
      end

      it "leaves the field untouched" do
        field = +"EN, FR;Q=0.5"
        described_class.negotiate(field, %i[fr en])

        expect(field).to eq "EN, FR;Q=0.5"
      end
    end

    context "with a field that is neither a String nor nil" do
      [42, :en, ["en"], {}, 1.0, true].each do |field|
        it "raises TypeError for #{field.inspect}" do
          expect { described_class.negotiate(field, %i[en]) }.to raise_exception(TypeError)
        end
      end
    end

    context "with an available tag that is neither a Symbol nor a String" do
      [42, nil, ["en"], Object, 1.0].each do |langtag|
        it "raises TypeError for #{langtag.inspect}" do
          expect { described_class.negotiate("en", [:en, langtag]) }.to raise_exception(TypeError)
        end
      end

      [nil, "", "*;q=0", "fr", "a" * 5000].each do |field|
        it "raises TypeError whatever the field (#{field.inspect[0, 12]})" do
          expect { described_class.negotiate(field, [:fr, 42]) }.to raise_exception(TypeError)
        end
      end
    end

    context "with available tags that are not an Array" do
      [:en, "en", nil, {}, 42].each do |available|
        it "raises TypeError for #{available.inspect}" do
          expect { described_class.negotiate("en", available) }.to raise_exception(TypeError)
        end

        it "raises TypeError for #{available.inspect} with an absent field" do
          expect { described_class.negotiate(nil, available) }.to raise_exception(TypeError)
        end
      end
    end

    context "with a field at the size limit" do
      # "en" followed by commas: empty elements are ignored, whatever their number.
      let(:field) { "en#{',' * 4094}" }

      it "is 4096 bytes long" do
        expect(field.bytesize).to be 4096
      end

      it "parses the field" do
        expect(described_class.negotiate(field, %i[en])).to be :en
      end
    end

    context "with a field over the size limit" do
      it "treats a field of 4097 bytes as absent" do
        expect(described_class.negotiate("en#{',' * 4095}", %i[en])).to be_nil
      end

      it "treats a very large field as absent" do
        expect(described_class.negotiate("en," * 1_000_000, %i[en])).to be_nil
      end

      it "counts bytes, not characters" do
        expect(described_class.negotiate("en,#{'é' * 2047}", %i[en])).to be_nil
      end
    end

    context "with more elements than the limit" do
      # 49 distinct valid ranges: "aa-1", "aa-2", ...
      let(:filler) { (1..49).map { |i| "aa-#{i.to_s(36)}" }.join(",") }

      it "considers the 50th element" do
        expect(described_class.negotiate("#{filler},fr", %i[fr])).to be :fr
      end

      it "ignores the 51st element" do
        expect(described_class.negotiate("#{filler},en,fr", %i[fr])).to be_nil
      end

      it "keeps the first elements" do
        expect(described_class.negotiate("fr,#{filler},en", %i[en fr])).to be :fr
      end

      it "counts an invalid element" do
        expect(described_class.negotiate("123,#{filler},fr", %i[fr])).to be_nil
      end

      it "does not count an empty element" do
        expect(described_class.negotiate(", ,\t,#{filler},fr", %i[fr])).to be :fr
      end

      it "counts a repeated range each time" do
        expect(described_class.negotiate("#{'en,' * 50}fr", %i[fr])).to be_nil
      end
    end

    context "with a field that is not valid UTF-8" do
      it "uses the valid elements of a UTF-8 String" do
        expect(described_class.negotiate((+"en, \xFF").force_encoding(Encoding::UTF_8), %i[en])).to be :en
      end

      it "uses the valid elements of a binary String" do
        expect(described_class.negotiate("\xFF, en".b, %i[en])).to be :en
      end

      it "ignores the element holding the invalid byte" do
        expect(described_class.negotiate((+"en\xFF").force_encoding(Encoding::UTF_8), %i[en])).to be_nil
      end
    end

    context "with a field in another encoding" do
      it "reads an ASCII-8BIT String, as Rack provides" do
        expect(described_class.negotiate("fr-CH, fr;q=0.9".b, %i[fr fr-CH])).to be :"fr-CH"
      end

      it "reads a US-ASCII String" do
        expect(described_class.negotiate("fr".encode(Encoding::US_ASCII), %i[fr])).to be :fr
      end

      it "does not read a UTF-16 String as ASCII" do
        expect(described_class.negotiate("fr".encode(Encoding::UTF_16LE), %i[fr])).to be_nil
      end
    end

    context "with a control character" do
      ["\0", "\n", "\r", "\v", "\f", "\x1F", "\x7F"].each do |char|
        it "does not treat #{char.inspect} as trailing whitespace" do
          expect(described_class.negotiate("en#{char}", %i[en])).to be_nil
        end

        it "does not treat #{char.inspect} as leading whitespace" do
          expect(described_class.negotiate("#{char}en", %i[en])).to be_nil
        end
      end

      it "does not match a range on the last line of the field" do
        expect(described_class.negotiate("fr\nen", %i[en fr])).to be_nil
      end
    end

    context "with Unicode whitespace" do
      ["\u00A0", "\u2003", "\u3000", "\uFEFF"].each do |space|
        it "does not treat #{space.dump} as whitespace" do
          expect(described_class.negotiate("#{space}en", %i[en])).to be_nil
        end
      end
    end

    context "with non-ASCII letters" do
      # U+212A KELVIN SIGN and U+017F LATIN SMALL LETTER LONG S lowercase or
      # case-fold to "k" and "s" under Unicode rules. They are written as
      # escapes because they are easily mistaken for ASCII letters.
      let(:kelvin_sign) { "\u212A" }
      let(:long_s) { "\u017F" }

      it "does not fold a letter of the field to ASCII" do
        expect(described_class.negotiate(kelvin_sign, %i[k])).to be_nil
      end

      it "does not fold a letter of an available tag to ASCII" do
        expect(described_class.negotiate("s, k", [long_s.to_sym, kelvin_sign.to_sym])).to be_nil
      end

      it "matches a non-ASCII available tag with the wildcard only" do
        expect(described_class.negotiate("*", [long_s.to_sym])).to be long_s.to_sym
      end
    end

    context "with an available tag in an unusual encoding" do
      let(:utf16) { "en-US".encode(Encoding::UTF_16LE) }

      it "does not match a UTF-16 String with a language range" do
        expect(described_class.negotiate("en, en-US", [utf16])).to be_nil
      end

      it "matches a UTF-16 String with the wildcard" do
        expect(described_class.negotiate("*", [utf16])).to eq utf16
      end

      it "does not raise for a UTF-16 Symbol" do
        expect(described_class.negotiate("en, en-US", [utf16.to_sym])).to be_nil
      end

      it "compares a binary String as bytes" do
        expect(described_class.negotiate("en", ["EN-us".b])).to eq "EN-us"
      end
    end

    context "with random bytes" do
      it "never raises" do
        random = Random.new(42)
        alphabet = "enfr-*;q=01.,, \tEQ\0\xFF\n".b.chars
        fields = Array.new(2_000) { Array.new(random.rand(1..40)) { alphabet.sample(random:) }.join }

        expect(fields.map { |field| described_class.negotiate(field, %i[en fr en-US]) }.uniq - [nil, :en, :fr, :"en-US"]).to eq []
      end
    end

    context "with the internal modules" do
      it "does not expose the parser" do
        expect { described_class::Parser }.to raise_exception(NameError)
      end

      it "does not expose the matcher" do
        expect { described_class::Matcher }.to raise_exception(NameError)
      end
    end
  end
end
