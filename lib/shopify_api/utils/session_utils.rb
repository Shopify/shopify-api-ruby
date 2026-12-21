# typed: strict
# frozen_string_literal: true

module ShopifyAPI
  module Utils
    class SessionUtils
      extend T::Sig

      SESSION_COOKIE_SIGNATURE_DELIMITER = "--"

      class << self
        extend T::Sig

        sig do
          params(
            shopify_id_token: T.nilable(String),
            cookies: T.nilable(T::Hash[String, String]),
            online: T::Boolean,
          ).returns(T.nilable(String))
        end
        def current_session_id(shopify_id_token, cookies, online)
          if Context.embedded?
            if shopify_id_token
              id_token = shopify_id_token.gsub("Bearer ", "")
              session_id_from_shopify_id_token(id_token: id_token, online: online)
            else
              # falling back to session cookie
              raise Errors::CookieNotFoundError, "JWT token or Session cookie not found for app" unless
                cookies && cookies[Auth::Oauth::SessionCookie::SESSION_COOKIE_NAME]

              verified_cookie_session_id(cookies)
            end
          else
            raise Errors::CookieNotFoundError, "Session cookie not found for app" unless
              cookies && cookies[Auth::Oauth::SessionCookie::SESSION_COOKIE_NAME]

            verified_cookie_session_id(cookies)
          end
        end

        sig do
          params(
            id_token: T.nilable(String),
            online: T::Boolean,
          ).returns(String)
        end
        def session_id_from_shopify_id_token(id_token:, online:)
          raise Errors::MissingJwtTokenError, "Missing Shopify ID Token" if id_token.nil? || id_token.empty?

          payload = Auth::JwtPayload.new(id_token)
          shop = admin_token_shop(payload)

          if online
            jwt_session_id(shop, T.must(payload.sub))
          else
            offline_session_id(shop)
          end
        end

        sig { params(shop: String, user_id: String).returns(String) }
        def jwt_session_id(shop, user_id)
          "#{shop}_#{user_id}"
        end

        sig { params(shop: String).returns(String) }
        def offline_session_id(shop)
          "offline_#{shop}"
        end

        # The value to store in the session cookie: the session ID followed by a signature made with the app's API
        # secret. Session IDs are built from the shop domain, so the ID alone can be guessed.
        sig { params(session_id: String).returns(String) }
        def signed_session_cookie_value(session_id)
          signature = session_cookie_signature(session_id, Context.api_secret_key)
          raise Errors::ContextNotSetupError, "Cannot sign a session cookie without an API secret key" unless signature

          "#{session_id}#{SESSION_COOKIE_SIGNATURE_DELIMITER}#{signature}"
        end

        # Returns the session ID from the session cookie, or nil when the cookie is missing or was not signed by this
        # app.
        sig { params(cookies: T::Hash[String, String]).returns(T.nilable(String)) }
        def cookie_session_id(cookies)
          value = cookies[Auth::Oauth::SessionCookie::SESSION_COOKIE_NAME]
          return unless value.is_a?(String)
          return if Context.api_secret_key.empty?

          session_id, delimiter, signature = value.rpartition(SESSION_COOKIE_SIGNATURE_DELIMITER)
          return if delimiter.empty? || session_id.empty?

          signed_by_app = [Context.api_secret_key, Context.old_api_secret_key].any? do |secret|
            expected = session_cookie_signature(session_id, secret)
            !expected.nil? && OpenSSL.secure_compare(expected, signature)
          end

          session_id if signed_by_app
        end

        private

        sig { params(cookies: T::Hash[String, String]).returns(String) }
        def verified_cookie_session_id(cookies)
          session_id = cookie_session_id(cookies)
          raise Errors::CookieNotFoundError, "Session cookie has no valid signature" unless session_id

          session_id
        end

        # The cookie name is part of the signed text so that this signature cannot be confused with the other things
        # the API secret signs: session tokens, OAuth callbacks and webhooks.
        sig { params(session_id: String, secret: T.nilable(String)).returns(T.nilable(String)) }
        def session_cookie_signature(session_id, secret)
          return if secret.nil? || secret.empty?

          OpenSSL::HMAC.hexdigest(
            OpenSSL::Digest.new("sha256"),
            secret,
            "#{Auth::Oauth::SessionCookie::SESSION_COOKIE_NAME}:#{session_id}",
          )
        end

        # Session tokens from checkout and customer account extensions are signed with the same secret, so only an
        # Admin token's claims may select an Admin session: an https shop origin as the destination, issued by that
        # shop's admin.
        sig { params(payload: Auth::JwtPayload).returns(String) }
        def admin_token_shop(payload)
          shop = payload.dest[%r{\Ahttps://([a-z0-9][a-z0-9.-]*[a-z0-9])/?\z}i, 1]
          unless shop && ["https://#{shop}/admin", "#{shop}/admin"].include?(payload.iss)
            raise Errors::InvalidJwtTokenError, "Session token is not an Admin session token"
          end

          # Token exchange stores the session under the lower-case shop.
          shop.downcase
        end
      end
    end
  end
end
