# typed: strict
# frozen_string_literal: true

module ShopifyAPI
  module Webhooks
    class Request
      extend T::Sig
      include Utils::VerifiableQuery

      sig { returns(T::Hash[String, String]) }
      attr_reader :headers

      sig { override.returns(T.nilable(String)) }
      def hmac
        raw_hmac = shopify_header("hmac-sha256")
        return nil unless raw_hmac

        Digest.hexencode(Base64.decode64(raw_hmac))
      end

      sig { returns(String) }
      def topic
        T.cast(shopify_header("topic"), String)
      end

      sig { returns(String) }
      def shop
        T.cast(shopify_header("shop-domain"), String)
      end

      sig { returns(String) }
      def api_version
        T.cast(shopify_header("api-version"), String)
      end

      sig { returns(String) }
      def webhook_id
        T.cast(shopify_header("webhook-id"), String)
      end

      sig { override.returns(String) }
      def to_signable_string
        @raw_body
      end

      sig { returns(T::Hash[String, T.untyped]) }
      def parsed_body
        JSON.parse(@raw_body)
      end

      sig { params(raw_body: String, headers: T::Hash[T.untyped, T.untyped]).void }
      def initialize(raw_body:, headers:)
        # Rack mixes HTTP headers with server metadata in the same hash.
        normalized_headers = Rfc9421Validator.normalize_headers(headers)

        required_headers = ["topic", "shop-domain"]
        required_headers << "hmac-sha256" if Rfc9421Validator.detect_signature(normalized_headers) == :absent

        missing_headers = []
        required_headers.each do |name|
          unless normalized_headers.key?("shopify-#{name}") || normalized_headers.key?("x-shopify-#{name}")
            missing_headers << "shopify-#{name} or x-shopify-#{name}"
          end
        end
        unless missing_headers.empty?
          raise Errors::InvalidWebhookError,
            "Missing one or more of the required HTTP headers to process webhooks: #{missing_headers}"
        end

        @headers = T.let(normalized_headers, T::Hash[String, String])
        @raw_body = raw_body
      end

      private

      sig { params(name: String).returns(T.nilable(String)) }
      def shopify_header(name)
        @headers["shopify-#{name}"] || @headers["x-shopify-#{name}"]
      end
    end
  end
end
