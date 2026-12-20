# typed: strict
# frozen_string_literal: true

module ShopifyAPI
  module Auth
    module ClientAssertion
      extend T::Sig

      DEFAULT_LIFETIME_SECONDS = 60
      # Mirrors Shopify's own bound: an assertion whose `exp - iat` is more than 5 minutes is rejected, and
      # exactly 300 seconds is accepted. Check this value against
      # https://shopify.dev/docs/apps/build/authentication-authorization/application-only-access-tokens
      # before changing it.
      MAX_LIFETIME_SECONDS = 300
      # The JOSE name of ML-DSA-65 (RFC 9964). It is case-sensitive, and Shopify matches it exactly.
      ML_DSA_65_ALGORITHM = "ML-DSA-65"
      RSA_ALGORITHM = "RS256"
      EC_ALGORITHM = "ES256"
      MIN_RSA_KEY_BITS = 2048
      RECOMMENDED_MIN_RSA_KEY_BITS = 3072
      # The parameter set that each ML-DSA object identifier (NIST CSOR) names in a key's SubjectPublicKeyInfo
      # (RFC 9881). Shopify verifies only ML-DSA-65, so the other two are known only to refuse them clearly.
      ML_DSA_PARAMETER_SETS = T.let(
        {
          "2.16.840.1.101.3.4.3.17" => "ML-DSA-44",
          "2.16.840.1.101.3.4.3.18" => ML_DSA_65_ALGORITHM,
          "2.16.840.1.101.3.4.3.19" => "ML-DSA-87",
        }.freeze,
        T::Hash[String, String],
      )
      # Shopify accepts a `kid` of at most 255 characters, so a longer one can never match.
      MAX_KID_LENGTH = 255
      SUPPORTED_EC_CURVES = T.let(["prime256v1", "secp256r1"].freeze, T::Array[String])
      PERMANENT_SHOP_DOMAIN = /\A[a-z0-9][a-z0-9_-]*\.myshopify\.com\z/
      MYSHOPIFY_DOMAIN = "myshopify.com"

      @deprecated_key_warnings_mutex = T.let(Mutex.new, Mutex)
      @warned_deprecated_keys = T.let({}, T::Hash[Symbol, T::Boolean])

      class << self
        extend T::Sig

        sig do
          params(
            shop: String,
            kid: String,
            # Any key object: ML-DSA keys have no subclass of their own.
            private_key: OpenSSL::PKey::PKey,
            client_id: T.nilable(String),
            lifetime_seconds: Integer,
            audience: T.nilable(String),
          ).returns(String)
        end
        def create(
          shop:,
          kid:,
          private_key:,
          client_id: nil,
          lifetime_seconds: DEFAULT_LIFETIME_SECONDS,
          audience: nil
        )
          audience = audience.nil? ? audience_for(shop) : validated_audience(audience)
          # Read `Context.api_key` only when the caller omits `client_id`. The server requires `iss` and
          # `sub` to equal the `client_id` the request posts, which is `Context.api_key`.
          client_id = Context.api_key if client_id.nil?
          client_id = validated_value(client_id, "client_id")
          kid = validated_kid(kid)
          validate_lifetime!(lifetime_seconds)
          algorithm = signing_algorithm(private_key)

          issued_at = Time.now.to_i
          claims = {
            "iss" => client_id,
            "sub" => client_id,
            "aud" => audience,
            "iat" => issued_at,
            "exp" => issued_at + lifetime_seconds,
            "jti" => SecureRandom.uuid,
          }

          assertion = if algorithm == ML_DSA_65_ALGORITHM
            sign_with_ml_dsa_65(claims, kid, private_key)
          else
            JWT.encode(claims, private_key, algorithm, { "kid" => kid, "typ" => "JWT" })
          end
          warn_if_deprecated_key(private_key)
          assertion
        end

        private

        # Only the shop's canonical permanent domain is accepted, so that the signer and
        # `ClientCredentials.client_credentials` agree on what a shop is. Case is normalized with ASCII
        # folding only: Unicode folding maps characters such as U+212A KELVIN SIGN onto ASCII letters, which
        # would turn one shop's name into another real shop's audience.
        sig { params(shop: String).returns(String) }
        def audience_for(shop)
          host = shop.strip.tr("A-Z", "a-z")
          unless PERMANENT_SHOP_DOMAIN.match?(host)
            raise Errors::InvalidClientAssertionError,
              "shop must be a permanent #{MYSHOPIFY_DOMAIN} domain in the form " \
                "{handle}.#{MYSHOPIFY_DOMAIN}, got: #{shop.inspect}"
          end

          ClientCredentials.token_endpoint_url(host)
        end

        sig { params(audience: String).returns(String) }
        def validated_audience(audience)
          validated_value(audience, "audience")
        end

        # Trimmed rather than rejected: a value read from a file or pasted from a terminal often carries a
        # newline, and the server matches `iss` and `kid` exactly, so an untrimmed value can only ever fail.
        sig { params(value: String, name: String).returns(String) }
        def validated_value(value, name)
          trimmed = value.strip
          raise Errors::InvalidClientAssertionError, "#{name} must be a non-empty String" if trimmed.empty?

          trimmed
        end

        sig { params(kid: String).returns(String) }
        def validated_kid(kid)
          trimmed = validated_value(kid, "kid")
          if trimmed.length > MAX_KID_LENGTH
            raise Errors::InvalidClientAssertionError,
              "kid must be at most #{MAX_KID_LENGTH} characters, got: #{trimmed.length}"
          end

          trimmed
        end

        sig { params(lifetime_seconds: Integer).void }
        def validate_lifetime!(lifetime_seconds)
          return if lifetime_seconds.positive? && lifetime_seconds <= MAX_LIFETIME_SECONDS

          raise Errors::InvalidClientAssertionError,
            "lifetime_seconds must be between 1 and #{MAX_LIFETIME_SECONDS}, got: #{lifetime_seconds}"
        end

        # Takes `Object` so that the checks below still run for an app that has turned sorbet-runtime's
        # call validation off.
        sig { params(private_key: Object).returns(String) }
        def signing_algorithm(private_key)
          case private_key
          when OpenSSL::PKey::RSA
            validate_rsa_key!(private_key)
            RSA_ALGORITHM
          when OpenSSL::PKey::EC
            validate_ec_key!(private_key)
            EC_ALGORITHM
          when OpenSSL::PKey::PKey
            validate_ml_dsa_key!(private_key)
            ML_DSA_65_ALGORITHM
          else
            raise Errors::InvalidClientAssertionError,
              "private_key must be an ML-DSA-65, RSA, or EC private key, got: #{private_key.class}"
          end
        end

        sig { params(private_key: OpenSSL::PKey::RSA).void }
        def validate_rsa_key!(private_key)
          unless private_key.private?
            raise Errors::InvalidClientAssertionError, "private_key must be an RSA private key, not a public key"
          end

          return if private_key.n.num_bits >= MIN_RSA_KEY_BITS

          raise Errors::InvalidClientAssertionError,
            "RSA private_key must be at least #{MIN_RSA_KEY_BITS} bits, got: #{private_key.n.num_bits}"
        end

        sig { params(private_key: OpenSSL::PKey::EC).void }
        def validate_ec_key!(private_key)
          unless private_key.private?
            raise Errors::InvalidClientAssertionError, "private_key must be an EC private key, not a public key"
          end

          return if SUPPORTED_EC_CURVES.include?(private_key.group.curve_name)

          raise Errors::InvalidClientAssertionError,
            "EC private_key must use the P-256 curve, got: #{private_key.group.curve_name}"
        end

        # ML-DSA keys have no OpenSSL::PKey subclass of their own, so they arrive here with every other key type
        # that is not RSA or EC. OpenSSL 3.5 is the first version that can load an ML-DSA key.
        sig { params(private_key: OpenSSL::PKey::PKey).void }
        def validate_ml_dsa_key!(private_key)
          algorithm = public_key_algorithm(private_key)
          parameter_set = algorithm && ML_DSA_PARAMETER_SETS[algorithm.oid]
          if parameter_set.nil?
            raise Errors::InvalidClientAssertionError,
              "private_key must be an ML-DSA-65, RSA, or EC private key, got: #{algorithm&.sn || private_key.class}"
          end

          return if parameter_set == ML_DSA_65_ALGORITHM

          raise Errors::InvalidClientAssertionError,
            "#{parameter_set} keys are not supported, because Shopify verifies only ML-DSA-65. Use an ML-DSA-65 key."
        end

        # The algorithm that the key's SubjectPublicKeyInfo names. It is read from the public half of the key, so
        # no private key material is exported.
        sig { params(private_key: OpenSSL::PKey::PKey).returns(T.nilable(OpenSSL::ASN1::ObjectId)) }
        def public_key_algorithm(private_key)
          subject_public_key_info = OpenSSL::ASN1.decode(private_key.public_to_der)
          algorithm = subject_public_key_info.value.first.value.first
          algorithm if algorithm.is_a?(OpenSSL::ASN1::ObjectId)
        rescue OpenSSL::PKey::PKeyError, OpenSSL::ASN1::ASN1Error
          nil
        end

        # ruby-jwt has no ML-DSA algorithm, and the ruby-jwt versions that this gem allows plug in a custom
        # algorithm in different ways. So this builds the compact JWS that `JWT.encode` builds for RS256, with the
        # same header members and JSON encoder, and OpenSSL signs it.
        sig do
          params(claims: T::Hash[String, T.untyped], kid: String, private_key: OpenSSL::PKey::PKey).returns(String)
        end
        def sign_with_ml_dsa_65(claims, kid, private_key)
          header = { "alg" => ML_DSA_65_ALGORITHM, "kid" => kid, "typ" => "JWT" }
          signing_input = "#{base64url(JSON.generate(header))}.#{base64url(JSON.generate(claims))}"

          # No digest: OpenSSL signs the message itself, with the empty context string. That is pure ML-DSA, as
          # RFC 9964 defines it for JOSE, and what Shopify verifies.
          signature = begin
            private_key.sign(nil, signing_input)
          rescue OpenSSL::PKey::PKeyError
            # OpenSSL's message is not passed on, so that no detail of the key can reach a log.
            raise Errors::InvalidClientAssertionError,
              "Could not sign with the ML-DSA-65 private_key. Pass a private key, not a public key."
          end

          "#{signing_input}.#{base64url(signature)}"
        end

        sig { params(value: String).returns(String) }
        def base64url(value)
          Base64.urlsafe_encode64(value, padding: false)
        end

        sig { params(private_key: OpenSSL::PKey::PKey).void }
        def warn_if_deprecated_key(private_key)
          case private_key
          when OpenSSL::PKey::EC
            warn_deprecated_key_once(
              :es256,
              "Signing client assertions with ES256 (EC P-256) keys is deprecated. " \
                "Shopify no longer accepts new ES256 client assertion keys. " \
                "Rotate to an ML-DSA-65 key or an RSA key of at least #{RECOMMENDED_MIN_RSA_KEY_BITS} bits.",
            )
          when OpenSSL::PKey::RSA
            key_bits = private_key.n.num_bits
            return if key_bits >= RECOMMENDED_MIN_RSA_KEY_BITS

            warn_deprecated_key_once(
              :rsa_under_3072,
              "Signing client assertions with an RSA key under #{RECOMMENDED_MIN_RSA_KEY_BITS} bits " \
                "(got #{key_bits} bits) is deprecated. " \
                "Shopify no longer accepts new RSA client assertion keys under #{RECOMMENDED_MIN_RSA_KEY_BITS} bits. " \
                "Rotate to an ML-DSA-65 key or an RSA key of at least #{RECOMMENDED_MIN_RSA_KEY_BITS} bits.",
            )
          end
        end

        sig { params(key_kind: Symbol, message: String).void }
        def warn_deprecated_key_once(key_kind, message)
          should_warn = @deprecated_key_warnings_mutex.synchronize do
            if @warned_deprecated_keys[key_kind]
              false
            else
              @warned_deprecated_keys[key_kind] = true
              true
            end
          end
          return unless should_warn

          ShopifyAPI::Logger.warn(message)
        end

        sig { void }
        def reset_deprecated_key_warnings!
          @deprecated_key_warnings_mutex.synchronize do
            @warned_deprecated_keys.clear
          end
        end
      end
    end
  end
end
