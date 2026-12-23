# typed: false
# frozen_string_literal: true

require_relative "../test_helper"

module ShopifyAPITest
  module Webhooks
    class Rfc9421ValidatorTest < Minitest::Test
      include TestHelpers::Rfc9421WebhookHelper

      # Reference wire test vectors for shopify-webhook-v1
      WIRE_VECTORS = [
        {
          name: "app classic https",
          secret: "example-app-secret-not-a-real-one",
          body: '{"id":1,"note":"plain"}',
          created: 1791396000,
          expires: 1791396300,
          expected_keyid: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
          headers: {
            "Content-Type" => "application/json",
            "Shopify-Api-Key" => "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            "X-Shopify-Api-Version" => "2026-10",
            "X-Shopify-Event-Id" => "98880550-7158-44d4-b7cd-2c97c8a091b5",
            "X-Shopify-Hmac-SHA256" => "legacy-unchanged",
            "X-Shopify-Order-Id" => "820982911946154508",
            "X-Shopify-Shop-Domain" => "snowdevil.myshopify.com",
            "X-Shopify-Test" => "false",
            "X-Shopify-Topic" => "orders/create",
            "X-Shopify-Triggered-At" => "2026-10-07T18:00:00.000000Z",
            "X-Shopify-Webhook-Id" => "b54557e4-bdd9-4b37-8a5f-bf7d70bcd043",
            "Content-Digest" => "sha-256=:s/DbgoArKUMK4isL/w8x/L3vBtxsOMCcyTbmgzCH2vM=:",
            "Signature-Input" => 'shopify-webhook=("content-digest" "content-type" "shopify-api-key" ' \
              '"x-shopify-api-version" "x-shopify-event-id" "x-shopify-shop-domain" "x-shopify-test" ' \
              '"x-shopify-topic" "x-shopify-triggered-at" "x-shopify-webhook-id");created=1791396000;' \
              'expires=1791396300;keyid="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";alg="hmac-sha256";tag="shopify-webhook-v1"',
            "Signature" => "shopify-webhook=:P8W7fwQh8TbPBO6dT5kXTqcsYPUuK3KHJ5xOKveRzSQ=:",
          },
        },
        {
          name: "app nge https",
          secret: "example-nge-secret-not-a-real-one",
          body: '{"product":{"id":42}}',
          created: 1791396000,
          expires: 1791396300,
          expected_keyid: "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
          headers: {
            "Content-Type" => "application/json",
            "Shopify-Action" => "update",
            "Shopify-Api-Key" => "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
            "Shopify-Api-Version" => "2026-10",
            "Shopify-Handle" => "product-updates",
            "Shopify-Hmac-SHA256" => "legacy-nge-unchanged",
            "Shopify-Shop-Domain" => "snowdevil.myshopify.com",
            "Shopify-Shop-Id" => "548380009",
            "Shopify-Topic" => "Product",
            "Shopify-Triggered-At" => "2026-10-07T18:00:00.000000Z",
            "Shopify-Webhook-Id" => "0195c8e0-7d14-7a31-9f61-5c4d3e2b1a00",
            "Content-Digest" => "sha-256=:krXBzhdCAII2ZEOt5mAkZEEr4Jwx93wNJEwKu7ynJ5U=:",
            "Signature-Input" => 'shopify-webhook=("content-digest" "content-type" "shopify-action" ' \
              '"shopify-api-key" "shopify-api-version" "shopify-handle" "shopify-shop-domain" "shopify-shop-id" ' \
              '"shopify-topic" "shopify-triggered-at" "shopify-webhook-id");created=1791396000;' \
              'expires=1791396300;keyid="bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";alg="hmac-sha256";tag="shopify-webhook-v1"',
            "Signature" => "shopify-webhook=:8n+Jkh+Hs0AN4mk6Q9HBBmIKUeEYcthsrG/iqL+3RM0=:",
          },
        },
        {
          name: "shop admin https",
          secret: "example-shop-secret-not-a-real-one",
          body: '{"order_id":99}',
          created: 1791396000,
          expires: 1791396300,
          expected_keyid: "shop:snowdevil.myshopify.com",
          headers: {
            "Content-Type" => "application/json",
            "X-Shopify-Hmac-SHA256" => "legacy-shop-unchanged",
            "X-Shopify-Shop-Domain" => "snowdevil.myshopify.com",
            "X-Shopify-Topic" => "orders/paid",
            "X-Shopify-Webhook-Id" => "7a21c0f8-4e6b-4b11-9d2a-8c3e1f5b6a7d",
            "Content-Digest" => "sha-256=:bahgfQ5pyQzifMvL6kCylKEqbho9Ig8LNtANi/EdXF0=:",
            "Signature-Input" => 'shopify-webhook=("content-digest" "content-type" "x-shopify-shop-domain" ' \
              '"x-shopify-topic" "x-shopify-webhook-id");created=1791396000;expires=1791396300;' \
              'keyid="shop:snowdevil.myshopify.com";alg="hmac-sha256";tag="shopify-webhook-v1"',
            "Signature" => "shopify-webhook=:SBP2d2ihtSiOdpjUtnNRDMox0Kfxbyv52TKJJGJS9S8=:",
          },
        },
        {
          name: "direct custom secret http empty body",
          secret: "hush",
          body: "",
          created: 1791396000,
          expires: 1791396300,
          expected_keyid: "default",
          headers: {
            "X-Shopify-Hmac-SHA256" => "legacy-http-unchanged",
            "X-Shopify-Webhook-Id" => "evt_http_default_1",
            "Content-Digest" => "sha-256=:47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU=:",
            "Signature-Input" => 'shopify-webhook=("content-digest" "x-shopify-webhook-id");' \
              'created=1791396000;expires=1791396300;keyid="default";alg="hmac-sha256";tag="shopify-webhook-v1"',
            "Signature" => "shopify-webhook=:wMvn+eKNpq5orTfs1zSNxQx1je9/aOZyybBQabu8Keo=:",
          },
        },
        {
          name: "app classic https composed with wba sig1",
          secret: "example-app-secret-not-a-real-one",
          body: '{"id":1,"note":"plain"}',
          created: 1791396000,
          expires: 1791396300,
          expected_keyid: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
          headers: {
            "Content-Type" => "application/json",
            "Shopify-Api-Key" => "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            "X-Shopify-Api-Version" => "2026-10",
            "X-Shopify-Event-Id" => "98880550-7158-44d4-b7cd-2c97c8a091b5",
            "X-Shopify-Hmac-SHA256" => "legacy-unchanged",
            "X-Shopify-Order-Id" => "820982911946154508",
            "X-Shopify-Shop-Domain" => "snowdevil.myshopify.com",
            "X-Shopify-Test" => "false",
            "X-Shopify-Topic" => "orders/create",
            "X-Shopify-Triggered-At" => "2026-10-07T18:00:00.000000Z",
            "X-Shopify-Webhook-Id" => "b54557e4-bdd9-4b37-8a5f-bf7d70bcd043",
            "Content-Digest" => "sha-256=:s/DbgoArKUMK4isL/w8x/L3vBtxsOMCcyTbmgzCH2vM=:",
            "Signature-Agent" => 'sig1="https://webhooks.example.com/.well-known/http-message-signatures-directory"',
            "Signature-Input" => 'shopify-webhook=("content-digest" "content-type" "shopify-api-key" ' \
              '"x-shopify-api-version" "x-shopify-event-id" "x-shopify-shop-domain" "x-shopify-test" ' \
              '"x-shopify-topic" "x-shopify-triggered-at" "x-shopify-webhook-id");created=1791396000;' \
              'expires=1791396300;keyid="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";alg="hmac-sha256";' \
              'tag="shopify-webhook-v1", sig1=("@method" "@target-uri" "content-digest" "content-type" ' \
              '"signature-agent";key="sig1" "x-shopify-webhook-id" "x-shopify-shop-domain" ' \
              '"x-shopify-topic" "shopify-api-key");created=1791396000;expires=1791396300;' \
              'keyid="kPrK_qmxVWaYVA9wwBF6Iuo3vVzz7TxHCTwXBygrS4k";tag="web-bot-auth"',
            "Signature" => "shopify-webhook=:P8W7fwQh8TbPBO6dT5kXTqcsYPUuK3KHJ5xOKveRzSQ=:, " \
              "sig1=:7DkSR5hEn+OkSP8oz3VRGErdVFQ+116tkC1K/B1izELjTexvIHqUDoZw4Jc25C2J4heFz1gewkLd5ykwJG6OAw==:",
          },
        },
      ].freeze

      def test_all_five_captain_hook_wire_vectors
        WIRE_VECTORS.each do |vec|
          assert(
            ShopifyAPI::Webhooks::Rfc9421Validator.validate(
              raw_body: vec[:body],
              headers: vec[:headers],
              secrets: [vec[:secret]],
              expected_key_id: vec[:expected_keyid],
              now: vec[:created] + 10,
            ),
            "Expected wire vector '#{vec[:name]}' to validate",
          )

          assert(
            ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
              raw_body: vec[:body],
              headers: vec[:headers],
              secrets: [vec[:secret]],
              expected_key_id: vec[:expected_keyid],
              now: vec[:created] + 10,
            ),
            "Expected validate_request to accept wire vector '#{vec[:name]}'",
          )
        end
      end

      def test_rack_env_headers_with_content_type_and_non_string_values
        vec = WIRE_VECTORS[0]
        rack_headers = {
          "CONTENT_TYPE" => "application/json",
          "CONTENT_LENGTH" => vec[:body].bytesize.to_s,
          "rack.version" => [1, 3],
          "rack.input" => StringIO.new(vec[:body]),
          "action_dispatch.routes" => Object.new,
          "REQUEST_METHOD" => "POST",
        }
        vec[:headers].each do |k, v|
          next if k == "Content-Type"

          rack_headers["HTTP_#{k.upcase.tr("-", "_")}"] = v
        end

        assert(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: vec[:body],
            headers: rack_headers,
            secrets: [vec[:secret]],
            expected_key_id: vec[:expected_keyid],
            now: vec[:created] + 10,
          ),
        )
      end

      def test_fresh_retry_with_new_timestamps_and_same_webhook_id
        secret = "retry-secret"
        body = '{"id":123}'
        base_headers = {
          "Content-Type" => "application/json",
          "Shopify-Api-Key" => "api-key-1",
          "X-Shopify-Shop-Domain" => "shop.myshopify.com",
          "X-Shopify-Topic" => "orders/create",
          "X-Shopify-Webhook-Id" => "wh-same-id",
        }

        t0 = 1791396000
        first_attempt = sign_webhook(body: body, headers: base_headers, secret: secret, key_id: "api-key-1",
          created: t0, expires: t0 + 300)
        assert(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: body,
            headers: first_attempt,
            secrets: [secret],
            expected_key_id: "api-key-1",
            now: t0 + 5,
          ),
        )

        # Retry 10 minutes later with fresh created/expires
        t1 = t0 + 600
        retry_attempt = sign_webhook(body: body, headers: base_headers, secret: secret, key_id: "api-key-1",
          created: t1, expires: t1 + 300)
        assert(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: body,
            headers: retry_attempt,
            secrets: [secret],
            expected_key_id: "api-key-1",
            now: t1 + 5,
          ),
        )
      end

      def test_expired_replay_fails_closed_even_with_valid_legacy_hmac
        vec = WIRE_VECTORS[0]
        headers = vec[:headers].merge(
          "X-Shopify-Hmac-SHA256" => legacy_hmac(vec[:body], vec[:secret]),
        )

        # Within clock skew (30s) -> passes
        assert(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: vec[:body],
            headers: headers,
            secrets: [vec[:secret]],
            expected_key_id: vec[:expected_keyid],
            now: vec[:expires] + 30,
          ),
        )

        # Past expires + clock skew -> fails closed, never falls back to legacy HMAC
        refute(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: vec[:body],
            headers: headers,
            secrets: [vec[:secret]],
            expected_key_id: vec[:expected_keyid],
            now: vec[:expires] + 31,
          ),
        )

        # Future created beyond clock skew -> fails closed
        refute(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: vec[:body],
            headers: headers,
            secrets: [vec[:secret]],
            expected_key_id: vec[:expected_keyid],
            now: vec[:created] - 31,
          ),
        )
      end

      def test_tampered_body_fails_closed_with_no_fallback
        vec = WIRE_VECTORS[0]
        tampered_body = '{"id":2,"note":"plain"}'
        headers = vec[:headers].merge(
          "X-Shopify-Hmac-SHA256" => legacy_hmac(tampered_body, vec[:secret]),
        )

        refute(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: tampered_body,
            headers: headers,
            secrets: [vec[:secret]],
            expected_key_id: vec[:expected_keyid],
            now: vec[:created] + 10,
          ),
        )
      end

      def test_tampered_classic_and_events_headers_fail
        classic = WIRE_VECTORS[0]
        ["X-Shopify-Topic", "X-Shopify-Shop-Domain", "X-Shopify-Webhook-Id"].each do |header|
          tampered = classic[:headers].merge(header => "tampered-value")
          refute(
            ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
              raw_body: classic[:body],
              headers: tampered,
              secrets: [classic[:secret]],
              expected_key_id: classic[:expected_keyid],
              now: classic[:created] + 10,
            ),
            "Expected tampering #{header} to fail",
          )
        end

        events = WIRE_VECTORS[1]
        ["Shopify-Topic", "Shopify-Shop-Domain", "Shopify-Webhook-Id"].each do |header|
          tampered = events[:headers].merge(header => "tampered-value")
          refute(
            ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
              raw_body: events[:body],
              headers: tampered,
              secrets: [events[:secret]],
              expected_key_id: events[:expected_keyid],
              now: events[:created] + 10,
            ),
            "Expected tampering #{header} to fail",
          )
        end
      end

      def test_omitting_present_shopify_metadata_header_from_covered_list_fails
        secret = "secret"
        body = '{"id":1}'
        t0 = 1791396000
        headers = {
          "Content-Type" => "application/json",
          "X-Shopify-Shop-Domain" => "shop.myshopify.com",
          "X-Shopify-Topic" => "orders/create",
          "X-Shopify-Webhook-Id" => "wh-1",
        }
        # Sign without covering x-shopify-topic even though x-shopify-topic is on the request
        signed = sign_webhook(
          body: body,
          headers: headers,
          secret: secret,
          key_id: "default",
          created: t0,
          expires: t0 + 300,
          covered: ["content-digest", "content-type", "x-shopify-shop-domain", "x-shopify-webhook-id"],
        )

        refute(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: body,
            headers: signed,
            secrets: [secret],
            expected_key_id: "default",
            now: t0 + 10,
          ),
        )
      end

      def test_reverse_proxy_url_and_host_rewrite_passes
        vec = WIRE_VECTORS[0]
        proxied_headers = vec[:headers].merge(
          "Host" => "internal-backend.local:3000",
          "X-Forwarded-Host" => "tunnel.trycloudflare.com",
          "X-Forwarded-Proto" => "http",
          "REQUEST_URI" => "/rewritten/v2/webhooks",
          "PATH_INFO" => "/rewritten/v2/webhooks",
        )

        assert(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: vec[:body],
            headers: proxied_headers,
            secrets: [vec[:secret]],
            expected_key_id: vec[:expected_keyid],
            now: vec[:created] + 10,
          ),
        )
      end

      def test_multi_entry_dictionary_reversed_order_and_custom_label_and_dual_secret_rotation
        secret_old = "old-secret"
        secret_new = "new-secret"
        body = '{"id":1}'
        t0 = 1791396000
        base_headers = {
          "Content-Type" => "application/json",
          "Shopify-Api-Key" => "key-1",
          "X-Shopify-Shop-Domain" => "shop.myshopify.com",
          "X-Shopify-Topic" => "orders/create",
          "X-Shopify-Webhook-Id" => "wh-1",
        }

        # 1. Reversed order: sig1 before shopify-webhook
        wba = WIRE_VECTORS[4]
        sig_input_parts = wba[:headers]["Signature-Input"].split(", ", 2)
        sig_parts = wba[:headers]["Signature"].split(", ", 2)
        reversed_headers = wba[:headers].merge(
          "Signature-Input" => "#{sig_input_parts[1]}, #{sig_input_parts[0]}",
          "Signature" => "#{sig_parts[1]}, #{sig_parts[0]}",
        )
        assert(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: wba[:body],
            headers: reversed_headers,
            secrets: [wba[:secret]],
            expected_key_id: wba[:expected_keyid],
            now: wba[:created] + 10,
          ),
        )

        # 2. Custom label (shopify-webhook-2 alone, no hardcoded shopify-webhook)
        custom_label = sign_webhook(
          body: body,
          headers: base_headers,
          secret: secret_new,
          key_id: "key-1",
          created: t0,
          expires: t0 + 300,
          label: "shopify-webhook-2",
        )
        assert(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: body,
            headers: custom_label,
            secrets: [secret_new],
            expected_key_id: "key-1",
            now: t0 + 10,
          ),
        )

        # 3. Dual-secret rotation: shopify-webhook with unknown secret, shopify-webhook-2 with known secret
        first = sign_webhook(
          body: body,
          headers: base_headers,
          secret: "unknown-secret",
          key_id: "key-1",
          created: t0,
          expires: t0 + 300,
          label: "shopify-webhook",
        )
        second = sign_webhook(
          body: body,
          headers: base_headers,
          secret: secret_old,
          key_id: "key-1",
          created: t0,
          expires: t0 + 300,
          label: "shopify-webhook-2",
        )
        composed = first.merge(
          "Signature-Input" => "#{first["Signature-Input"]}, #{second["Signature-Input"]}",
          "Signature" => "#{first["Signature"]}, #{second["Signature"]}",
        )
        assert(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: body,
            headers: composed,
            secrets: [secret_new, secret_old],
            expected_key_id: "key-1",
            now: t0 + 10,
          ),
        )
      end

      def test_legacy_fallback_only_when_shopify_webhook_v1_is_absent
        secret = "legacy-secret"
        body = '{"id":1}'
        valid_legacy = legacy_hmac(body, secret)

        # 1. No Signature-Input / Signature -> falls back to Classic legacy HMAC
        assert(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: body,
            headers: { "X-Shopify-Hmac-SHA256" => valid_legacy },
            secrets: [secret],
          ),
        )

        # 2. No Signature-Input / Signature -> falls back to Events legacy HMAC
        assert(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: body,
            headers: { "Shopify-Hmac-SHA256" => valid_legacy },
            secrets: [secret],
          ),
        )

        # 3. Web Bot Auth sig1-only Signature-Input -> falls back to legacy HMAC
        wba_only_headers = {
          "X-Shopify-Hmac-SHA256" => valid_legacy,
          "Signature-Input" => 'sig1=("@method" "@target-uri" "content-digest");created=1791396000;' \
            'expires=1791396300;keyid="kPrK_qmxVWaYVA9wwBF6Iuo3vVzz7TxHCTwXBygrS4k";tag="web-bot-auth"',
          "Signature" => "sig1=:7DkSR5hEn+OkSP8oz3VRGErdVFQ+116tkC1K/B1izELjTexvIHqUDoZw4Jc25C2J4heFz1gewkLd5ykwJG6O" \
            "Aw==:",
        }
        assert_equal(:absent, ShopifyAPI::Webhooks::Rfc9421Validator.detect_signature(wba_only_headers))
        assert(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: body,
            headers: wba_only_headers,
            secrets: [secret],
          ),
        )

        # 4. Malformed Signature-Input + valid legacy HMAC -> FAILS CLOSED
        malformed_headers = {
          "X-Shopify-Hmac-SHA256" => valid_legacy,
          "Signature-Input" => 'shopify-webhook=("unterminated',
          "Signature" => "shopify-webhook=:AAAA:",
        }
        assert_equal(:malformed, ShopifyAPI::Webhooks::Rfc9421Validator.detect_signature(malformed_headers))
        refute(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: body,
            headers: malformed_headers,
            secrets: [secret],
          ),
        )

        # 5. Signature without Signature-Input + valid legacy HMAC -> FAILS CLOSED
        sig_only_headers = {
          "X-Shopify-Hmac-SHA256" => valid_legacy,
          "Signature" => "shopify-webhook=:AAAA:",
        }
        assert_equal(:malformed, ShopifyAPI::Webhooks::Rfc9421Validator.detect_signature(sig_only_headers))
        refute(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: body,
            headers: sig_only_headers,
            secrets: [secret],
          ),
        )

        # 6. Present shopify-webhook-v1 with invalid signature + valid legacy HMAC -> FAILS CLOSED
        vec = WIRE_VECTORS[0]
        bad_sig_headers = vec[:headers].merge(
          "X-Shopify-Hmac-SHA256" => legacy_hmac(vec[:body], vec[:secret]),
          "Signature" => "shopify-webhook=:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=:",
        )
        refute(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: vec[:body],
            headers: bad_sig_headers,
            secrets: [vec[:secret]],
            expected_key_id: vec[:expected_keyid],
            now: vec[:created] + 10,
          ),
        )

        # 7. Present shopify-webhook-v1 with missing Content-Digest + valid legacy HMAC -> FAILS CLOSED
        missing_digest_headers = vec[:headers].reject { |k, _| k == "Content-Digest" }.merge(
          "X-Shopify-Hmac-SHA256" => legacy_hmac(vec[:body], vec[:secret]),
        )
        refute(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: vec[:body],
            headers: missing_digest_headers,
            secrets: [vec[:secret]],
            expected_key_id: vec[:expected_keyid],
            now: vec[:created] + 10,
          ),
        )
      end

      def test_keyid_enforcement_and_escape_hatch
        vec = WIRE_VECTORS[0]
        headers = vec[:headers].merge(
          "X-Shopify-Hmac-SHA256" => legacy_hmac(vec[:body], vec[:secret]),
        )

        # Matching keyid -> passes
        assert(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: vec[:body],
            headers: headers,
            secrets: [vec[:secret]],
            expected_key_id: vec[:expected_keyid],
            now: vec[:created] + 10,
          ),
        )

        # Mismatched keyid -> fails closed (no legacy fallback)
        refute(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: vec[:body],
            headers: headers,
            secrets: [vec[:secret]],
            expected_key_id: "different-api-key",
            now: vec[:created] + 10,
          ),
        )

        # Empty/nil expected_key_id -> skips keyid enforcement
        assert(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: vec[:body],
            headers: headers,
            secrets: [vec[:secret]],
            expected_key_id: nil,
            now: vec[:created] + 10,
          ),
        )

        # Admin webhook with shop:<domain> keyid
        admin_vec = WIRE_VECTORS[2]
        assert(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: admin_vec[:body],
            headers: admin_vec[:headers],
            secrets: [admin_vec[:secret]],
            expected_key_id: "shop:snowdevil.myshopify.com",
            now: admin_vec[:created] + 10,
          ),
        )
        refute(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: admin_vec[:body],
            headers: admin_vec[:headers],
            secrets: [admin_vec[:secret]],
            expected_key_id: "wrong-app-key",
            now: admin_vec[:created] + 10,
          ),
        )
      end

      def test_non_inner_list_signature_input_member_fails_closed
        body = '{"id":1}'
        secret = "test-secret"
        ["shopify-webhook=1;tag=\"shopify-webhook-v1\"", "foo=1"].each do |bad_sig_input|
          headers = {
            "X-Shopify-Topic" => "products/update",
            "X-Shopify-Shop-Domain" => "snowdevil.myshopify.com",
            "X-Shopify-Webhook-Id" => "wh-non-inner-list",
            "X-Shopify-Hmac-SHA256" => legacy_hmac(body, secret),
            "Signature-Input" => bad_sig_input,
            "Signature" => "shopify-webhook=:AAAA:",
          }

          assert_equal(:malformed, ShopifyAPI::Webhooks::Rfc9421Validator.detect_signature(headers))
          refute(
            ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
              raw_body: body,
              headers: headers,
              secrets: [secret],
            ),
          )
        end
      end

      def test_wrong_algorithm_fails_closed_even_with_valid_legacy_hmac
        body = '{"id":1}'
        secret = "test-secret"
        digest = "sha-256=:#{Base64.strict_encode64(OpenSSL::Digest::SHA256.digest(body))}:"
        sig_params = '("content-digest" "x-shopify-webhook-id");created=1791396000;expires=1791396300;' \
          'keyid="app-key";alg="hmac-sha512";tag="shopify-webhook-v1"'
        sig_base = "\"content-digest\": #{digest}\n\"x-shopify-webhook-id\": wh-alg\n" \
          "\"@signature-params\": #{sig_params}"
        sig_b64 = Base64.strict_encode64(OpenSSL::HMAC.digest("sha256", secret, sig_base))

        headers = {
          "Content-Digest" => digest,
          "X-Shopify-Webhook-Id" => "wh-alg",
          "X-Shopify-Hmac-SHA256" => legacy_hmac(body, secret),
          "Signature-Input" => "shopify-webhook=#{sig_params}",
          "Signature" => "shopify-webhook=:#{sig_b64}:",
        }

        refute(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: body,
            headers: headers,
            secrets: [secret],
            expected_key_id: "app-key",
            now: 1791396010,
          ),
        )
      end

      def test_non_string_rfc8941_params_for_tag_alg_keyid_are_rejected
        body = '{"id":1}'
        secret = "test-secret"
        digest = "sha-256=:#{Base64.strict_encode64(OpenSSL::Digest::SHA256.digest(body))}:"

        # Token tag is not a String tag="shopify-webhook-v1"
        token_tag_headers = {
          "Signature-Input" => '("content-digest" "x-shopify-webhook-id");created=1791396000;' \
            'expires=1791396300;alg="hmac-sha256";tag=shopify-webhook-v1'.sub(/\A/, "shopify-webhook="),
          "Signature" => "shopify-webhook=:AAAA:",
        }
        assert_equal(:absent, ShopifyAPI::Webhooks::Rfc9421Validator.detect_signature(token_tag_headers))

        # Token alg / keyid must be rejected even with a valid signature over the base
        [
          '("content-digest" "x-shopify-webhook-id");created=1791396000;expires=1791396300;' \
            'keyid="app-key";alg=hmac-sha256;tag="shopify-webhook-v1"',
          '("content-digest" "x-shopify-webhook-id");created=1791396000;expires=1791396300;' \
            'keyid=app-key;alg="hmac-sha256";tag="shopify-webhook-v1"',
        ].each do |sig_params|
          sig_base = "\"content-digest\": #{digest}\n\"x-shopify-webhook-id\": wh-tok\n" \
            "\"@signature-params\": #{sig_params}"
          sig_b64 = Base64.strict_encode64(OpenSSL::HMAC.digest("sha256", secret, sig_base))
          headers = {
            "Content-Digest" => digest,
            "X-Shopify-Webhook-Id" => "wh-tok",
            "Signature-Input" => "shopify-webhook=#{sig_params}",
            "Signature" => "shopify-webhook=:#{sig_b64}:",
          }

          refute(
            ShopifyAPI::Webhooks::Rfc9421Validator.validate(
              raw_body: body,
              headers: headers,
              secrets: [secret],
              expected_key_id: "app-key",
              now: 1791396010,
            ),
          )
        end
      end

      def test_empty_shopify_hmac_header_falls_through_to_valid_x_shopify_hmac
        body = '{"id":1}'
        secret = "test-secret"
        headers = {
          "Shopify-Hmac-SHA256" => "",
          "X-Shopify-Hmac-SHA256" => legacy_hmac(body, secret),
        }

        assert(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: body,
            headers: headers,
            secrets: [secret],
          ),
        )
      end

      def test_blank_signature_input_fails_closed
        body = '{"id":1}'
        secret = "test-secret"
        headers = {
          "X-Shopify-Hmac-SHA256" => legacy_hmac(body, secret),
          "Signature-Input" => "",
        }

        assert_equal(:malformed, ShopifyAPI::Webhooks::Rfc9421Validator.detect_signature(headers))
        refute(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: body,
            headers: headers,
            secrets: [secret],
          ),
        )
      end

      def test_missing_or_empty_keyid_is_rejected_even_without_expected_key_id
        body = '{"id":1}'
        secret = "test-secret"
        digest = "sha-256=:#{Base64.strict_encode64(OpenSSL::Digest::SHA256.digest(body))}:"

        ["", ';keyid=""'].each do |keyid_fragment|
          sig_params = "(\"content-digest\" \"x-shopify-webhook-id\");created=1791396000;expires=1791396300" \
            "#{keyid_fragment};alg=\"hmac-sha256\";tag=\"shopify-webhook-v1\""
          sig_base = "\"content-digest\": #{digest}\n\"x-shopify-webhook-id\": wh-nokey\n" \
            "\"@signature-params\": #{sig_params}"
          sig_b64 = Base64.strict_encode64(OpenSSL::HMAC.digest("sha256", secret, sig_base))

          headers = {
            "Content-Digest" => digest,
            "X-Shopify-Webhook-Id" => "wh-nokey",
            "Signature-Input" => "shopify-webhook=#{sig_params}",
            "Signature" => "shopify-webhook=:#{sig_b64}:",
          }

          refute(
            ShopifyAPI::Webhooks::Rfc9421Validator.validate(
              raw_body: body,
              headers: headers,
              secrets: [secret],
              now: 1791396010,
            ),
          )
        end
      end

      def test_invalid_utf8_and_mixed_encoding_headers_fail_closed_without_raising
        body = '{"id":1}'
        secret = "test-secret"
        bad_utf8 = "shopify-webhook=(\"\xff\")".dup.force_encoding("UTF-8")

        # Invalid UTF-8 in Signature-Input
        headers_bad_input = {
          "Signature-Input" => bad_utf8,
          "Signature" => "shopify-webhook=:AAAA:",
          "X-Shopify-Hmac-SHA256" => legacy_hmac(body, secret),
        }
        assert_equal(:malformed, ShopifyAPI::Webhooks::Rfc9421Validator.detect_signature(headers_bad_input))
        refute(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: body,
            headers: headers_bad_input,
            secrets: [secret],
          ),
        )

        # Direct parser call with invalid UTF-8 returns nil
        assert_nil(ShopifyAPI::Webhooks::StructuredFields.parse_dictionary(bad_utf8))

        # Invalid UTF-8 in header key is safely ignored
        bad_key = "X-Bad-\xff".dup.force_encoding("UTF-8")
        normalized = ShopifyAPI::Webhooks::Rfc9421Validator.normalize_headers(
          bad_key => "val",
          "Content-Type" => "json",
        )
        assert_equal({ "content-type" => "json" }, normalized)

        # Invalid UTF-8 or CRLF in a covered header value fails closed
        now = 1791396010
        signed = sign_webhook(
          body: body,
          headers: {
            "Content-Type" => "application/json",
            "X-Shopify-Webhook-Id" => "wh-enc",
          },
          secret: secret,
          key_id: "app-key",
          created: now - 5,
          expires: now + 295,
        )
        [
          "bad-\xff".dup.force_encoding("UTF-8"),
          "bad\r\nheader",
          "caf\xC3\xA9".dup.force_encoding("ASCII-8BIT"),
        ].each do |bad_val|
          refute(
            ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
              raw_body: body,
              headers: signed.merge("Content-Type" => bad_val),
              secrets: [secret],
              expected_key_id: "app-key",
              now: now,
            ),
          )
        end
      end

      def test_array_string_headers_do_not_downgrade_and_case_aliases_fold
        body = '{"id":1}'
        secret = "test-secret"
        now = 1791396010

        # Invalid RFC 9421 inside Array[String] must fail closed, never fall back to legacy HMAC
        downgrade_headers = {
          "Signature-Input" => [
            'shopify-webhook=("content-digest" "x-shopify-webhook-id");created=1791396000;expires=1791396300;' \
              'keyid="app-key";alg="hmac-sha256";tag="shopify-webhook-v1"',
          ],
          "Signature" => ["shopify-webhook=:AAAA:"],
          "X-Shopify-Webhook-Id" => ["wh-arr"],
          "X-Shopify-Hmac-SHA256" => legacy_hmac(body, secret),
          "rack.version" => [1, 3],
        }
        assert_equal(:present, ShopifyAPI::Webhooks::Rfc9421Validator.detect_signature(downgrade_headers))
        refute(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: body,
            headers: downgrade_headers,
            secrets: [secret],
            expected_key_id: "app-key",
            now: now,
          ),
        )

        # Case-aliased headers fold with ", "
        folded = ShopifyAPI::Webhooks::Rfc9421Validator.normalize_headers(
          "Signature-Input" => "a=1",
          "signature-input" => "b=2",
        )
        assert_equal("a=1, b=2", folded["signature-input"])
      end

      def test_invalid_base64_multibyte_binary_body_and_replay_window_boundaries
        secret = "test-secret"
        utf8_body = '{"note":"café 🚀"}'
        binary_body = utf8_body.b
        now = 1791396000

        # Multibyte ASCII-8BIT raw_body (as from Rails request.raw_post) verifies cleanly
        signed = sign_webhook(
          body: binary_body,
          headers: {
            "Content-Type" => "application/json",
            "X-Shopify-Webhook-Id" => "wh-bin",
          },
          secret: secret,
          key_id: "app-key",
          created: now,
          expires: now + 300,
        )
        assert(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: binary_body,
            headers: signed,
            secrets: [secret],
            expected_key_id: "app-key",
            now: now - 30, # exact lower skew boundary passes
          ),
        )
        refute(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: binary_body,
            headers: signed,
            secrets: [secret],
            expected_key_id: "app-key",
            now: now - 31, # beyond lower skew fails
          ),
        )

        # created > expires fails
        inverted = sign_webhook(
          body: utf8_body,
          headers: { "Content-Type" => "application/json", "X-Shopify-Webhook-Id" => "wh-inv" },
          secret: secret,
          key_id: "app-key",
          created: now + 100,
          expires: now + 50,
        )
        refute(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: utf8_body,
            headers: inverted,
            secrets: [secret],
            expected_key_id: "app-key",
            now: now + 75,
          ),
        )

        # Invalid / unpadded / embedded-whitespace base64 rejected in Content-Digest and Signature
        ["sha-256=:AAA:", "sha-256=:AA A=:"].each do |bad_digest|
          refute(
            ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
              raw_body: binary_body,
              headers: signed.merge("Content-Digest" => bad_digest),
              secrets: [secret],
              expected_key_id: "app-key",
              now: now,
            ),
          )
        end
        ["shopify-webhook=:AAA:", "shopify-webhook=1"].each do |bad_sig|
          refute(
            ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
              raw_body: binary_body,
              headers: signed.merge("Signature" => bad_sig),
              secrets: [secret],
              expected_key_id: "app-key",
              now: now,
            ),
          )
        end
      end

      def test_canonicalizes_signature_params_with_equivalent_rfc8941_whitespace
        vec = WIRE_VECTORS.first
        spaced_sig_input = vec[:headers]["Signature-Input"]
          .sub('=("', '=( "')
          .sub('" "', '"  "')
          .sub('");', '" ); ')
          .sub(";expires=", "; expires=")

        assert(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: vec[:body],
            headers: vec[:headers].merge("Signature-Input" => spaced_sig_input),
            secrets: [vec[:secret]],
            expected_key_id: vec[:expected_key_id],
            now: vec[:created] + 10,
          ),
        )
      end

      def test_legacy_hmac_accepts_unpadded_base64_for_backwards_compatibility
        body = '{"id":1}'
        secret = "test-secret"
        unpadded = legacy_hmac(body, secret).delete("=")

        assert(
          ShopifyAPI::Webhooks::Rfc9421Validator.validate_request(
            raw_body: body,
            headers: { "X-Shopify-Hmac-SHA256" => unpadded },
            secrets: [secret],
          ),
        )
      end
    end
  end
end
