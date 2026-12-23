# typed: strict
# frozen_string_literal: true

require "base64"

module ShopifyAPI
  module Webhooks
    # Minimal strict RFC 8941 Structured Fields Dictionary parser.
    module StructuredFields
      extend T::Sig

      class BareItem < T::Struct
        const :kind, Symbol
        const :string_value, T.nilable(String), default: nil
        const :byte_value, T.nilable(String), default: nil
        const :int_value, T.nilable(Integer), default: nil
        const :float_value, T.nilable(Float), default: nil
        const :bool_value, T.nilable(T::Boolean), default: nil
      end

      class InnerListItem < T::Struct
        const :item, BareItem
        const :params, T::Hash[String, BareItem]
      end

      class DictionaryMember < T::Struct
        extend T::Sig

        const :kind, Symbol
        const :item, T.nilable(BareItem), default: nil
        const :items, T::Array[InnerListItem], default: []
        const :params, T::Hash[String, BareItem], default: {}

        sig { params(key: String).returns(T.nilable(String)) }
        def string_param(key)
          bare = params[key]
          return nil unless bare && bare.kind == :string

          bare.string_value
        end

        sig { params(key: String).returns(T.nilable(Integer)) }
        def integer_param(key)
          bare = params[key]
          return nil unless bare && bare.kind == :integer

          bare.int_value
        end
      end

      class DictionaryParser
        extend T::Sig

        KEY_FIRST_CHAR = /\A[a-z*]/
        KEY_CHAR = /\A[a-z0-9_.*-]/
        TOKEN_FIRST_CHAR = /\A[A-Za-z*]/
        TOKEN_CHAR = %r{\A[A-Za-z0-9!#$%&'*+\-.^_`|~:/]}
        BASE64_CHAR = %r{\A[A-Za-z0-9+/=]}

        sig { params(input: String).void }
        def initialize(input)
          @input = T.let(input, String)
          @pos = T.let(0, Integer)
          @len = T.let(input.length, Integer)
        end

        sig { returns(T.nilable(T::Hash[String, DictionaryMember])) }
        def parse
          return nil unless @input.ascii_only?

          result = T.let({}, T::Hash[String, DictionaryMember])
          skip_ows
          return result if eof?

          loop do
            key = parse_key
            return nil unless key

            member = if peek == "="
              @pos += 1
              parse_member_value
            else
              params = parse_parameters
              return nil unless params

              DictionaryMember.new(
                kind: :boolean,
                item: BareItem.new(kind: :boolean, bool_value: true),
                params: params,
              )
            end
            return nil unless member

            result[key] = member

            skip_ows
            break if eof?

            return nil unless peek == ","

            @pos += 1
            skip_ows
            return nil if eof?
          end

          result
        end

        private

        sig { returns(T::Boolean) }
        def eof?
          @pos >= @len
        end

        sig { returns(T.nilable(String)) }
        def peek
          return nil if eof?

          @input[@pos]
        end

        sig { void }
        def skip_sp
          @pos += 1 while @pos < @len && @input[@pos] == " "
        end

        sig { void }
        def skip_ows
          @pos += 1 while @pos < @len && (@input[@pos] == " " || @input[@pos] == "\t")
        end

        sig { returns(T.nilable(String)) }
        def parse_key
          ch = peek
          return nil unless ch && KEY_FIRST_CHAR.match?(ch)

          start = @pos
          @pos += 1
          while @pos < @len
            c = @input[@pos]
            break unless c && KEY_CHAR.match?(c)

            @pos += 1
          end
          @input[start...@pos]
        end

        sig { returns(T.nilable(DictionaryMember)) }
        def parse_member_value
          if peek == "("
            parse_inner_list
          else
            bare = parse_bare_item
            return nil unless bare

            params = parse_parameters
            return nil unless params

            DictionaryMember.new(
              kind: bare.kind,
              item: bare,
              params: params,
            )
          end
        end

        sig { returns(T.nilable(DictionaryMember)) }
        def parse_inner_list
          return nil unless peek == "("

          @pos += 1
          items = T.let([], T::Array[InnerListItem])

          loop do
            skip_sp
            if peek == ")"
              @pos += 1
              break
            end

            bare = parse_bare_item
            return nil unless bare

            item_params = parse_parameters
            return nil unless item_params

            items << InnerListItem.new(item: bare, params: item_params)

            next_ch = peek
            if next_ch == " "
              skip_sp
            elsif next_ch != ")"
              return nil
            end
          end

          params = parse_parameters
          return nil unless params

          DictionaryMember.new(
            kind: :inner_list,
            items: items,
            params: params,
          )
        end

        sig { returns(T.nilable(T::Hash[String, BareItem])) }
        def parse_parameters
          params = T.let({}, T::Hash[String, BareItem])

          while peek == ";"
            @pos += 1
            skip_sp
            param_key = parse_key
            return nil unless param_key

            if peek == "="
              @pos += 1
              bare = parse_bare_item
              return nil unless bare

              params[param_key] = bare
            else
              params[param_key] = BareItem.new(kind: :boolean, bool_value: true)
            end
          end

          params
        end

        sig { returns(T.nilable(BareItem)) }
        def parse_bare_item
          ch = peek
          return nil unless ch

          case ch
          when '"'
            parse_string
          when ":"
            parse_byte_sequence
          when "?"
            parse_boolean
          when "-", "0".."9"
            parse_number
          else
            return parse_token if TOKEN_FIRST_CHAR.match?(ch)

            nil
          end
        end

        sig { returns(T.nilable(BareItem)) }
        def parse_string
          return nil unless peek == '"'

          @pos += 1
          out = +""

          until eof?
            ch = T.must(@input[@pos])
            @pos += 1

            if ch == "\\"
              return nil if eof?

              escaped = T.must(@input[@pos])
              return nil unless escaped == '"' || escaped == "\\"

              @pos += 1
              out << escaped
            elsif ch == '"'
              return BareItem.new(kind: :string, string_value: out)
            else
              ord = ch.ord
              return nil if ord < 0x20 || ord > 0x7E

              out << ch
            end
          end

          nil
        end

        sig { returns(T.nilable(BareItem)) }
        def parse_byte_sequence
          return nil unless peek == ":"

          @pos += 1
          start = @pos

          until eof?
            ch = T.must(@input[@pos])
            if ch == ":"
              b64 = T.must(@input[start...@pos])
              @pos += 1
              begin
                decoded = Base64.strict_decode64(b64)
              rescue ArgumentError
                return nil
              end
              return BareItem.new(kind: :byte_sequence, string_value: b64, byte_value: decoded)
            end

            return nil unless BASE64_CHAR.match?(ch)

            @pos += 1
          end

          nil
        end

        sig { returns(T.nilable(BareItem)) }
        def parse_boolean
          return nil unless peek == "?"

          @pos += 1
          ch = peek
          if ch == "1"
            @pos += 1
            BareItem.new(kind: :boolean, bool_value: true)
          elsif ch == "0"
            @pos += 1
            BareItem.new(kind: :boolean, bool_value: false)
          end
        end

        sig { returns(T.nilable(BareItem)) }
        def parse_number
          start = @pos

          @pos += 1 if peek == "-"

          digits_start = @pos
          while @pos < @len
            c = @input[@pos]
            break unless c && c >= "0" && c <= "9"

            @pos += 1
          end

          int_digits = @pos - digits_start
          return nil if int_digits == 0

          if peek == "."
            return nil if int_digits > 12

            @pos += 1
            frac_start = @pos
            while @pos < @len
              c = @input[@pos]
              break unless c && c >= "0" && c <= "9"

              @pos += 1
            end

            frac_digits = @pos - frac_start
            return nil if frac_digits == 0 || frac_digits > 3

            raw = T.must(@input[start...@pos])
            BareItem.new(kind: :decimal, float_value: raw.to_f)
          else
            return nil if int_digits > 15

            raw = T.must(@input[start...@pos])
            BareItem.new(kind: :integer, int_value: raw.to_i)
          end
        end

        sig { returns(T.nilable(BareItem)) }
        def parse_token
          ch = peek
          return nil unless ch && TOKEN_FIRST_CHAR.match?(ch)

          start = @pos
          @pos += 1
          while @pos < @len
            c = @input[@pos]
            break unless c && TOKEN_CHAR.match?(c)

            @pos += 1
          end
          BareItem.new(kind: :token, string_value: T.must(@input[start...@pos]))
        end
      end

      class << self
        extend T::Sig

        sig { params(header_value: String).returns(T.nilable(T::Hash[String, DictionaryMember])) }
        def parse_dictionary(header_value)
          DictionaryParser.new(header_value).parse
        end

        sig { params(member: DictionaryMember).returns(String) }
        def serialize_inner_list(member)
          items_str = member.items.map do |entry|
            "#{serialize_bare_item(entry.item)}#{serialize_parameters(entry.params)}"
          end.join(" ")
          "(#{items_str})#{serialize_parameters(member.params)}"
        end

        private

        sig { params(bare: BareItem).returns(String) }
        def serialize_bare_item(bare)
          case bare.kind
          when :string
            escaped = T.must(bare.string_value).gsub("\\", "\\\\\\\\").gsub('"', '\\"')
            "\"#{escaped}\""
          when :token
            T.must(bare.string_value)
          when :integer
            T.must(bare.int_value).to_s
          when :decimal
            val = T.must(bare.float_value)
            (val.zero? ? 0.0 : val).to_s
          when :boolean
            bare.bool_value ? "?1" : "?0"
          when :byte_sequence
            ":#{T.must(bare.string_value)}:"
          else
            ""
          end
        end

        sig { params(params: T::Hash[String, BareItem]).returns(String) }
        def serialize_parameters(params)
          out = +""
          params.each do |key, bare|
            out << if bare.kind == :boolean && bare.bool_value == true
              ";#{key}"
            else
              ";#{key}=#{serialize_bare_item(bare)}"
            end
          end
          out
        end
      end
    end
  end
end
