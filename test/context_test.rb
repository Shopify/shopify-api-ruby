# typed: true
# frozen_string_literal: true

require_relative "test_helper"

module ShopifyAPITest
  class ContextTest < Minitest::Test
    def setup
      @reader, writer = IO.pipe
      ENV["HOST"] = "http://localhost:3000"

      ShopifyAPI::Context.setup(
        api_key: "key",
        api_secret_key: "secret",
        api_version: "2023-10",
        scope: ["scope1", "scope2"],
        is_private: true,
        is_embedded: true,
        log_level: :off,
        logger: Logger.new(writer),
        private_shop: "privateshop.myshopify.com",
        user_agent_prefix: "user_agent_prefix1",
        old_api_secret_key: "old_secret",
        api_host: "example.com",
      )
    end

    def test_not_setup
      clear_context
      refute(ShopifyAPI::Context.setup?)
    end

    def test_setup
      assert(ShopifyAPI::Context.setup?)
      assert_equal("key", ShopifyAPI::Context.api_key)
      assert_equal("secret", ShopifyAPI::Context.api_secret_key)
      assert_equal("2023-10", ShopifyAPI::Context.api_version)
      assert_equal("http://localhost:3000", ShopifyAPI::Context.host)
      assert_equal(ShopifyAPI::Auth::AuthScopes.new(["scope1", "scope2"]), ShopifyAPI::Context.scope)
      assert(ShopifyAPI::Context.private?)
      ShopifyAPI::Context.logger.info("test log")
      assert_match(/test log/, @reader.gets)
      assert_equal("privateshop.myshopify.com", ShopifyAPI::Context.private_shop)
      assert_equal("user_agent_prefix1", ShopifyAPI::Context.user_agent_prefix)
      assert_equal("old_secret", ShopifyAPI::Context.old_api_secret_key)
      assert_equal("http", ShopifyAPI::Context.host_scheme)
      assert_equal("localhost", ShopifyAPI::Context.host_name)
      assert_equal("example.com", ShopifyAPI::Context.api_host)

      ShopifyAPI::Context.setup(
        api_key: "key",
        api_secret_key: "secret",
        api_version: "2023-10",
        scope: ["scope1", "scope2"],
        is_private: true,
        is_embedded: true,
        log_level: :off,
        private_shop: "privateshop.myshopify.com",
        user_agent_prefix: "user_agent_prefix1",
        old_api_secret_key: "old_secret",
      )
    end

    def test_active_session_is_thread_safe
      session1 = ShopifyAPI::Auth::Session.new(shop: "test-shop2.myshopify.com", access_token: "token1")
      session2 = ShopifyAPI::Auth::Session.new(shop: "test-shop2.myshopify.com", access_token: "token2")

      session1_set = T.let(false, T::Boolean)
      session2_set = T.let(false, T::Boolean)

      threads = []

      threads << Thread.new do
        ShopifyAPI::Context.activate_session(session1)
        session1_set = true

        sleep(0.1) until session2_set

        assert_equal(session1, ShopifyAPI::Context.active_session)
      end

      threads << Thread.new do
        ShopifyAPI::Context.activate_session(session2)
        session2_set = true

        sleep(0.1) until session1_set

        assert_equal(session2, ShopifyAPI::Context.active_session)
      end

      threads.each(&:join)
    end

    def test_active_session_is_fiber_safe
      session1 = ShopifyAPI::Auth::Session.new(shop: "test-shop1.myshopify.com", access_token: "token1")
      session2 = ShopifyAPI::Auth::Session.new(shop: "test-shop2.myshopify.com", access_token: "token2")

      fibers = [session1, session2].map do |session|
        T.unsafe(Fiber).new do
          ShopifyAPI::Context.activate_session(session)
          Fiber.yield
          ShopifyAPI::Context.active_session
        end
      end

      fibers.each(&:resume)

      assert_equal([session1, session2], fibers.map(&:resume))
    end

    def test_active_session_is_not_inherited_by_a_new_fiber
      ShopifyAPI::Context.activate_session(
        ShopifyAPI::Auth::Session.new(shop: "test-shop1.myshopify.com", access_token: "token1"),
      )

      assert_nil(T.unsafe(Fiber).new { ShopifyAPI::Context.active_session }.resume)
    ensure
      ShopifyAPI::Context.deactivate_session
    end

    def test_active_session_defaults_to_nil
      clear_context
      assert_nil(ShopifyAPI::Context.active_session)
    end

    def test_deactivate_session
      clear_context
      session = ShopifyAPI::Auth::Session.new(shop: "test-shop.myshopify.com", access_token: "token")

      ShopifyAPI::Context.activate_session(session)
      assert_instance_of(ShopifyAPI::Auth::Session, ShopifyAPI::Context.active_session)

      ShopifyAPI::Context.deactivate_session
      assert_nil(ShopifyAPI::Context.active_session)
    end

    def test_unsupported_api_version
      assert_raises(ShopifyAPI::Errors::UnsupportedVersionError) do
        ShopifyAPI::Context.setup(
          api_key: "key",
          api_secret_key: "secret",
          api_version: "unsupported",
          host_name: "host",
          scope: ["scope1", "scope2"],
          is_private: false,
          is_embedded: true,
          logger: Logger.new($stdout),
        )
      end
    end

    def test_with_host_name_and_no_host_env
      clear_context
      old_host = ENV["HOST"]
      ENV["HOST"] = nil

      ShopifyAPI::Context.setup(
        api_key: "key",
        api_secret_key: "secret",
        api_version: "2023-10",
        host_name: "tunnel-o-security.com",
        scope: ["scope1", "scope2"],
        is_private: true,
        is_embedded: true,
        private_shop: "privateshop.myshopify.com",
        user_agent_prefix: "user_agent_prefix1",
        old_api_secret_key: "old_secret",
        log_level: :off,
      )
      assert_equal("https", ShopifyAPI::Context.host_scheme)
      assert_equal("https://tunnel-o-security.com", ShopifyAPI::Context.host)
      assert_equal("tunnel-o-security.com", ShopifyAPI::Context.host_name)
      ENV["HOST"] = old_host
    end

    def test_send_a_warning_if_log_level_is_invalid
      ShopifyAPI::Context.stubs(:log_level).returns(:warn)
      ShopifyAPI::Logger.expects(:warn).with("not_a_level is not a valid log_level. "\
        "Valid options are #{::ShopifyAPI::Logger::LOG_LEVELS.keys.join(", ")}")
      ShopifyAPI::Context.setup(
        api_key: "",
        api_secret_key: "",
        api_version: "2023-10",
        host_name: "",
        scope: [],
        is_private: false,
        is_embedded: true,
        logger: ::Logger.new(T.let(StringIO.new, StringIO)),
        user_agent_prefix: nil,
        old_api_secret_key: nil,
        log_level: :not_a_level,
      )
    end

    def test_scope_config_can_be_optional_and_defaults_to_empty
      ShopifyAPI::Context.setup(
        api_key: "",
        api_secret_key: "",
        api_version: "2023-10",
        host_name: "",
        is_private: false,
        is_embedded: true,
      )

      assert_equal(ShopifyAPI::Auth::AuthScopes.new, ShopifyAPI::Context.scope)
    end

    def test_rest_disabled_defaults_to_false
      ShopifyAPI::Context.setup(
        api_key: "test-key",
        api_secret_key: "test-secret-key",
        api_version: "2023-01",
        is_private: true,
        is_embedded: false,
      )
      refute(ShopifyAPI::Context.rest_disabled)
    end

    def test_rest_disabled_can_be_set_in_setup
      ShopifyAPI::Context.setup(
        api_key: "test-key",
        api_secret_key: "test-secret-key",
        api_version: "2023-01",
        is_private: true,
        is_embedded: false,
        rest_disabled: true,
      )
      assert(ShopifyAPI::Context.rest_disabled)
    end

    def test_expiring_offline_access_tokens_defaults_to_false
      ShopifyAPI::Context.setup(
        api_key: "test-key",
        api_secret_key: "test-secret-key",
        api_version: "2023-01",
        is_private: true,
        is_embedded: false,
      )
      refute(ShopifyAPI::Context.expiring_offline_access_tokens)
    end

    def test_expiring_offline_access_tokens_can_be_configured
      ShopifyAPI::Context.setup(
        api_key: "test-key",
        api_secret_key: "test-secret-key",
        api_version: "2023-01",
        is_private: true,
        is_embedded: false,
        expiring_offline_access_tokens: true,
      )
      assert(ShopifyAPI::Context.expiring_offline_access_tokens)
    end

    def test_empty_old_api_secret_key_is_normalized_to_nil
      ShopifyAPI::Context.setup(
        api_key: "test-key",
        api_secret_key: "test-secret-key",
        api_version: "2023-01",
        is_private: true,
        is_embedded: false,
        old_api_secret_key: "",
      )
      assert_nil(ShopifyAPI::Context.old_api_secret_key)
    end

    def test_openssl_version_warning_is_sent_for_openssl_older_than_3_5
      ["OpenSSL 1.1.1w  11 Sep 2023", "OpenSSL 3.0.13 30 Jan 2024", "OpenSSL 3.4.1 11 Feb 2025"].each do |version|
        log = with_openssl_version_warning_unsent { setup_context_with_openssl_version(version) }

        assert_includes(log, "[ ShopifyAPI | WARN ] Ruby uses #{version} for TLS.")
        assert_includes(
          log,
          "With OpenSSL older than 3.5, TLS connections to Shopify do not use post-quantum key exchange " \
            "(X25519MLKEM768).",
        )
        assert_includes(log, "use a Ruby and an openssl gem built with OpenSSL 3.5 or newer")
        assert_includes(log, "pass openssl_version_warning: false to ShopifyAPI::Context.setup")
      end
    end

    def test_openssl_version_warning_is_sent_once
      log = with_openssl_version_warning_unsent do
        output = StringIO.new
        3.times { setup_context_with_openssl_version("OpenSSL 3.0.13 30 Jan 2024", logger: Logger.new(output)) }
        output.string
      end

      assert_equal(1, log.scan("post-quantum").length)
    end

    def test_no_openssl_version_warning_for_openssl_3_5_or_newer
      ["OpenSSL 3.5.0 8 Apr 2025", "OpenSSL 3.6.0 1 Oct 2025", "OpenSSL 4.0.0 14 Apr 2026"].each do |version|
        log = with_openssl_version_warning_unsent { setup_context_with_openssl_version(version) }

        assert_empty(log)
      end
    end

    def test_no_openssl_version_warning_for_libraries_other_than_openssl
      ["LibreSSL 3.3.6", "AWS-LC 1.48.0", ""].each do |version|
        log = with_openssl_version_warning_unsent { setup_context_with_openssl_version(version) }

        assert_empty(log)
      end
    end

    def test_openssl_version_warning_can_be_silenced
      log = with_openssl_version_warning_unsent do
        setup_context_with_openssl_version("OpenSSL 3.0.13 30 Jan 2024", openssl_version_warning: false)
      end

      assert_empty(log)
    end

    def test_openssl_version_warning_follows_log_level
      log = with_openssl_version_warning_unsent do
        setup_context_with_openssl_version("OpenSSL 3.0.13 30 Jan 2024", log_level: :error)
      end

      assert_empty(log)
    end

    def test_openssl_version_check_reads_the_library_ruby_links
      assert_equal(OpenSSL::OPENSSL_LIBRARY_VERSION, ShopifyAPI::Context.send(:openssl_library_version))
    end

    def test_empty_webhook_key_id_is_normalized_to_nil
      ShopifyAPI::Context.setup(
        api_key: "test-key",
        api_secret_key: "test-secret-key",
        api_version: "2023-01",
        is_private: true,
        is_embedded: false,
        webhook_key_id: "",
      )
      assert_nil(ShopifyAPI::Context.webhook_key_id)
    end

    def teardown
      ShopifyAPI::Context.deactivate_session
    end

    private

    def with_openssl_version_warning_unsent
      notified = ShopifyAPI::Context.instance_variable_get(:@notified_openssl_version)
      ShopifyAPI::Context.instance_variable_set(:@notified_openssl_version, false)
      yield
    ensure
      ShopifyAPI::Context.instance_variable_set(:@notified_openssl_version, notified)
    end

    def setup_context_with_openssl_version(version, logger: nil, log_level: :warn, openssl_version_warning: true)
      output = StringIO.new
      ShopifyAPI::Context.stubs(:openssl_library_version).returns(version)
      ShopifyAPI::Context.setup(
        api_key: "key",
        api_secret_key: "secret",
        api_version: "2023-10",
        is_private: false,
        is_embedded: true,
        log_level: log_level,
        logger: logger || Logger.new(output),
        openssl_version_warning: openssl_version_warning,
      )
      output.string
    end

    def clear_context
      ShopifyAPI::Context.setup(
        api_key: "",
        api_secret_key: "",
        api_version: "2023-10",
        host_name: "",
        scope: [],
        is_private: false,
        is_embedded: true,
        user_agent_prefix: nil,
        old_api_secret_key: nil,
        log_level: :off,
      )
    end
  end
end
