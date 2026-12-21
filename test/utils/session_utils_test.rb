# typed: false
# frozen_string_literal: true

require_relative "../test_helper"

module ShopifyAPITest
  module Utils
    class SessionUtils < Test::Unit::TestCase
      def setup
        super
        @user_id = "my_user_id"
        @shop = "test-shop.myshopify.io"

        @jwt_payload = {
          iss: "https://#{@shop}/admin",
          dest: "https://#{@shop}",
          aud: ShopifyAPI::Context.api_key,
          sub: @user_id,
          exp: (Time.now + 10).to_i,
          nbf: 1234,
          iat: 1234,
          jti: "4321",
          sid: "abc123",
        }

        @jwt_token = JWT.encode(@jwt_payload, ShopifyAPI::Context.api_secret_key, "HS256")
        @auth_header = "Bearer #{@jwt_token}"
        @expected_online_session_id = "#{@shop}_#{@user_id}"
        @expected_offline_session_id = "offline_#{@shop}"
      end

      def test_gets_online_session_id_from_shopify_id_token
        assert_equal(
          @expected_online_session_id,
          ShopifyAPI::Utils::SessionUtils.session_id_from_shopify_id_token(id_token: @jwt_token, online: true),
        )
      end

      def test_gets_offline_session_id_from_shopify_id_token
        assert_equal(
          @expected_offline_session_id,
          ShopifyAPI::Utils::SessionUtils.session_id_from_shopify_id_token(id_token: @jwt_token, online: false),
        )
      end

      def test_session_id_from_shopify_id_token_raises_invalid_jwt_errors
        assert_raises(ShopifyAPI::Errors::InvalidJwtTokenError) do
          ShopifyAPI::Utils::SessionUtils.session_id_from_shopify_id_token(id_token: "invalid_token", online: true)
        end
      end

      def test_session_id_from_shopify_id_token_rejects_invalid_admin_claims
        [
          { iss: "https://#{@shop}/not-admin" },
          { iss: "https://other-shop.example/admin" },
          { dest: "http://#{@shop}" },
          { dest: "https://#{@shop}/some-path" },
        ].each do |claims|
          token = JWT.encode(@jwt_payload.merge(claims), ShopifyAPI::Context.api_secret_key, "HS256")

          [true, false].each do |online|
            assert_raises(ShopifyAPI::Errors::InvalidJwtTokenError, claims.inspect) do
              ShopifyAPI::Utils::SessionUtils.session_id_from_shopify_id_token(id_token: token, online: online)
            end
          end
        end
      end

      def test_session_id_from_shopify_id_token_accepts_supported_admin_claim_forms
        [
          { iss: "#{@shop}/admin" },
          { dest: "https://#{@shop}/" },
        ].each do |claims|
          token = JWT.encode(@jwt_payload.merge(claims), ShopifyAPI::Context.api_secret_key, "HS256")
          assert_equal(
            @expected_offline_session_id,
            ShopifyAPI::Utils::SessionUtils.session_id_from_shopify_id_token(id_token: token, online: false),
          )
        end
      end

      def test_session_id_from_shopify_id_token_lower_cases_the_shop
        payload = @jwt_payload.merge(iss: "https://Test-Shop.myshopify.io/admin", dest: "https://Test-Shop.myshopify.io")
        token = JWT.encode(payload, ShopifyAPI::Context.api_secret_key, "HS256")

        assert_equal(
          @expected_offline_session_id,
          ShopifyAPI::Utils::SessionUtils.session_id_from_shopify_id_token(id_token: token, online: false),
        )
        assert_equal(
          @expected_online_session_id,
          ShopifyAPI::Utils::SessionUtils.session_id_from_shopify_id_token(id_token: token, online: true),
        )
      end

      def test_session_id_from_shopify_id_token_raises_missing_jwt_token_error
        [
          nil,
          "",
        ].each do |missing_jwt|
          error = assert_raises(ShopifyAPI::Errors::MissingJwtTokenError) do
            ShopifyAPI::Utils::SessionUtils.session_id_from_shopify_id_token(id_token: missing_jwt, online: true)
          end

          assert_equal("Missing Shopify ID Token", error.message)
        end
      end

      def test_non_embedded_app_current_session_id_raises_cookie_not_found_error
        ShopifyAPI::Context.stubs(:embedded?).returns(false)

        [
          nil,
          {},
          { "not-session-cookie-name": "not-this-cookie" },
        ].each do |cookies|
          error = assert_raises(ShopifyAPI::Errors::CookieNotFoundError) do
            ShopifyAPI::Utils::SessionUtils.current_session_id(nil, cookies, true)
          end
          assert_equal("Session cookie not found for app", error.message)
        end
      end

      def test_non_embedded_app_current_session_id_returns_id_from_cookie
        ShopifyAPI::Context.stubs(:embedded?).returns(false)
        expected_session_id = "cookie_value"
        cookies = {
          ShopifyAPI::Auth::Oauth::SessionCookie::SESSION_COOKIE_NAME =>
            ShopifyAPI::Utils::SessionUtils.signed_session_cookie_value(expected_session_id),
        }

        assert_equal(
          expected_session_id,
          ShopifyAPI::Utils::SessionUtils.current_session_id(nil, cookies, true),
        )
      end

      def test_signed_session_cookie_value_appends_signature_to_session_id
        assert_equal(
          "#{@expected_offline_session_id}--#{session_cookie_signature(@expected_offline_session_id)}",
          ShopifyAPI::Utils::SessionUtils.signed_session_cookie_value(@expected_offline_session_id),
        )
      end

      def test_current_session_id_rejects_session_cookie_without_valid_signature
        [
          @expected_offline_session_id,
          "#{@expected_offline_session_id}--",
          "#{@expected_offline_session_id}--#{session_cookie_signature(@expected_offline_session_id, "OTHER_SECRET")}",
          "#{@expected_offline_session_id}--#{session_cookie_signature("offline_other-shop.myshopify.io")}",
          "--#{session_cookie_signature("")}",
        ].each do |forged_value|
          cookies = { ShopifyAPI::Auth::Oauth::SessionCookie::SESSION_COOKIE_NAME => forged_value }

          [true, false].each do |embedded|
            ShopifyAPI::Context.stubs(:embedded?).returns(embedded)

            error = assert_raises(ShopifyAPI::Errors::CookieNotFoundError, "#{forged_value} - embedded: #{embedded}") do
              ShopifyAPI::Utils::SessionUtils.current_session_id(nil, cookies, false)
            end
            assert_equal("Session cookie has no valid signature", error.message)
          end
        end
      end

      def test_current_session_id_returns_id_from_cookie_signed_with_old_api_secret_key
        cookies = {
          ShopifyAPI::Auth::Oauth::SessionCookie::SESSION_COOKIE_NAME =>
            ShopifyAPI::Utils::SessionUtils.signed_session_cookie_value(@expected_offline_session_id),
        }
        modify_context(api_secret_key: "NEW_API_SECRET_KEY", old_api_secret_key: "API_SECRET_KEY")

        assert_equal(
          @expected_offline_session_id,
          ShopifyAPI::Utils::SessionUtils.current_session_id(nil, cookies, false),
        )
      end

      def test_current_session_id_rejects_cookie_signed_with_old_api_secret_key_when_api_secret_key_is_empty
        modify_context(is_embedded: false, api_secret_key: "OLD_API_SECRET_KEY")
        cookie_value = ShopifyAPI::Utils::SessionUtils.signed_session_cookie_value("session-id")
        ShopifyAPI::Context.stubs(:api_secret_key).returns("")
        ShopifyAPI::Context.stubs(:old_api_secret_key).returns("OLD_API_SECRET_KEY")

        assert_nil(ShopifyAPI::Utils::SessionUtils.cookie_session_id(
          { ShopifyAPI::Auth::Oauth::SessionCookie::SESSION_COOKIE_NAME => cookie_value },
        ))
      end

      def test_cookie_session_id_returns_a_session_id_that_contains_the_signature_delimiter
        cookie_value = ShopifyAPI::Utils::SessionUtils.signed_session_cookie_value("session--id")

        assert_equal("session--id", ShopifyAPI::Utils::SessionUtils.cookie_session_id(
          { ShopifyAPI::Auth::Oauth::SessionCookie::SESSION_COOKIE_NAME => cookie_value },
        ))
      end

      def test_embedded_app_current_session_id_raises_cookie_not_found_error
        ShopifyAPI::Context.stubs(:embedded?).returns(true)

        [
          nil,
          {},
          { "not-session-cookie-name": "not-this-cookie" },
        ].each do |cookies|
          error = assert_raises(ShopifyAPI::Errors::CookieNotFoundError) do
            ShopifyAPI::Utils::SessionUtils.current_session_id(nil, cookies, true)
          end
          assert_equal("JWT token or Session cookie not found for app", error.message)
        end
      end

      def test_embedded_app_current_session_id_raises_invalid_jwt_token_error
        ShopifyAPI::Context.stubs(:embedded?).returns(true)
        [
          "Bearer invalid_token",
          "Bearer",
          "invalid_token",
        ].each do |invalid_token|
          assert_raises(ShopifyAPI::Errors::InvalidJwtTokenError, " - #{invalid_token}") do
            ShopifyAPI::Utils::SessionUtils.current_session_id(invalid_token, nil, true)
          end
        end
      end

      def test_embedded_app_current_session_id_raises_missing_jwt_token_error
        ShopifyAPI::Context.stubs(:embedded?).returns(true)

        error = assert_raises(ShopifyAPI::Errors::MissingJwtTokenError) do
          ShopifyAPI::Utils::SessionUtils.current_session_id("", nil, true)
        end

        assert_equal("Missing Shopify ID Token", error.message)
      end

      def test_embedded_app_current_session_id_returns_online_id_from_auth_header
        ShopifyAPI::Context.stubs(:embedded?).returns(true)

        assert_equal(
          @expected_online_session_id,
          ShopifyAPI::Utils::SessionUtils.current_session_id(@auth_header, nil, true),
        )
      end

      def test_embedded_app_current_session_id_returns_offline_id_from_auth_header
        ShopifyAPI::Context.stubs(:embedded?).returns(true)

        assert_equal(
          @expected_offline_session_id,
          ShopifyAPI::Utils::SessionUtils.current_session_id(@auth_header, nil, false),
        )
      end

      def test_embedded_app_current_session_id_returns_online_id_from_shopify_id_token
        ShopifyAPI::Context.stubs(:embedded?).returns(true)

        assert_equal(
          @expected_online_session_id,
          ShopifyAPI::Utils::SessionUtils.current_session_id(@jwt_token, nil, true),
        )
      end

      def test_embedded_app_current_session_id_returns_offline_id_from_shopify_id_token
        ShopifyAPI::Context.stubs(:embedded?).returns(true)

        assert_equal(
          @expected_offline_session_id,
          ShopifyAPI::Utils::SessionUtils.current_session_id(@jwt_token, nil, false),
        )
      end

      def test_embedded_app_current_session_id_returns_id_from_auth_header_even_with_cookies
        ShopifyAPI::Context.stubs(:embedded?).returns(true)
        cookies = { ShopifyAPI::Auth::Oauth::SessionCookie::SESSION_COOKIE_NAME => "cookie_value" }

        assert_equal(
          @expected_online_session_id,
          ShopifyAPI::Utils::SessionUtils.current_session_id(@auth_header, cookies, true),
        )
      end

      private

      def session_cookie_signature(session_id, secret = ShopifyAPI::Context.api_secret_key)
        OpenSSL::HMAC.hexdigest(OpenSSL::Digest.new("sha256"), secret, "shopify_app_session:#{session_id}")
      end
    end
  end
end
