# typed: strict
# frozen_string_literal: true

require "base64"
require "openssl"

module ShopifyAPI
  module Webhooks
    module Rfc9421Validator
      extend T::Sig

      TAG = "shopify-webhook-v1"
      ALGORITHM = "hmac-sha256"
      DEFAULT_CLOCK_SKEW = 30

      WEBHOOK_ID_HEADERS = T.let(
        ["x-shopify-webhook-id", "shopify-webhook-id"].freeze,
        T::Array[String],
      )

      SDK_REQUIRED_METADATA_HEADERS = T.let(
        [
          "shopify-api-key",
          "shopify-action",
          "shopify-api-version",
          "shopify-handle",
          "shopify-shop-domain",
          "shopify-shop-id",
          "shopify-topic",
          "shopify-triggered-at",
          "shopify-webhook-id",
          "x-shopify-api-version",
          "x-shopify-event-id",
          "x-shopify-name",
          "x-shopify-shop-domain",
          "x-shopify-test",
          "x-shopify-topic",
          "x-shopify-triggered-at",
          "x-shopify-webhook-id",
        ].freeze,
        T::Array[String],
      )

      class Verifier
        extend T::Sig

        sig do
          params(
            raw_body: String,
            headers: T::Hash[T.untyped, T.untyped],
            secrets: T::Array[T.nilable(String)],
            expected_key_id: T.nilable(String),
            required_components: T.nilable(T::Array[String]),
            now: Integer,
            clock_skew: Integer,
          ).void
        end
        def initialize(
          raw_body:,
          headers:,
          secrets:,
          expected_key_id: nil,
          required_components: nil,
          now: Time.now.to_i,
          clock_skew: DEFAULT_CLOCK_SKEW
        )
          @raw_body = T.let(raw_body, String)
          @normalized_headers = T.let(Rfc9421Validator.normalize_headers(headers), T::Hash[String, String])
          @valid_secrets = T.let(secrets.compact.reject(&:empty?), T::Array[String])
          @expected_key_id = T.let(expected_key_id, T.nilable(String))
          @required_components = T.let(required_components, T.nilable(T::Array[String]))
          @now = T.let(now, Integer)
          @clock_skew = T.let(clock_skew, Integer)
        end

        sig { returns(Symbol) }
        def detect
          status, = inspect_signature_input
          status
        end

        sig { returns(T::Boolean) }
        def validate
          return false if @valid_secrets.empty?

          status, sig_input_dict = inspect_signature_input
          return false unless status == :present && sig_input_dict

          verify_with_parsed_input(sig_input_dict)
        end

        sig { returns(T::Boolean) }
        def validate_request
          return false if @valid_secrets.empty?

          status, sig_input_dict = inspect_signature_input
          case status
          when :present
            return false if sig_input_dict.nil?

            verify_with_parsed_input(sig_input_dict)
          when :malformed
            ShopifyAPI::Logger.debug(
              "Webhook RFC 9421 signature headers are malformed; rejecting without legacy HMAC fallback.",
            )
            false
          else
            validate_legacy_hmac
          end
        end

        private

        sig { params(str: String).returns(String) }
        def trim_ows(str)
          str.gsub(/\A[ \t]+|[ \t]+\z/, "")
        end

        sig { returns([Symbol, T.nilable(T::Hash[String, StructuredFields::DictionaryMember])]) }
        def inspect_signature_input
          has_sig_input = @normalized_headers.key?("signature-input")
          has_sig = @normalized_headers.key?("signature")
          sig_input = @normalized_headers["signature-input"]

          return [:absent, nil] if !has_sig_input && !has_sig
          return [:malformed, nil] if sig_input.nil? || !sig_input.ascii_only? || trim_ows(sig_input).empty?

          parsed = StructuredFields.parse_dictionary(sig_input)
          return [:malformed, nil] if parsed.nil?
          return [:malformed, nil] unless parsed.values.all? { |member| member.kind == :inner_list }

          has_shopify_tag = parsed.values.any? { |member| member.string_param("tag") == TAG }
          has_shopify_tag ? [:present, parsed] : [:absent, nil]
        end

        sig { returns(T::Boolean) }
        def verify_content_digest
          digest_header = @normalized_headers["content-digest"]
          return false if digest_header.nil? || !digest_header.ascii_only? || trim_ows(digest_header).empty?

          dict = StructuredFields.parse_dictionary(digest_header)
          return false if dict.nil?

          sha256_member = dict["sha-256"]
          return false unless sha256_member && sha256_member.kind == :byte_sequence

          expected_bytes = sha256_member.item&.byte_value
          return false if expected_bytes.nil?

          computed_bytes = OpenSSL::Digest::SHA256.digest(@raw_body)
          OpenSSL.secure_compare(computed_bytes, expected_bytes)
        end

        sig { params(sig_input_dict: T::Hash[String, StructuredFields::DictionaryMember]).returns(T::Boolean) }
        def verify_with_parsed_input(sig_input_dict)
          unless verify_content_digest
            ShopifyAPI::Logger.debug("Webhook RFC 9421 Content-Digest verification failed.")
            return false
          end

          sig_header = @normalized_headers["signature"]
          if sig_header.nil? || !sig_header.ascii_only? || trim_ows(sig_header).empty?
            ShopifyAPI::Logger.debug("Webhook RFC 9421 Signature header is missing or non-ASCII.")
            return false
          end

          sig_dict = StructuredFields.parse_dictionary(sig_header)
          if sig_dict.nil? || !sig_dict.values.all? { |member| member.kind == :byte_sequence }
            ShopifyAPI::Logger.debug("Webhook RFC 9421 Signature header is malformed.")
            return false
          end

          effective_required = compute_required_components

          sig_input_dict.any? do |label, member|
            verify_member(
              label: label,
              member: member,
              sig_dict: sig_dict,
              effective_required: effective_required,
            )
          end
        end

        sig { returns(T::Array[String]) }
        def compute_required_components
          if @required_components
            (["content-digest"] + @required_components.map(&:downcase)).uniq
          else
            present_metadata = SDK_REQUIRED_METADATA_HEADERS.select { |h| @normalized_headers.key?(h) }
            (["content-digest"] + present_metadata).uniq
          end
        end

        sig do
          params(
            label: String,
            member: StructuredFields::DictionaryMember,
            sig_dict: T::Hash[String, StructuredFields::DictionaryMember],
            effective_required: T::Array[String],
          ).returns(T::Boolean)
        end
        def verify_member(label:, member:, sig_dict:, effective_required:)
          return false unless member.kind == :inner_list
          return false unless member.string_param("tag") == TAG

          unless member.string_param("alg") == ALGORITHM
            ShopifyAPI::Logger.debug("Webhook RFC 9421 unsupported algorithm for '#{label}'.")
            return false
          end

          key_id = member.string_param("keyid")
          if key_id.nil? || key_id.empty?
            ShopifyAPI::Logger.debug("Webhook RFC 9421 missing or empty keyid for '#{label}'.")
            return false
          end

          if @expected_key_id && !@expected_key_id.empty? && key_id != @expected_key_id
            ShopifyAPI::Logger.debug(
              "Webhook RFC 9421 keyid '#{key_id}' does not match expected key ID '#{@expected_key_id}'.",
            )
            return false
          end

          unless valid_time_window?(member)
            ShopifyAPI::Logger.debug("Webhook RFC 9421 timestamp outside allowed window for '#{label}'.")
            return false
          end

          sig_member = sig_dict[label]
          return false unless sig_member && sig_member.kind == :byte_sequence

          sig_bytes = sig_member.item&.byte_value
          return false if sig_bytes.nil?

          component_names = extract_covered_components(member.items)
          return false if component_names.nil?

          unless valid_coverage?(component_names, effective_required)
            ShopifyAPI::Logger.debug("Webhook RFC 9421 missing required covered headers for '#{label}'.")
            return false
          end

          signature_base = build_signature_base(
            component_names: component_names,
            signature_params: StructuredFields.serialize_inner_list(member),
          )
          return false if signature_base.nil?

          matched = @valid_secrets.any? do |secret|
            computed = OpenSSL::HMAC.digest("sha256", secret, signature_base)
            OpenSSL.secure_compare(computed, sig_bytes)
          end
          ShopifyAPI::Logger.debug("Webhook RFC 9421 HMAC mismatch for '#{label}'.") unless matched
          matched
        end

        sig { params(member: StructuredFields::DictionaryMember).returns(T::Boolean) }
        def valid_time_window?(member)
          created = member.integer_param("created")
          expires = member.integer_param("expires")
          return false if created.nil? || expires.nil?
          return false if created > expires
          return false if @now + @clock_skew < created
          return false if @now - @clock_skew > expires

          true
        end

        sig { params(items: T::Array[StructuredFields::InnerListItem]).returns(T.nilable(T::Array[String])) }
        def extract_covered_components(items)
          names = T.let([], T::Array[String])
          seen = T.let({}, T::Hash[String, T::Boolean])

          items.each do |entry|
            return nil unless entry.item.kind == :string
            return nil unless entry.params.empty?

            name = entry.item.string_value
            return nil if name.nil? || name.empty? || name.start_with?("@") || name != name.downcase
            return nil if seen[name]

            seen[name] = true
            names << name
          end

          names
        end

        sig do
          params(
            component_names: T::Array[String],
            effective_required: T::Array[String],
          ).returns(T::Boolean)
        end
        def valid_coverage?(component_names, effective_required)
          return false unless component_names.include?("content-digest")
          return false unless WEBHOOK_ID_HEADERS.any? { |h| component_names.include?(h) }

          effective_required.all? { |h| component_names.include?(h) }
        end

        sig { params(component_names: T::Array[String], signature_params: String).returns(T.nilable(String)) }
        def build_signature_base(component_names:, signature_params:)
          lines = T.let([], T::Array[String])

          component_names.each do |comp|
            val = @normalized_headers[comp]
            return nil if val.nil? || !val.ascii_only? || val.include?("\r") || val.include?("\n")

            trimmed = trim_ows(val)
            lines << "\"#{comp}\": #{trimmed}"
          end

          lines << "\"@signature-params\": #{signature_params}"
          lines.join("\n")
        end

        sig { returns(T::Boolean) }
        def validate_legacy_hmac
          received = [
            @normalized_headers["shopify-hmac-sha256"],
            @normalized_headers["x-shopify-hmac-sha256"],
          ].find { |v| v && !v.strip.empty? }
          return false if received.nil?

          received_bytes = Base64.decode64(received.strip)
          return false if received_bytes.empty?

          @valid_secrets.any? do |secret|
            computed_bytes = OpenSSL::HMAC.digest("sha256", secret, @raw_body)
            OpenSSL.secure_compare(computed_bytes, received_bytes)
          end
        end
      end

      private_constant :Verifier

      class << self
        extend T::Sig

        sig { params(raw_headers: T::Hash[T.untyped, T.untyped]).returns(T::Hash[String, String]) }
        def normalize_headers(raw_headers)
          normalized = T.let({}, T::Hash[String, String])
          raw_headers.each do |key, value|
            str_value = if value.is_a?(String)
              value
            elsif value.is_a?(Array) && !value.empty? && value.all?(String)
              value.join(", ")
            end
            next unless str_value

            key_str = key.to_s
            next unless key_str.ascii_only?

            normalized_key = key_str.downcase.sub(/\Ahttp_/, "").tr("_", "-")
            normalized[normalized_key] = if normalized.key?(normalized_key)
              "#{normalized[normalized_key]}, #{str_value}"
            else
              str_value
            end
          end
          normalized
        end

        sig { params(headers: T::Hash[T.untyped, T.untyped]).returns(Symbol) }
        def detect_signature(headers)
          Verifier.new(raw_body: "", headers: headers, secrets: []).detect
        end

        sig do
          params(
            raw_body: String,
            headers: T::Hash[T.untyped, T.untyped],
            secrets: T::Array[T.nilable(String)],
            expected_key_id: T.nilable(String),
            required_components: T.nilable(T::Array[String]),
            now: Integer,
            clock_skew: Integer,
          ).returns(T::Boolean)
        end
        def validate(
          raw_body:,
          headers:,
          secrets:,
          expected_key_id: nil,
          required_components: nil,
          now: Time.now.to_i,
          clock_skew: DEFAULT_CLOCK_SKEW
        )
          Verifier.new(
            raw_body: raw_body,
            headers: headers,
            secrets: secrets,
            expected_key_id: expected_key_id,
            required_components: required_components,
            now: now,
            clock_skew: clock_skew,
          ).validate
        end

        sig do
          params(
            raw_body: String,
            headers: T::Hash[T.untyped, T.untyped],
            secrets: T::Array[T.nilable(String)],
            expected_key_id: T.nilable(String),
            required_components: T.nilable(T::Array[String]),
            now: Integer,
            clock_skew: Integer,
          ).returns(T::Boolean)
        end
        def validate_request(
          raw_body:,
          headers:,
          secrets:,
          expected_key_id: nil,
          required_components: nil,
          now: Time.now.to_i,
          clock_skew: DEFAULT_CLOCK_SKEW
        )
          Verifier.new(
            raw_body: raw_body,
            headers: headers,
            secrets: secrets,
            expected_key_id: expected_key_id,
            required_components: required_components,
            now: now,
            clock_skew: clock_skew,
          ).validate_request
        end
      end
    end
  end
end
