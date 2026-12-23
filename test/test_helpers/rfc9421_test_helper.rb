# typed: true
# frozen_string_literal: true

require "base64"
require "openssl"

module TestHelpers
  module Rfc9421WebhookHelper
    def legacy_hmac(body, secret)
      Base64.strict_encode64(OpenSSL::HMAC.digest("sha256", secret, body))
    end

    def sign_webhook(body:, headers:, secret:, key_id:, created:, expires:, label: "shopify-webhook", covered: nil)
      digest = "sha-256=:#{Base64.strict_encode64(OpenSSL::Digest::SHA256.digest(body))}:"
      all_headers = headers.merge("Content-Digest" => digest)
      normalized = ShopifyAPI::Webhooks::Rfc9421Validator.normalize_headers(all_headers)

      components = covered || (["content-digest"] + (normalized.keys - ["content-digest"]).sort)
      sig_params = "(#{components.map { |c| "\"#{c}\"" }.join(" ")});created=#{created};expires=#{expires};" \
        "keyid=\"#{key_id}\";alg=\"hmac-sha256\";tag=\"shopify-webhook-v1\""

      base_lines = components.map { |c| "\"#{c}\": #{normalized.fetch(c).strip}" }
      base_lines << "\"@signature-params\": #{sig_params}"
      sig_base = base_lines.join("\n")

      sig_b64 = Base64.strict_encode64(OpenSSL::HMAC.digest("sha256", secret, sig_base))
      all_headers.merge(
        "Signature-Input" => "#{label}=#{sig_params}",
        "Signature" => "#{label}=:#{sig_b64}:",
      )
    end
  end
end
