# typed: false
# frozen_string_literal: true

require_relative "../test_helper"

module ShopifyAPITest
  module Auth
    class OauthTest < Test::Unit::TestCase
      ALPHANUMERIC_REGEX = /\A[a-zA-Z0-9]*\z/

      def setup
        super()

        @stubbed_time_now = Time.now
        @shop = "test-shop.myshopify.com"
        @callback_state = "nonce"
        @cookies = { ShopifyAPI::Auth::Oauth::SessionCookie::SESSION_COOKIE_NAME => @callback_state }
        @callback_code = "auth-query-code"
        @callback_timestamp = Time.now.to_i.to_s
        @callback_hmac = OpenSSL::HMAC.hexdigest(
          OpenSSL::Digest.new("sha256"),
          ShopifyAPI::Context.api_secret_key,
          URI.encode_www_form({
            code: @callback_code,
            host: ShopifyAPI::Context.host_name,
            shop: @shop,
            state: @callback_state,
            timestamp: @callback_timestamp,
          }),
        )
        @auth_query = ShopifyAPI::Auth::Oauth::AuthQuery.new(
          code: @callback_code,
          shop: @shop,
          timestamp: @callback_timestamp,
          host: ShopifyAPI::Context.host_name,
          state: @callback_state,
          hmac: @callback_hmac,
        )
        @access_token_request = {
          client_id: ShopifyAPI::Context.api_key,
          client_secret: ShopifyAPI::Context.api_secret_key,
          code: @callback_code,
          expiring: 0,
        }

        @expiring_access_token_request = @access_token_request.merge({ expiring: 1 })

        @offline_token_response = {
          access_token: SecureRandom.alphanumeric(10),
          scope: "scope1,scope2",
        }

        @expiring_offline_token_response = @offline_token_response.merge(
          {
            expires_in: 1000,
            refresh_token: SecureRandom.alphanumeric(10),
            refresh_token_expires_in: 2000,
          },
        )

        @online_token_response = {
          access_token: SecureRandom.alphanumeric(10),
          scope: "scope1,scope2",
          expires_in: 1000,
          associated_user_scope: "scope1",
          associated_user: {
            id: 902541635,
            first_name: "first",
            last_name: "last",
            email: "firstlast@example.com",
            email_verified: true,
            account_owner: true,
            locale: "en",
            collaborator: false,
          },
        }

        @expected_associated_user = ShopifyAPI::Auth::AssociatedUser.new(
          id: @online_token_response[:associated_user][:id],
          first_name: @online_token_response[:associated_user][:first_name],
          last_name: @online_token_response[:associated_user][:last_name],
          email: @online_token_response[:associated_user][:email],
          email_verified: @online_token_response[:associated_user][:email_verified],
          account_owner: @online_token_response[:associated_user][:account_owner],
          locale: @online_token_response[:associated_user][:locale],
          collaborator: @online_token_response[:associated_user][:collaborator],
        )
      end

      def test_begin_auth_for_offline_token
        result = ShopifyAPI::Auth::Oauth.begin_auth(shop: @shop, redirect_path: "/redirect", is_online: false)
        verify_oauth_begin(auth_route: result[:auth_route], cookie: result[:cookie], is_online: false)
      end

      def test_begin_auth_online
        result = ShopifyAPI::Auth::Oauth.begin_auth(shop: @shop, redirect_path: "/redirect")
        verify_oauth_begin(auth_route: result[:auth_route], cookie: result[:cookie], is_online: true)
      end

      def test_custom_scope_with_auth_scopes
        result = ShopifyAPI::Auth::Oauth.begin_auth(shop: @shop, redirect_path: "/redirect",
          scope_override: ShopifyAPI::Auth::AuthScopes.new("read_orders,write_products"))
        verify_oauth_begin(auth_route: result[:auth_route], cookie: result[:cookie], is_online: true,
          scope: "read_orders,write_products")
      end

      def test_custom_scope_with_array_of_strings
        result = ShopifyAPI::Auth::Oauth.begin_auth(shop: @shop, redirect_path: "/redirect",
          scope_override: ["read_orders", "write_products"])
        verify_oauth_begin(auth_route: result[:auth_route], cookie: result[:cookie], is_online: true,
          scope: "read_orders,write_products")
      end

      def test_custom_scope_with_a_comma_separated_string
        result = ShopifyAPI::Auth::Oauth.begin_auth(shop: @shop, redirect_path: "/redirect",
          scope_override: ["read_orders,write_products"])
        verify_oauth_begin(auth_route: result[:auth_route], cookie: result[:cookie], is_online: true,
          scope: "read_orders,write_products")
      end

      def test_begin_auth_context_not_setup
        modify_context(api_key: "", api_secret_key: "", host: "")

        assert_raises(ShopifyAPI::Errors::ContextNotSetupError) do
          ShopifyAPI::Auth::Oauth.begin_auth(shop: @shop, redirect_path: "/redirect")
        end
      end

      def test_begin_auth_private_app
        modify_context(is_private: true)

        assert_raises(ShopifyAPI::Errors::UnsupportedOauthError) do
          ShopifyAPI::Auth::Oauth.begin_auth(shop: @shop, redirect_path: "/redirect")
        end
      end

      def test_begin_auth_rejects_untrusted_shops
        assert_raises(ShopifyAPI::Errors::InvalidShopError) do
          ShopifyAPI::Auth::Oauth.begin_auth(shop: "example.com", redirect_path: "/redirect")
        end
      end

      def test_begin_auth_rejects_unified_admin_urls_with_invalid_handles
        [
          "admin.shopify.com/store/bad.handle",
          "https://admin.shopify.com/store/bad\\handle",
        ].each do |shop|
          assert_raises(ShopifyAPI::Errors::InvalidShopError, "expected #{shop.inspect} to be rejected") do
            ShopifyAPI::Auth::Oauth.begin_auth(shop: shop, redirect_path: "/redirect")
          end
        end
      end

      def test_begin_auth_normalizes_full_shop_urls
        [
          "https://test-shop.myshopify.com",
          "https://admin.shopify.com/store/test-shop",
        ].each do |shop|
          result = ShopifyAPI::Auth::Oauth.begin_auth(shop: shop, redirect_path: "/redirect")
          verify_oauth_begin(auth_route: result[:auth_route], cookie: result[:cookie], is_online: true)
        end
      end

      def test_begin_auth_supports_my_shop_dev_without_dev_server
        result = ShopifyAPI::Auth::Oauth.begin_auth(shop: "test-shop.my.shop.dev", redirect_path: "/redirect")
        result_uri = URI.parse(result[:auth_route])

        assert_equal("test-shop.my.shop.dev", result_uri.host)
        assert_equal("/admin/oauth/authorize", result_uri.path)
      end

      def test_begin_auth_supports_my_shop_dev_with_dev_server
        dev_server = Class.new do
          def initialize(name)
            @name = name
          end

          def host!(nonstandard_host_prefix:)
            "#{nonstandard_host_prefix}.#{@name}.shop.dev"
          end
        end
        Object.const_set(:DevServer, dev_server)

        result = ShopifyAPI::Auth::Oauth.begin_auth(shop: "test-shop.my.shop.dev", redirect_path: "/redirect")
        result_uri = URI.parse(result[:auth_route])

        assert_equal("admin.admin-web.shop.dev", result_uri.host)
        assert_equal("/store/test-shop/oauth/authorize", result_uri.path)
      ensure
        Object.send(:remove_const, :DevServer) if Object.const_defined?(:DevServer, false)
      end

      def test_validate_auth_callback_offline
        modify_context(is_embedded: false, expiring_offline_access_tokens: false)

        stub_request(:post, "https://#{@shop}/admin/oauth/access_token")
          .with(body: @access_token_request)
          .to_return(body: @offline_token_response.to_json, headers: { content_type: "application/json" })

        expected_session = ShopifyAPI::Auth::Session.new(
          id: "offline_#{@shop}",
          shop: @shop,
          access_token: @offline_token_response[:access_token],
          scope: @offline_token_response[:scope],
        )
        expected_cookie = ShopifyAPI::Auth::Oauth::SessionCookie.new(
          value: ShopifyAPI::Utils::SessionUtils.signed_session_cookie_value("offline_#{@shop}"),
          expires: nil,
        )

        got = ShopifyAPI::Auth::Oauth.validate_auth_callback(cookies: @cookies, auth_query: @auth_query)

        verify_oauth_complete(got: got, expected_session: expected_session, expected_cookie: expected_cookie)
        refute_equal(expected_session.id, got[:cookie].value)
        assert_equal(
          expected_session.id,
          ShopifyAPI::Utils::SessionUtils.current_session_id(nil, { got[:cookie].name => got[:cookie].value }, false),
        )
      end

      def test_validate_auth_callback_offline_embedded
        stub_request(:post, "https://#{@shop}/admin/oauth/access_token")
          .with(body: @access_token_request)
          .to_return(body: @offline_token_response.to_json, headers: { content_type: "application/json" })

        expected_session = ShopifyAPI::Auth::Session.new(
          id: "offline_#{@shop}",
          shop: @shop,
          access_token: @offline_token_response[:access_token],
          scope: @offline_token_response[:scope],
        )
        expected_cookie = ShopifyAPI::Auth::Oauth::SessionCookie.new(value: "", expires: @stubbed_time_now)

        modify_context(is_embedded: true, expiring_offline_access_tokens: false)

        got = Time.stub(:now, @stubbed_time_now) do
          ShopifyAPI::Auth::Oauth.validate_auth_callback(cookies: @cookies, auth_query: @auth_query)
        end

        verify_oauth_complete(got: got, expected_session: expected_session, expected_cookie: expected_cookie)
      end

      def test_validate_auth_callback_offline_token_with_expiring_token_enabled
        modify_context(expiring_offline_access_tokens: true)

        stub_request(:post, "https://#{@shop}/admin/oauth/access_token")
          .with(body: @expiring_access_token_request)
          .to_return(body: @expiring_offline_token_response.to_json, headers: { content_type: "application/json" })

        expected_session = ShopifyAPI::Auth::Session.new(
          id: "offline_#{@shop}",
          shop: @shop,
          access_token: @offline_token_response[:access_token],
          scope: @offline_token_response[:scope],
          expires: @stubbed_time_now + @online_token_response[:expires_in].to_i,
          refresh_token: @expiring_offline_token_response[:refresh_token],
          refresh_token_expires: @stubbed_time_now + @expiring_offline_token_response[:refresh_token_expires_in].to_i,
        )
        expected_cookie = ShopifyAPI::Auth::Oauth::SessionCookie.new(
          value: ShopifyAPI::Utils::SessionUtils.signed_session_cookie_value("offline_#{@shop}"),
          expires: expected_session.expires,
        )

        got = Time.stub(:now, @stubbed_time_now) do
          ShopifyAPI::Auth::Oauth.validate_auth_callback(cookies: @cookies, auth_query: @auth_query)
        end

        verify_oauth_complete(got:, expected_session:, expected_cookie:)
      end

      def test_validate_auth_callback_online
        stub_request(:post, "https://#{@shop}/admin/oauth/access_token")
          .with(body: @access_token_request)
          .to_return(body: @online_token_response.to_json, headers: { content_type: "application/json" })

        expected_session = ShopifyAPI::Auth::Session.new(
          id: "#{@shop}_#{@online_token_response[:associated_user][:id]}",
          shop: @shop,
          access_token: @online_token_response[:access_token],
          scope: @online_token_response[:scope],
          associated_user_scope: @online_token_response[:associated_user_scope],
          expires: @stubbed_time_now + @online_token_response[:expires_in].to_i,
          associated_user: @expected_associated_user,
        )
        expected_cookie = ShopifyAPI::Auth::Oauth::SessionCookie.new(
          value: ShopifyAPI::Utils::SessionUtils.signed_session_cookie_value(expected_session.id),
          expires: expected_session.expires,
        )

        got = Time.stub(:now, @stubbed_time_now) do
          ShopifyAPI::Auth::Oauth.validate_auth_callback(cookies: @cookies, auth_query: @auth_query)
        end

        verify_oauth_complete(got: got, expected_session: expected_session, expected_cookie: expected_cookie)
      end

      def test_validate_auth_callback_online_embedded
        stub_request(:post, "https://#{@shop}/admin/oauth/access_token")
          .with(body: @access_token_request)
          .to_return(body: @online_token_response.to_json, headers: { content_type: "application/json" })

        expected_session = ShopifyAPI::Auth::Session.new(
          id: "#{@shop}_#{@expected_associated_user.id}",
          shop: @shop,
          access_token: @online_token_response[:access_token],
          scope: @online_token_response[:scope],
          associated_user_scope: @online_token_response[:associated_user_scope],
          expires: @stubbed_time_now + @online_token_response[:expires_in].to_i,
          associated_user: @expected_associated_user,
        )
        expected_cookie = ShopifyAPI::Auth::Oauth::SessionCookie.new(
          value: "",
          expires: @stubbed_time_now,
        )

        modify_context(is_embedded: true)
        got = Time.stub(:now, @stubbed_time_now) do
          ShopifyAPI::Auth::Oauth.validate_auth_callback(cookies: @cookies, auth_query: @auth_query)
        end

        verify_oauth_complete(got: got, expected_session: expected_session, expected_cookie: expected_cookie)
      end

      def test_validate_auth_callback_invalid_hmac
        auth_query = ShopifyAPI::Auth::Oauth::AuthQuery.new(code: @callback_code, shop: @shop,
          timestamp: @callback_timestamp, host: ShopifyAPI::Context.host_name, state: @callback_state, hmac: "")

        assert_raises(ShopifyAPI::Errors::InvalidOauthError) do
          ShopifyAPI::Auth::Oauth.validate_auth_callback(cookies: @cookies, auth_query: auth_query)
        end
      end

      def test_validate_auth_context_not_setup
        modify_context(api_key: "", api_secret_key: "", host: "")

        assert_raises(ShopifyAPI::Errors::ContextNotSetupError) do
          ShopifyAPI::Auth::Oauth.validate_auth_callback(cookies: @cookies, auth_query: @auth_query)
        end
      end

      def test_validate_auth_private_app
        modify_context(is_private: true)

        assert_raises(ShopifyAPI::Errors::UnsupportedOauthError) do
          ShopifyAPI::Auth::Oauth.validate_auth_callback(cookies: @cookies, auth_query: @auth_query)
        end
      end

      def test_validate_auth_no_session_cookie
        assert_raises(ShopifyAPI::Errors::NoSessionCookieError) do
          ShopifyAPI::Auth::Oauth.validate_auth_callback(cookies: {}, auth_query: @auth_query)
        end
      end

      def test_validate_auth_callback_invalid_state
        assert_raises(ShopifyAPI::Errors::InvalidOauthError) do
          ShopifyAPI::Auth::Oauth.validate_auth_callback(
            cookies: { ShopifyAPI::Auth::Oauth::SessionCookie::SESSION_COOKIE_NAME => "invalid" },
            auth_query: @auth_query,
          )
        end
      end

      def test_validate_auth_callback_rejects_untrusted_shops
        shop = "untrusted-shop.example"
        hmac = OpenSSL::HMAC.hexdigest(
          OpenSSL::Digest.new("sha256"),
          ShopifyAPI::Context.api_secret_key,
          URI.encode_www_form({
            code: @callback_code,
            host: ShopifyAPI::Context.host_name,
            shop: shop,
            state: @callback_state,
            timestamp: @callback_timestamp,
          }),
        )
        auth_query = ShopifyAPI::Auth::Oauth::AuthQuery.new(
          code: @callback_code,
          shop: shop,
          timestamp: @callback_timestamp,
          host: ShopifyAPI::Context.host_name,
          state: @callback_state,
          hmac: hmac,
        )

        assert_raises(ShopifyAPI::Errors::InvalidShopError) do
          ShopifyAPI::Auth::Oauth.validate_auth_callback(cookies: @cookies, auth_query: auth_query)
        end
        assert_not_requested(:post, "https://#{shop}/admin/oauth/access_token")
      end

      def test_validate_auth_callback_does_not_follow_redirects
        redirect_url = "https://other-shop.myshopify.com/admin/oauth/access_token"
        stub_request(:post, "https://#{@shop}/admin/oauth/access_token")
          .to_return(status: 307, headers: { "Location" => redirect_url })
        stub_request(:any, redirect_url).to_return(body: @offline_token_response.to_json)

        assert_raises(ShopifyAPI::Errors::RequestAccessTokenError) do
          ShopifyAPI::Auth::Oauth.validate_auth_callback(cookies: @cookies, auth_query: @auth_query)
        end

        assert_not_requested(:any, redirect_url)
      end

      def test_validate_auth_callback_bad_http_response
        stub_request(:post, "https://#{@shop}/admin/oauth/access_token").to_return(status: 500)

        assert_raises(ShopifyAPI::Errors::RequestAccessTokenError) do
          ShopifyAPI::Auth::Oauth.validate_auth_callback(cookies: @cookies, auth_query: @auth_query)
        end
      end

      private

      def verify_oauth_begin(auth_route:, cookie:, is_online:, scope: ShopifyAPI::Context.scope)
        expected_query_params = {
          client_id: ShopifyAPI::Context.api_key,
          scope: scope.to_s,
          redirect_uri: "https://#{ShopifyAPI::Context.host_name}/redirect",
          "grant_options[]": is_online ? "per-user" : "",
        }

        result_uri = URI.parse(auth_route)
        result_query_params = CGI.parse(result_uri.query).to_h { |k, v| [k.to_sym, v.first] }
        result_state = result_query_params.delete(:state)

        assert_equal(15, result_state.length)
        assert(ALPHANUMERIC_REGEX.match?(result_state))

        assert_equal("https", result_uri.scheme)
        assert_equal(@shop, result_uri.host)
        assert_equal("/admin/oauth/authorize", result_uri.path)
        assert_equal(expected_query_params, result_query_params)

        assert_equal(cookie.value, result_state)
      end

      def verify_oauth_complete(got:, expected_session:, expected_cookie:)
        assert_equal(expected_session, got[:session])
        assert_equal(expected_cookie, got[:cookie])
      end
    end
  end
end
