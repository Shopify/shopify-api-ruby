# typed: false
# frozen_string_literal: true

require_relative "../test_helper.rb"
require_relative "registry_test_queries.rb"

module ShopifyAPITest
  module Webhooks
    class RegistryTest < Test::Unit::TestCase
      include RegistryTestQueries
      include TestHelpers::Rfc9421WebhookHelper
      def setup
        super
        @topic = "some/topic"
        @shop = "shop.myshopify.com"

        hmac = OpenSSL::HMAC.digest(
          OpenSSL::Digest.new("sha256"),
          ShopifyAPI::Context.api_secret_key,
          "{}",
        )

        @headers = {
          "x-shopify-topic" => @topic,
          "x-shopify-hmac-sha256" => Base64.encode64(hmac),
          "x-shopify-shop-domain" => @shop,
          "x-shopify-webhook-id" => "b1234-eefd-4c9e-9520-049845a02082",
          "x-shopify-api-version" => "2024-01",
        }

        @webhook_request = ShopifyAPI::Webhooks::Request.new(raw_body: "{}", headers: @headers)
        @session = ShopifyAPI::Auth::Session.new(shop: ShopifyAPI::Context.host_name, access_token: "access_token")
        @url = "#{ShopifyAPI::Context.host}/admin/api/#{ShopifyAPI::Context.api_version}/graphql.json"
      end

      VALID_PROTOCOL_ADDRESSES = {
        http: ["test-webhooks", "https://app-address.com/test-webhooks", "app-address.com/test-webhooks"],
        pub_sub: ["pubsub://my-project-id:my-topic-id"],
        event_bridge: ["test-webhooks"],
      }

      VALID_PROTOCOL_ADDRESSES.each do |protocol, addresses|
        addresses.each do |address|
          define_method("test_#{protocol}_no_registration_if_identical_webhook_exists_with_address_#{address}") do
            # Given
            setup_queries_and_responses(
              [queries[protocol][:check_query]],
              [queries[protocol][:check_existing_response_with_attributes]],
            )

            # When
            update_registration_response = add_and_register_webhook(
              protocol,
              address,
              fields: "field1, field2",
              metafield_namespaces: ["namespace1", "namespace2"],
              filter: "id:*",
            )

            # Then
            assert_nil(update_registration_response.body)
          end

          define_method("test_#{protocol}_add_registration_with_address_#{address}") do
            # Given
            setup_queries_and_responses(
              [queries[protocol][:check_query], queries[protocol][:register_add_query]],
              [queries[protocol][:check_empty_response], queries[protocol][:register_add_response]],
            )

            # When
            update_registration_response = add_and_register_webhook(
              protocol,
              address,
              fields: ["field1", "field2"],
              metafield_namespaces: ["namespace1", "namespace2"],
              filter: "id:*",
            )

            # Then
            assert(update_registration_response.success)
            assert_equal(queries[protocol][:register_add_response], update_registration_response.body)
          end

          define_method("test_#{protocol}_update_registration_address_with_original_address_#{address}") do
            # Given
            setup_queries_and_responses(
              [queries[protocol][:check_query], queries[protocol][:register_update_query]],
              [queries[protocol][:check_existing_response], queries[protocol][:register_update_response]],
            )

            # When
            update_registration_response = add_and_register_webhook(
              protocol,
              address + "-updated",
            )

            # Then
            assert(update_registration_response.success)
            assert_equal(queries[protocol][:register_update_response], update_registration_response.body)
          end

          define_method("test_#{protocol}_update_registration_fields_with_address_#{address}") do
            # Given
            setup_queries_and_responses(
              [queries[protocol][:check_query], queries[protocol][:register_update_query_with_fields]],
              [queries[protocol][:check_existing_response], queries[protocol][:register_update_with_fields_response]],
            )

            # When
            update_registration_response = add_and_register_webhook(
              protocol,
              address,
              fields: "field1, field2, field3",
            )

            # Then
            assert(update_registration_response.success)
            assert_equal(queries[protocol][:register_update_with_fields_response], update_registration_response.body)
          end

          define_method("test_#{protocol}_update_registration_fields_array_with_address_#{address}") do
            # Given
            setup_queries_and_responses(
              [queries[protocol][:check_query], queries[protocol][:register_update_query_with_fields]],
              [queries[protocol][:check_existing_response], queries[protocol][:register_update_with_fields_response]],
            )

            # When
            update_registration_response = add_and_register_webhook(
              protocol,
              address,
              fields: ["field1", "field2", "field3"],
            )

            # Then
            assert(update_registration_response.success)
            assert_equal(queries[protocol][:register_update_with_fields_response], update_registration_response.body)
          end

          define_method("test_#{protocol}_update_registration_metafield_namespaces_with_address_#{address}") do
            # Given
            setup_queries_and_responses(
              [queries[protocol][:check_query], queries[protocol][:register_update_query_with_metafield_namespaces]],
              [queries[protocol][:check_existing_response],
               queries[protocol][:register_update_with_metafield_namespaces_response],],
            )

            # When
            update_registration_response = add_and_register_webhook(
              protocol,
              address,
              metafield_namespaces: ["namespace1", "namespace2", "namespace3"],
            )

            # Then
            assert(update_registration_response.success)
            assert_equal(queries[protocol][:register_update_with_metafield_namespaces_response],
              update_registration_response.body)
          end

          define_method("test_#{protocol}_update_registration_filter_with_address_#{address}") do
            # Given
            setup_queries_and_responses(
              [queries[protocol][:check_query], queries[protocol][:register_update_query_with_filter]],
              [queries[protocol][:check_existing_response],
               queries[protocol][:register_update_with_filter_response],],
            )

            # When
            update_registration_response = add_and_register_webhook(
              protocol,
              address,
              filter: "id:*",
            )

            # Then
            assert(update_registration_response.success)
            assert_equal(queries[protocol][:register_update_with_filter_response],
              update_registration_response.body)
          end

          define_method("test_raises_on_#{protocol}_registration_check_error_with_address_#{address}") do
            # Given
            ShopifyAPI::Webhooks::Registry.clear
            body = { query: queries[protocol][:check_query], variables: nil }

            stub_request(:post, @url)
              .with(body: JSON.dump(body))
              .to_return(status: 304)

            # When
            ShopifyAPI::Webhooks::Registry.add_registration(
              topic: @topic,
              delivery_method: protocol,
              path: address,
              handler: TestHelpers::FakeWebhookHandler.new(
                lambda do |data|
                end,
              ),
            )

            # Then
            assert_raises(StandardError) do
              ShopifyAPI::Webhooks::Registry.register_all(
              session: @session,
            )
            end
          end
        end
      end

      def test_add_http_registration_without_handler
        assert_raises(ShopifyAPI::Errors::InvalidWebhookRegistrationError) do
          ShopifyAPI::Webhooks::Registry.add_registration(topic: @topic, path: "path", delivery_method: :http)
        end
      end

      def test_process
        handler_called = false

        handler = TestHelpers::FakeWebhookHandler.new(
          lambda do |data|
            assert_equal(@topic, data.topic)
            assert_equal(@shop, data.shop)
            assert_equal({}, data.body)
            assert_equal(@headers["x-shopify-webhook-id"], data.webhook_id)
            assert_equal(@headers["x-shopify-api-version"], data.api_version)
            handler_called = true
          end,
        )

        ShopifyAPI::Webhooks::Registry.add_registration(
          topic: @topic, path: "path", delivery_method: :http, handler: handler,
        )

        ShopifyAPI::Webhooks::Registry.process(@webhook_request)

        assert(handler_called)
      end

      def test_process_with_response_as_struct
        modify_context(response_as_struct: true)

        handler_called = false

        handler = TestHelpers::FakeWebhookHandler.new(
          lambda do |data|
            assert_equal(@topic, data.topic)
            assert_equal(@shop, data.shop)
            assert_equal({}, data.body)
            assert_equal(@headers["x-shopify-webhook-id"], data.webhook_id)
            assert_equal(@headers["x-shopify-api-version"], data.api_version)
            handler_called = true
          end,
        )

        ShopifyAPI::Webhooks::Registry.add_registration(
          topic: @topic, path: "path", delivery_method: :http, handler: handler,
        )

        ShopifyAPI::Webhooks::Registry.process(@webhook_request)

        assert(handler_called)
      end

      def test_process_with_new_format_headers
        handler_called = false

        handler = TestHelpers::FakeWebhookHandler.new(
          lambda do |data|
            assert_equal(@topic, data.topic)
            assert_equal(@shop, data.shop)
            assert_equal({}, data.body)
            assert_equal("b1234-eefd-4c9e-9520-049845a02082", data.webhook_id)
            assert_equal("2024-01", data.api_version)
            handler_called = true
          end,
        )

        ShopifyAPI::Webhooks::Registry.add_registration(
          topic: @topic, path: "path", delivery_method: :http, handler: handler,
        )

        hmac = OpenSSL::HMAC.digest(
          OpenSSL::Digest.new("sha256"),
          ShopifyAPI::Context.api_secret_key,
          "{}",
        )

        new_format_headers = {
          "shopify-topic" => @topic,
          "shopify-hmac-sha256" => Base64.encode64(hmac),
          "shopify-shop-domain" => @shop,
          "shopify-webhook-id" => "b1234-eefd-4c9e-9520-049845a02082",
          "shopify-api-version" => "2024-01",
        }

        webhook_request = ShopifyAPI::Webhooks::Request.new(raw_body: "{}", headers: new_format_headers)
        ShopifyAPI::Webhooks::Registry.process(webhook_request)

        assert(handler_called)
      end

      def test_process_hmac_validation_fails
        headers = {
          "x-shopify-topic" => "some/topic",
          "x-shopify-hmac-sha256" => "invalid",
          "x-shopify-shop-domain" => "shop.myshopify.com",
        }

        assert_raises(ShopifyAPI::Errors::InvalidWebhookError) do
          ShopifyAPI::Webhooks::Registry.process(ShopifyAPI::Webhooks::Request.new(raw_body: "{}", headers: headers))
        end
      end

      def test_process_rejects_webhook_when_api_secret_key_is_empty
        modify_context(api_secret_key: "", old_api_secret_key: nil)
        handler_called = false
        handler = TestHelpers::FakeWebhookHandler.new(->(_data) { handler_called = true })
        ShopifyAPI::Webhooks::Registry.add_registration(
          topic: "products/create",
          delivery_method: :http,
          path: "webhooks",
          handler: handler,
        )

        body = '{"id":1}'
        forged_hmac = Base64.strict_encode64(OpenSSL::HMAC.digest(OpenSSL::Digest.new("sha256"), "", body))
        headers = {
          "x-shopify-topic" => "products/create",
          "x-shopify-hmac-sha256" => forged_hmac,
          "x-shopify-shop-domain" => "shop.myshopify.com",
        }

        assert_raises(ShopifyAPI::Errors::InvalidWebhookError) do
          ShopifyAPI::Webhooks::Registry.process(ShopifyAPI::Webhooks::Request.new(raw_body: body, headers: headers))
        end
        refute(handler_called)
      end

      def test_process_requires_a_json_object_body
        ShopifyAPI::Webhooks::Rfc9421Validator.stubs(:validate_request).returns(true)

        ["[]", '"text"', "{", ' {"id":1}', "\n{\"id\":1}"].each do |body|
          request = ShopifyAPI::Webhooks::Request.new(raw_body: body, headers: @headers)
          error = assert_raises(ShopifyAPI::Errors::InvalidWebhookError) do
            ShopifyAPI::Webhooks::Registry.process(request)
          end

          assert_equal("Webhook body is not a JSON object.", error.message)
        end
      end

      def test_process_no_handler
        @headers["x-shopify-topic"] = "non_registered_topic"

        assert_raises(ShopifyAPI::Errors::NoWebhookHandler) do
          ShopifyAPI::Webhooks::Registry.process(ShopifyAPI::Webhooks::Request.new(raw_body: "{}", headers: @headers))
        end
      end

      def test_process_with_valid_rfc9421_signature_and_no_legacy_hmac
        handler_called = false
        handler = TestHelpers::FakeWebhookHandler.new(->(_data) { handler_called = true })
        ShopifyAPI::Webhooks::Registry.add_registration(
          topic: @topic, path: "path", delivery_method: :http, handler: handler,
        )

        body = '{"id":1}'
        headers = build_rfc9421_headers(
          body: body,
          secret: ShopifyAPI::Context.api_secret_key,
          key_id: ShopifyAPI::Context.api_key,
        )

        request = ShopifyAPI::Webhooks::Request.new(raw_body: body, headers: headers)
        ShopifyAPI::Webhooks::Registry.process(request)

        assert(handler_called)
      end

      def test_process_with_rfc9421_old_api_secret_key_rotation
        modify_context(old_api_secret_key: "OLD_SECRET_KEY")
        handler_called = false
        handler = TestHelpers::FakeWebhookHandler.new(->(_data) { handler_called = true })
        ShopifyAPI::Webhooks::Registry.add_registration(
          topic: @topic, path: "path", delivery_method: :http, handler: handler,
        )

        body = '{"id":1}'
        headers = build_rfc9421_headers(
          body: body,
          secret: "OLD_SECRET_KEY",
          key_id: ShopifyAPI::Context.api_key,
        )

        request = ShopifyAPI::Webhooks::Request.new(raw_body: body, headers: headers)
        ShopifyAPI::Webhooks::Registry.process(request)

        assert(handler_called)
      end

      def test_process_enforces_api_key_as_default_keyid_and_supports_webhook_key_id_override
        handler_called = false
        handler = TestHelpers::FakeWebhookHandler.new(->(_data) { handler_called = true })
        ShopifyAPI::Webhooks::Registry.add_registration(
          topic: @topic, path: "path", delivery_method: :http, handler: handler,
        )

        body = '{"id":1}'
        admin_headers = build_rfc9421_headers(
          body: body,
          secret: ShopifyAPI::Context.api_secret_key,
          key_id: "shop:#{@shop}",
        )

        # Rejected by default because keyid != Context.api_key
        assert_raises(ShopifyAPI::Errors::InvalidWebhookError) do
          ShopifyAPI::Webhooks::Registry.process(
            ShopifyAPI::Webhooks::Request.new(raw_body: body, headers: admin_headers),
          )
        end
        refute(handler_called)

        # Accepted when Context.webhook_key_id is set
        modify_context(webhook_key_id: "shop:#{@shop}")
        ShopifyAPI::Webhooks::Registry.process(
          ShopifyAPI::Webhooks::Request.new(raw_body: body, headers: admin_headers),
        )
        assert(handler_called)
      end

      def test_process_explicit_expected_key_id_and_secrets_override_context
        calls = 0
        handler = TestHelpers::FakeWebhookHandler.new(->(_data) { calls += 1 })
        ShopifyAPI::Webhooks::Registry.add_registration(
          topic: @topic, path: "path", delivery_method: :http, handler: handler,
        )

        body = '{"id":1}'
        headers = build_rfc9421_headers(
          body: body,
          secret: "override-secret",
          key_id: "shop:override.myshopify.com",
        )
        request = ShopifyAPI::Webhooks::Request.new(raw_body: body, headers: headers)

        # Explicit expected_key_id: and secrets: take precedence over Context
        ShopifyAPI::Webhooks::Registry.process(
          request,
          expected_key_id: "shop:override.myshopify.com",
          secrets: ["override-secret"],
        )
        assert_equal(1, calls)
      end

      def test_process_with_verify_false_dispatches_once_and_still_rejects_non_json_object
        calls = 0
        handler = TestHelpers::FakeWebhookHandler.new(->(_data) { calls += 1 })
        ShopifyAPI::Webhooks::Registry.add_registration(
          topic: @topic, path: "path", delivery_method: :http, handler: handler,
        )

        body = '{"id":1}'
        bad_sig_headers = build_rfc9421_headers(
          body: body,
          secret: "wrong-secret",
          key_id: "wrong-key",
        )
        ShopifyAPI::Webhooks::Registry.process(
          ShopifyAPI::Webhooks::Request.new(raw_body: body, headers: bad_sig_headers),
          verify: false,
        )
        assert_equal(1, calls)

        assert_raises(ShopifyAPI::Errors::InvalidWebhookError) do
          ShopifyAPI::Webhooks::Registry.process(
            ShopifyAPI::Webhooks::Request.new(raw_body: "[]", headers: bad_sig_headers),
            verify: false,
          )
        end
        assert_equal(1, calls)
      end

      def test_process_fails_closed_on_expired_rfc9421_even_with_valid_legacy_hmac
        body = '{"id":1}'
        expired_headers = build_rfc9421_headers(
          body: body,
          secret: ShopifyAPI::Context.api_secret_key,
          key_id: ShopifyAPI::Context.api_key,
          created: Time.now.to_i - 600,
          expires: Time.now.to_i - 300,
        ).merge(
          "x-shopify-hmac-sha256" => legacy_hmac(body, ShopifyAPI::Context.api_secret_key),
        )

        assert_raises(ShopifyAPI::Errors::InvalidWebhookError) do
          ShopifyAPI::Webhooks::Registry.process(
            ShopifyAPI::Webhooks::Request.new(raw_body: body, headers: expired_headers),
          )
        end
      end

      def test_register_topic_not_not_registry
        assert_raises(ShopifyAPI::Errors::InvalidWebhookRegistrationError) do
          ShopifyAPI::Webhooks::Registry.register(topic: "not-registered", session: @session)
        end
      end

      def test_unregister_success
        setup_queries_and_responses(
          [queries[:fetch_id_query], queries[:delete_query]],
          [queries[:fetch_id_response], queries[:delete_response]],
        )

        delete_response = ShopifyAPI::Webhooks::Registry.unregister(
          topic: "some/topic",
          session: @session,
        )

        assert_equal(queries[:delete_response], delete_response)
      end

      def test_unregister_fail_with_errors
        setup_queries_and_responses(
          [queries[:fetch_id_query], queries[:delete_query]],
          [queries[:fetch_id_response], queries[:delete_response_with_errors]],
        )

        exception = assert_raises(ShopifyAPI::Errors::WebhookRegistrationError) do
          ShopifyAPI::Webhooks::Registry.unregister(
            topic: "some/topic",
            session: @session,
          )
        end
        assert_equal("Failed to delete webhook from Shopify: some error", exception.message)
      end

      def test_unregister_fail_with_user_errors
        setup_queries_and_responses(
          [queries[:fetch_id_query], queries[:delete_query]],
          [queries[:fetch_id_response], queries[:delete_response_with_user_errors]],
        )

        exception = assert_raises(ShopifyAPI::Errors::WebhookRegistrationError) do
          ShopifyAPI::Webhooks::Registry.unregister(
            topic: "some/topic",
            session: @session,
          )
        end
        assert_equal("Failed to delete webhook from Shopify: some error", exception.message)
      end

      def test_unregister_to_mandatory_topics_are_skipped
        ShopifyAPI::Clients::Graphql::Admin.expects(:new).never

        ShopifyAPI::Webhooks::Registry::MANDATORY_TOPICS.each do |topic|
          ShopifyAPI::Webhooks::Registry.unregister(
            topic: topic,
            session: @session,
          )
        end
      end

      def test_get_webhook_id_success
        setup_queries_and_responses([queries[:fetch_id_query]], [queries[:fetch_id_response]])

        webhook_id_response = ShopifyAPI::Webhooks::Registry.get_webhook_id(
          topic: "some/topic",
          client: ShopifyAPI::Clients::Graphql::Admin.new(session: @session),
        )
        assert_equal(
          queries[:fetch_id_response]["data"]["webhookSubscriptions"]["edges"][0]["node"]["id"],
          webhook_id_response,
        )
      end

      def test_get_webhook_id_success_for_event
        setup_queries_and_responses([queries[:fetch_id_event_query]], [queries[:fetch_id_response]])

        webhook_id_response = ShopifyAPI::Webhooks::Registry.get_webhook_id(
          topic: "domain.sub_domain.something_happened",
          client: ShopifyAPI::Clients::Graphql::Admin.new(session: @session),
        )
        assert_equal(
          queries[:fetch_id_response]["data"]["webhookSubscriptions"]["edges"][0]["node"]["id"],
          webhook_id_response,
        )
      end

      def test_get_webhook_id_not_found
        setup_queries_and_responses([queries[:fetch_id_query]], [queries[:fetch_id_response_not_found]])

        webhook_id_response = ShopifyAPI::Webhooks::Registry.get_webhook_id(
          topic: "some/topic",
          client: ShopifyAPI::Clients::Graphql::Admin.new(session: @session),
        )
        assert_nil(webhook_id_response)
      end

      def test_get_webhook_id_with_graphql_errors
        setup_queries_and_responses([queries[:fetch_id_query]], [queries[:fetch_id_response_with_errors]])

        exception = assert_raises(ShopifyAPI::Errors::WebhookRegistrationError) do
          ShopifyAPI::Webhooks::Registry.get_webhook_id(
            topic: "some/topic",
            client: ShopifyAPI::Clients::Graphql::Admin.new(session: @session),
          )
        end
        assert_equal("Failed to fetch webhook from Shopify: some error", exception.message)
      end

      def test_registrations_to_mandatory_topics_are_ignored
        ShopifyAPI::Webhooks::Registry.clear

        ShopifyAPI::Clients::Graphql::Admin.expects(:new).never

        ShopifyAPI::Webhooks::Registry::MANDATORY_TOPICS.each do |topic|
          ShopifyAPI::Webhooks::Registry.register(
            topic: topic,
            session: @session,
          )
        end
      end

      private

      def build_rfc9421_headers(body:, secret:, key_id:, created: Time.now.to_i, expires: Time.now.to_i + 300)
        sign_webhook(
          body: body,
          headers: {
            "content-type" => "application/json",
            "x-shopify-topic" => @topic,
            "x-shopify-shop-domain" => @shop,
            "x-shopify-webhook-id" => "b1234-eefd-4c9e-9520-049845a02082",
            "x-shopify-api-version" => "2024-01",
          },
          secret: secret,
          key_id: key_id,
          created: created,
          expires: expires,
        )
      end

      def setup_queries_and_responses(queries, responses)
        ShopifyAPI::Webhooks::Registry.clear
        queries.zip(responses).each do |query, response|
          stub_request(:post, @url)
            .with(body: JSON.dump({ query: query, variables: nil }))
            .to_return({ status: 200, body: JSON.dump(response) })
        end
      end

      def add_and_register_webhook(protocol, address, fields: nil, metafield_namespaces: nil, filter: nil)
        ShopifyAPI::Webhooks::Registry.add_registration(
          topic: @topic,
          delivery_method: protocol,
          path: address,
          handler: TestHelpers::FakeWebhookHandler.new(
            lambda do |data|
            end,
          ),
          fields: fields,
          metafield_namespaces: metafield_namespaces,
          filter: filter,
        )
        update_registration_response = ShopifyAPI::Webhooks::Registry.register_all(
          session: @session,
        )[0]

        update_registration_response
      end
    end

    class RegistryUriTest < Test::Unit::TestCase
      include RegistryTestQueries

      URI_API_VERSION = "2025-10"

      def setup
        super
        modify_context(api_version: URI_API_VERSION)
        @topic = "some/topic"
        @session = ShopifyAPI::Auth::Session.new(
          shop: ShopifyAPI::Context.host_name,
          access_token: "access_token",
        )
        @url = "#{ShopifyAPI::Context.host}/admin/api/#{ShopifyAPI::Context.api_version}/graphql.json"
      end

      RegistryTest::VALID_PROTOCOL_ADDRESSES.each do |protocol, addresses|
        addresses.each do |address|
          define_method("test_#{protocol}_no_registration_if_identical_uri_webhook_exists_with_address_#{address}") do
            setup_queries_and_responses(
              [uri_queries[protocol][:check_query]],
              [uri_queries[protocol][:check_existing_response_with_attributes]],
            )

            response = add_and_register_webhook(
              protocol,
              address,
              fields: "field1, field2",
              metafield_namespaces: ["namespace1", "namespace2"],
              filter: "id:*",
            )

            assert_nil(response.body)
          end

          define_method("test_#{protocol}_add_registration_with_uri_and_address_#{address}") do
            setup_queries_and_responses(
              [uri_queries[protocol][:check_query], uri_queries[protocol][:register_add_query]],
              [uri_queries[protocol][:check_empty_response], uri_queries[protocol][:register_add_response]],
            )

            response = add_and_register_webhook(
              protocol,
              address,
              fields: ["field1", "field2"],
              metafield_namespaces: ["namespace1", "namespace2"],
              filter: "id:*",
            )

            assert(response.success)
            assert_equal(uri_queries[protocol][:register_add_response], response.body)
          end

          define_method("test_#{protocol}_update_registration_uri_with_address_#{address}") do
            setup_queries_and_responses(
              [uri_queries[protocol][:check_query], uri_queries[protocol][:register_update_query]],
              [uri_queries[protocol][:check_existing_response], uri_queries[protocol][:register_update_response]],
            )

            response = add_and_register_webhook(protocol, address + "-updated")

            assert(response.success)
            assert_equal(uri_queries[protocol][:register_update_response], response.body)
          end
        end
      end

      def test_http_add_registration_with_uri_and_include_fields
        setup_queries_and_responses(
          [uri_queries[:http][:check_query], uri_queries[:http][:register_add_with_fields_query]],
          [uri_queries[:http][:check_empty_response], uri_queries[:http][:register_add_with_fields_response]],
        )

        response = add_and_register_webhook(
          :http,
          "https://app-address.com/test-webhooks",
          fields: ["field1", "field2"],
        )

        assert(response.success)
        assert_equal(uri_queries[:http][:register_add_with_fields_response], response.body)
      end

      def test_2025_07_uses_legacy_fields_and_mutations
        modify_context(api_version: "2025-07")
        webhook_id = "gid://shopify/WebhookSubscription/12345"

        http = build_registration(:http, "https://app-address.com/test-webhooks")
        pub_sub = build_registration(:pub_sub, "pubsub://my-project-id:my-topic-id")
        event_bridge = build_registration(:event_bridge, "test-webhooks")

        assert_equal({ callbackUrl: "https://app-address.com/test-webhooks" }, http.subscription_args)
        assert_equal({ pubSubProject: "my-project-id", pubSubTopic: "my-topic-id" }, pub_sub.subscription_args)
        assert_equal({ arn: "test-webhooks" }, event_bridge.subscription_args)
        assert_equal("pubSubWebhookSubscriptionCreate", pub_sub.mutation_name(nil))
        assert_equal("pubSubWebhookSubscriptionUpdate", pub_sub.mutation_name(webhook_id))
        assert_equal("eventBridgeWebhookSubscriptionCreate", event_bridge.mutation_name(nil))
        assert_equal("eventBridgeWebhookSubscriptionUpdate", event_bridge.mutation_name(webhook_id))
        [http, pub_sub, event_bridge].each do |registration|
          assert_includes(registration.build_check_query, "endpoint")
          refute_includes(registration.build_check_query, "uri")
        end
      end

      def test_2025_10_uses_uri_fields_and_mutations
        assert_uri_queries
      end

      def test_2026_01_uses_uri_fields_and_mutations
        modify_context(api_version: "2026-01")
        assert_uri_queries
      end

      def test_unstable_uses_uri_fields_and_mutations
        modify_context(api_version: "unstable")
        assert_uri_queries
      end

      private

      def assert_uri_queries
        webhook_id = "gid://shopify/WebhookSubscription/12345"

        http = build_registration(:http, "https://app-address.com/test-webhooks")
        pub_sub = build_registration(:pub_sub, "pubsub://my-project-id:my-topic-id")
        event_bridge = build_registration(:event_bridge, "test-webhooks")

        assert_equal({ uri: "https://app-address.com/test-webhooks" }, http.subscription_args)
        assert_equal({ uri: "pubsub://my-project-id:my-topic-id" }, pub_sub.subscription_args)
        assert_equal({ uri: "test-webhooks" }, event_bridge.subscription_args)
        [http, pub_sub, event_bridge].each do |registration|
          assert_equal("webhookSubscriptionCreate", registration.mutation_name(nil))
          assert_equal("webhookSubscriptionUpdate", registration.mutation_name(webhook_id))
          assert_includes(registration.build_check_query, "uri")
          refute_includes(registration.build_check_query, "endpoint")
        end
      end

      def build_registration(protocol, address)
        handler = TestHelpers::FakeWebhookHandler.new(->(_data) {})
        case protocol
        when :http
          ShopifyAPI::Webhooks::Registrations::Http.new(topic: @topic, path: address, handler: handler)
        when :pub_sub
          ShopifyAPI::Webhooks::Registrations::PubSub.new(topic: @topic, path: address)
        when :event_bridge
          ShopifyAPI::Webhooks::Registrations::EventBridge.new(topic: @topic, path: address)
        end
      end

      def setup_queries_and_responses(queries, responses)
        ShopifyAPI::Webhooks::Registry.clear
        queries.zip(responses).each do |query, response|
          stub_request(:post, @url)
            .with(body: JSON.dump({ query: query, variables: nil }))
            .to_return({ status: 200, body: JSON.dump(response) })
        end
      end

      def add_and_register_webhook(protocol, address, fields: nil, metafield_namespaces: nil, filter: nil)
        ShopifyAPI::Webhooks::Registry.add_registration(
          topic: @topic,
          delivery_method: protocol,
          path: address,
          handler: TestHelpers::FakeWebhookHandler.new(lambda do |data|
          end),
          fields: fields,
          metafield_namespaces: metafield_namespaces,
          filter: filter,
        )
        ShopifyAPI::Webhooks::Registry.register_all(session: @session)[0]
      end
    end
  end
end
