# Performing OAuth

Once the library is set up for your project, you'll be able to use it to start adding functionality to your app. The first thing your app will need to do is to obtain an access token to the Admin API by performing the OAuth process.

To do this, you can follow the steps below.
For more information on authenticating a Shopify app please see the [Types of Authentication](https://shopify.dev/docs/apps/auth#types-of-authentication) page.

#### Table of contents
- [Session Persistence](#session-persistence)
- [Supported types of OAuth Flow](#supported-types-of-oauth)
- [Note about Rails](#note-about-rails)
- [Performing OAuth](#performing-oauth-1)
  - [Token Exchange](#token-exchange)
  - [Authorization Code Grant](#authorization-code-grant)
  - [Client Credentials Grant](#client-credentials-grant)
- [Expiring Offline Access Tokens](#expiring-offline-access-tokens)
  - [Refreshing Access Tokens](#refreshing-access-tokens)
  - [Migrating Non-Expiring Tokens to Expiring Tokens](#migrating-non-expiring-tokens-to-expiring-tokens)
- [Using OAuth Session to make authenticated API calls](#using-oauth-session-to-make-authenticated-api-calls)

## Session Persistence
Session persistence is deprecated from the `ShopifyAPI` library gem since [version 12.3.0](https://github.com/Shopify/shopify-api-ruby/blob/main/CHANGELOG.md#version-1230). The responsibility of session storage typically is fulfilled by the web framework middleware.
This API library's focus is on making requests and facilitate session creation.

⚠️ If you're not using the [ShopifyApp](https://github.com/Shopify/shopify_app) gem, you may use ShopifyAPI to perform OAuth to create sessions, but you must implement your own session storage method to persist the session information to be used in authenticated API calls.

## Supported Types of OAuth
> [!TIP]
> If you are building an embedded app, we **strongly** recommend using [Shopify managed installation](https://shopify.dev/docs/apps/auth/installation#shopify-managed-installation)
with [token exchange](#token-exchange) instead of the authorization code grant flow.

1. [Token Exchange](#token-exchange)
    - OAuth flow by exchanging the current user's [session token (shopify id token)](https://shopify.dev/docs/apps/auth/session-tokens) for an
[access token](https://shopify.dev/docs/apps/auth/access-token-types/online.md).
    - Recommended and is only available for embedded apps
    - Doesn't require redirects, which makes authorization faster and prevents flickering when loading the app
    - Access scope changes are handled by [Shopify managed installation](https://shopify.dev/docs/apps/auth/installation#shopify-managed-installation)
2. [Authorization Code Grant](#authorization-code-grant)
    - OAuth flow that requires the app to redirect the user to Shopify for installation/authorization of the app to access the shop's data.
    - Suitable for non-embedded apps
    - Installations, and access scope changes are managed by the app
3. [Client Credentials Grant](#client-credentials-grant)
    - Suitable for apps without a UI
    - Doesn't require user interaction in the browser
    - Access scope changes are handled by [Shopify managed installation](https://shopify.dev/docs/apps/auth/installation#shopify-managed-installation)

## Note about Rails
If using in the Rails framework, we highly recommend you use the [shopify_app](https://github.com/Shopify/shopify_app) gem to perform OAuth, you won't have to follow the instructions below to start your own OAuth flow.
  - See `ShopifyApp`'s [documentation on session storage](https://github.com/Shopify/shopify_app/blob/main/docs/shopify_app/sessions.md#sessions)

If you aren't using Rails, you can look at how the `ShopifyApp` gem handles OAuth flow for further examples:
- Token Exchange Flow
  - [Token Exchange](https://github.com/Shopify/shopify_app/blob/main/lib/shopify_app/auth/token_exchange.rb)
    - Completes token exchange flow to get online and offline access tokens
- Authorization Code Grant Flow
    - [Session Controller](https://github.com/Shopify/shopify_app/blob/main/app/controllers/shopify_app/sessions_controller.rb)
      - Triggering and redirecting user to **begin** OAuth flow
    - [Callback Controller](https://github.com/Shopify/shopify_app/blob/main/app/controllers/shopify_app/callback_controller.rb)
      - Creating / storing sessions to **complete** the OAuth flow

## Performing OAuth
### Token Exchange
#### Steps
1. Enable [Shopify managed installation](https://shopify.dev/docs/apps/auth/installation#shopify-managed-installation)
    by configuring your scopes [through the Shopify CLI](https://shopify.dev/docs/apps/tools/cli/configuration).
2. [Perform token exchange](#perform-token-exchange) to get an access token.

#### Perform Token Exchange
Use [`ShopifyAPI::Auth::TokenExchange`](https://github.com/Shopify/shopify-api-ruby/blob/main/lib/shopify_api/auth/token_exchange.rb) to
exchange a [session token](https://shopify.dev/docs/apps/auth/session-tokens) (Shopify Id Token) for an [access token](https://shopify.dev/docs/apps/auth/access-token-types/online.md).

#### Input
| Parameter      | Type                   | Required? | Default Value | Notes                                                                                                       |
| -------------- | ---------------------- | :-------: | :-----------: | ----------------------------------------------------------------------------------------------------------- |
| `session_token` | `String` | Yes| - | The session token (Shopify Id Token) provided by App Bridge in either the request 'Authorization' header or URL param when the app is loaded in Admin. Its `dest` claim determines which shop receives the token exchange request. |
| `requested_token_type` | `TokenExchange::RequestedTokenType` | Yes | - | The type of token requested. Online: `TokenExchange::RequestedTokenType::ONLINE_ACCESS_TOKEN` or offline: `TokenExchange::RequestedTokenType::OFFLINE_ACCESS_TOKEN`. |
| `shop` | `String` | No | `nil` | **Deprecated**, will be removed in v17.0.0. Ignored for the request host; the shop always comes from the session token `dest` claim. If passed, logs a deprecation warning. |

#### Output
This method returns the new `ShopifyAPI::Auth::Session` object from the token exchange, 
your app should store this `Session` object to be used later [when making authenticated API calls](#using-oauth-session-to-make-authenticated-api-calls).

#### Example
```ruby

# `session_token` is the session token provided by App Bridge either in:
#   - the request 'Authorization' header as `Bearer this-is-the-session_token`
#   - or as a URL param `id_token=this-is-the-session_token`
# The shop is taken from the token's `dest` claim (see session token documentation).

def authenticate(session_token)
  session = ShopifyAPI::Auth::TokenExchange.exchange_token(
     session_token: session_token,
     requested_token_type: ShopifyAPI::Auth::TokenExchange::RequestedTokenType::OFFLINE_ACCESS_TOKEN,
     # or if you're requesting an online access token:
     # requested_token_type: ShopifyAPI::Auth::TokenExchange::RequestedTokenType::ONLINE_ACCESS_TOKEN,
   )

  SessionRepository.store_session(session)
end

```

### Authorization Code Grant
##### Steps
1. [Add a route to start OAuth](#1-add-a-route-to-start-oauth)
2. [Add an Oauth callback route](#2-add-an-oauth-callback-route)
3. [Begin OAuth](#3-begin-oauth)
4. [Handle OAuth Callback](#4-handle-oauth-callback)

#### 1. Add a route to start OAuth
Add a route to your app to start the OAuth process.

```ruby
class ShopifyAuthController < ApplicationController
  def login
    # This method will trigger the start of the OAuth process
  end
end
```

#### 2. Add an OAuth callback route
After the app is authenticated with Shopify, the Shopify platform will send a request back to your app using this route
(which you will provide as the `redirect_path` parameter to `begin_auth` method, in [step 3 - Begin OAuth](#3-begin-oauth)).
```ruby
class ShopifyCallbackController < ApplicationController
  def callback
    # This callback method will be called once user grants permission to this app from Shopify Admin.
  end
```

#### 3. Begin OAuth
To request access scopes from the shop during authorization code grant OAuth flow, 
configure access scopes needed by adding the `scope` parameter to the `ShopifyAPI::Context.setup` method in your configuration.

```ruby
ShopifyAPI::Context.setup(
  api_key: <SHOPIFY_API_KEY>,
  api_secret_key: <SHOPIFY_API_SECRET>,
  api_version: <SHOPIFY_API_VERSION>,
  scope: <SHOPIFY_API_SCOPES>, # Accepts array or string: "read_orders, write_products" or ["read_orders", "write_products"]
  ...
  )
```

Use [`ShopifyAPI::Auth::Oauth.begin_auth`](https://github.com/Shopify/shopify-api-ruby/blob/main/lib/shopify_api/auth/oauth.rb#L22) method to start OAuth process for your app.

#### Input
| Parameter      | Type                   | Required? | Default Value | Notes                                                                                                       |
| -------------- | ---------------------- | :-------: | :-----------: | ----------------------------------------------------------------------------------------------------------- |
| `shop`          | `String`               |    Yes    |       -       | A Shopify domain name in the form `{exampleshop}.myshopify.com`.                                            |
| `redirect_path` | `String`               |    Yes    |       -       | The redirect path used for callback with a leading `/`. The route should be allowed under the app settings. |
| `is_online`     | `Boolean`              |    No     |    `true`     | `true` if the session is online and `false` otherwise.                                                      |
| `scope_override`| `String` or `[String]` |    No     |     `nil`     |  `nil` will request access scopes configured in `ShopifyAPI::Context.setup` during OAuth flow. Modify this to override the access scopes being requested. Accepts array or string: "read_orders, write_products" or ["read_orders", "write_products"]. |

#### Output
`begin_auth` method will return a hash result in the form of:
```ruby
{
  auth_route: String,
  cookie: ShopifyAPI::Auth::Oauth::SessionCookie,
}
```

| Key | Type | Notes |
|-----|------|-------|
|`auth_route`|`String`|URI that will be used for redirecting the user to the Shopify Authentication screen|
|`cookie`|`ShopifyAPI::Auth::Oauth::SessionCookie`|A session cookie to store on the user's browser. |

##### Example
Your app should take the returned values from the `begin_auth` method and:

1. Set the cookie in the user's browser. We strongly recommend that you use secure, httpOnly cookies for this to help prevent session hijacking.
2. Redirect the user to authorization url defined by `auth_route`.
   - This will redirect the user to the Shopify Admin page to authorize/grant permission to the app.

An example is shown below in a Rails app but these steps could be applied in any framework:

```ruby
class ShopifyAuthController < ApplicationController
  def login
    shop = request.headers["Shop"]

    # Builds the authorization URL route to redirect the user to
    auth_response = ShopifyAPI::Auth::Oauth.begin_auth(shop: domain, redirect_path: "/auth/callback")

    # Store the authorization cookie
    cookies[auth_response[:cookie].name] = {
      expires: auth_response[:cookie].expires,
      secure: true,
      http_only: true,
      value: auth_response[:cookie].value
    }

    # Redirect the user to "auth_response[:auth_route]" to allow user to grant the app permission
    # This will lead the user to the Shopify Authorization page
    head 307
    response.set_header("Location", auth_response[:auth_route])
  end
end
```

⚠️ You can see a concrete example in the `ShopifyApp` gem's [SessionController](https://github.com/Shopify/shopify_app/blob/main/app/controllers/shopify_app/sessions_controller.rb).

#### 4. Handle OAuth Callback
When the user grants permission to the app in Shopify admin, they'll be redirected back to the app's callback route
(configured in [Step 2 - Add an OAuth callback route](#2-add-an-oauth-callback-route)).

Use [`ShopifyAPI::AuthL::Oauth.validate_auth_callback`](https://github.com/Shopify/shopify-api-ruby/blob/main/lib/shopify_api/auth/oauth.rb#L60) method to finalize the OAuth process.

##### Input
| Parameter    | Type    | Notes                                                                                                       |
| ------------ | --------| ----------------------------------------------------------------------------------------------------------- |
| `cookies`    | `Hash`  | All browser cookies in a hash format with key and value as `String` |
| `auth_query` | `ShopifyAPI::Auth::Oauth::AuthQuery`| An `AuthQuery` containing the authorization request information used to validate the request.|

##### Output
This method returns a hash containing the new session and a cookie to be set in the browser in form of:
```ruby
{
    session: ShopifyAPI::Auth::Session,
    cookie: ShopifyAPI::Auth::Oauth::SessionCookie,
}
```
| Key | Type | Notes |
|-----|------|-------|
|`session`|`ShopifyAPI::Auth::Session`|A session object that contains necessary information to identify the session like `shop`, `access_token`, `scope`, etc.|
|`cookie` |`ShopifyAPI::Auth::Oauth::SessionCookie`|A session cookie to store on the user's browser. |

##### Example
Your app should call `validate_auth_callback` to construct the `Session` object and cookie that will be used later for authenticated API requests.

1. Call `validate_auth_callback` to construct `Session` and `SessionCookie`.
2. Update browser cookies with the new value for the session.
3. Store the `Session` object to be used later when [making authenticated API calls](#using-oauth-session-to-make-authenticated-api-calls).
   - See [Make a GraphQL API call](https://github.com/Shopify/shopify-api-ruby/blob/main/docs/usage/graphql.md), or
   [Make a REST API call](https://github.com/Shopify/shopify-api-ruby/blob/main/docs/usage/rest.md) for examples on how to use the result `Session` object.

An example is shown below in a Rails app but these steps could be applied in any framework:

```ruby
def callback
  begin
    # Create an AuthQuery object from the request parameters,
    # and pass the list of cookies to `validate_auth_callback`
    auth_result = ShopifyAPI::Auth::Oauth.validate_auth_callback(
      cookies: cookies.to_h,
      auth_query: ShopifyAPI::Auth::Oauth::AuthQuery.new(
        request.parameters.symbolize_keys.except(:controller, :action)
      )
    )

    # Update cookies with the authorized access token from result
    cookies[auth_result[:cookie].name] = {
      expires: auth_result[:cookie].expires,
      secure: true,
      http_only: true,
      value: auth_result[:cookie].value
    }

    # Store the Session object if your app has a DB/file storage for session persistence
    # This session object could be retrieved later to make authenticated API requests to Shopify
    MyApp::SessionRepository.store_session(auth_result[:session])

    puts("OAuth complete! New access token: #{auth_result[:session].access_token}")

    head 307
    response.set_header("Location", "<some-redirect-url>")
  rescue => e
    puts(e.message)
    head 500
  end
end
```
⚠️ You can see a concrete example in the `ShopifyApp` gem's [CallbackController](https://github.com/Shopify/shopify_app/blob/main/app/controllers/shopify_app/callback_controller.rb).

### Client Credentials Grant

> [!NOTE]
> Existing client-secret eligibility rules are unchanged. Assertion authentication also supports eligible
> public apps with a registered public key and an existing installation on the target shop, when the
> Shopify token endpoint supports this authentication method.

> [!WARNING]
> [token exchange](#token-exchange) (for embedded apps) or the [authorization code grant](#authorization-code-grant) should be used instead of the client credentials grant, if your app is a browser based web app.

#### Perform Client Credentials Grant
Use [`ShopifyAPI::Auth::ClientCredentials`](https://github.com/Shopify/shopify-api-ruby/blob/main/lib/shopify_api/auth/client_credentials.rb) to
obtain an application-only access token using the [app's client ID and client secret](https://shopify.dev/docs/apps/build/authentication-authorization/client-secrets),
or a [signed client assertion](#client-assertion-authentication).

Client-credentials requests do not follow HTTP redirects, with either authentication method. A redirect
raises `ShopifyAPI::Errors::HttpResponseError`; no request is sent to its target. This prevents a 307/308
from forwarding the credential-bearing POST body. This intentionally changes the previous secret-path
behavior, including when global HTTParty defaults enable redirects. Explicit routing and connection
settings remain supported, and other operations keep their redirect policy.

#### Input
| Parameter      | Type                   | Required? | Default Value | Notes                                                                                                       |
| -------------- | ---------------------- | :-------: | :-----------: | ----------------------------------------------------------------------------------------------------------- |
| `shop`         | `String` | Yes | - | A Shopify domain name in the form `{exampleshop}.myshopify.com`. |
| `client_assertion` | `String` | No | `nil` | A signed JWT client assertion. When omitted or `nil`, the grant authenticates with the app's client secret as before. Leading or trailing whitespace is rejected rather than trimmed. See [Client Assertion Authentication](#client-assertion-authentication). |

#### Output
This method returns the new `ShopifyAPI::Auth::Session` object from the client credentials grant, your app should store this `Session` object to be used later [when making authenticated API calls](#using-oauth-session-to-make-authenticated-api-calls).

#### Example
```ruby

# `shop` is the shop domain name - "this-is-my-example-shop.myshopify.com"

def authenticate(shop)
  session = ShopifyAPI::Auth::ClientCredentials.client_credentials(
     shop: shop,
   )
  SessionRepository.store_session(session)
end

```

### Client Assertion Authentication

Instead of the app's client secret, the client credentials grant can authenticate with a short-lived JWT
client assertion signed by a private key your app owns. Pass the assertion as `client_assertion:`; the
request then sends only `client_id`, `grant_type`, `client_assertion_type` and `client_assertion`, and no
client secret.

To generate a key pair, register its public key with your app and see the claims Shopify expects, read
[Get application-only access tokens](https://shopify.dev/docs/apps/build/authentication-authorization/application-only-access-tokens).

> [!IMPORTANT]
> An assertion is **single use**. Every token request — including every retry after a failure — needs a
> newly created assertion, because a second use of the same assertion is refused. This library makes one
> HTTP attempt per call and does not follow redirects on the assertion request, so a consumed assertion is
> never replayed on your behalf.

The assertion request uses the same HTTP transport as other requests. For this call only, it sends
`basic_auth` and `digest_auth` as `nil`, so inherited Basic or digest credentials are never attached and
HTTParty cannot replay the single-use assertion against a digest challenge. Global HTTParty defaults are
not modified, connection settings such as proxy, CA, and timeout configuration remain in effect, and so do
non-credential headers. Requests without an assertion keep their authentication and connection settings,
but follow the same no-redirect policy.

The request also fails before I/O with `ShopifyAPI::Errors::InvalidHttpRequestError` if
`ShopifyAPI::Context.api_host` contains URL userinfo (`user:password@host`). HTTParty rebuilds Basic
credentials from the URL after the `nil` override, so those credentials would otherwise be sent.

Everything else in global HTTParty state is yours to control, and this library neither inspects nor changes
it. Two cases are worth calling out: a `logger` with `log_format: :curl` writes `request.raw_body`, and
therefore the assertion, into your application log; and default headers such as `Cookie` or
`Proxy-Authorization`, along with `HTTParty.cookies`, are attached to this request like any other. Custom
connection adapters and diagnostic logging must not add OAuth credentials, replay the assertion, or log it.

Your app owns the key pair. This library never generates, imports, stores, or rotates keys, and never reads
a key from `ShopifyAPI::Context`. Register the matching public key with Shopify and pass its key ID as
`kid`. Omitting `client_assertion` keeps the existing client-secret behavior, and a blank or non-`String`
value raises `ShopifyAPI::Errors::InvalidClientAssertionError` rather than silently falling back to the
secret.

> [!IMPORTANT]
> **You must supply the target shop's permanent domain.** The helper normalizes case and surrounding
> whitespace only; it does not look up the permanent domain or verify the shop's identity. Every domain that
> is not a `myshopify.com` domain is rejected, including custom storefront domains and the development
> domains `ShopifyAPI::Utils::ShopValidator` trusts. A valid
> `myshopify.com` domain is used as supplied, so you must select the correct shop and use the same canonical
> domain when exchanging the assertion.

#### Creating an assertion

[`ShopifyAPI::Auth::ClientAssertion.create`](https://github.com/Shopify/shopify-api-ruby/blob/main/lib/shopify_api/auth/client_assertion.rb)
is an optional helper that signs an assertion with a key your app already holds in memory. It needs no
client secret, reads `ShopifyAPI::Context.api_key` only as the default for `client_id`, and logs a
one-time deprecation warning through `ShopifyAPI::Logger` when signing with a deprecated key.

| Parameter | Type | Required? | Default Value | Notes |
| --------- | ---- | :-------: | :-----------: | ----- |
| `shop` | `String` | Yes | - | The shop's permanent `{shop}.myshopify.com` domain, which becomes the assertion's `aud`. Only case and surrounding whitespace are normalized; a bare shop handle, a full URL, an `admin.shopify.com/store/{shop}` URL, and anything that is not a `myshopify.com` domain are all rejected. Not used when `audience` is supplied. |
| `client_id` | `String` | No | `ShopifyAPI::Context.api_key` | Your app's client ID. Becomes both `iss` and `sub`, which Shopify requires to match the `client_id` the token request sends — so the default is normally the right value. |
| `kid` | `String` | Yes | - | The key ID of the registered public key. Surrounding whitespace is trimmed, and a `kid` longer than 255 characters is rejected, since Shopify cannot store one. |
| `private_key` | `OpenSSL::PKey::PKey` | Yes | - | An ML-DSA-65 private key (`ML-DSA-65`), an `OpenSSL::PKey::RSA` private key of at least 2048 bits (`RS256`), or an `OpenSSL::PKey::EC` P-256 private key (`ES256`). Signing with `ES256` or an RSA key under 3072 bits is deprecated and logs a warning once per process; use `ML-DSA-65` or an RSA key of at least 3072 bits for new keys (see [Signing keys](#signing-keys)). Other ML-DSA parameter sets, smaller RSA keys, other EC curves, public keys, and anything else are rejected. |
| `lifetime_seconds` | `Integer` | No | `60` | Must be between 1 and 300. Out-of-range values are rejected, not clamped. |
| `audience` | `String` | No | `nil` | Sets the `aud` claim directly and skips all `shop` validation. For development environments only, where the shop's permanent domain is not a `myshopify.com` domain; you are responsible for the value. |

```ruby
# `private_key` is an ML-DSA-65, RSA, or EC private key your app loaded itself, for example with
# OpenSSL::PKey.read(pem) once at boot.
def authenticate_with_assertion(shop, private_key)
  assertion = ShopifyAPI::Auth::ClientAssertion.create(
    shop: shop,
    kid: "my-registered-key-id",
    private_key: private_key,
  )

  session = ShopifyAPI::Auth::ClientCredentials.client_credentials(
    shop: shop,
    client_assertion: assertion,
  )
  SessionRepository.store_session(session)
end
```

The helper selects the algorithm from the key (`ML-DSA-65`, `RS256`, or `ES256`), and the claims (`iss`,
`sub`, `aud`, `iat`, `exp`, and a fresh `jti` per call) are built by the library. Supplying your own claims,
headers, or algorithm is not supported. If you sign elsewhere — with a KMS or HSM, for example — skip this
helper and pass the finished assertion string straight to `client_credentials`.

Keep the signing host's clock synchronized. Shopify checks `iat` and `exp` against its own clock, so a host
whose clock is off can sign assertions that are rejected. If the clock may drift, raise `lifetime_seconds`
toward 300.

Pass the full `{shop}.myshopify.com` domain to both calls, as the example above does. The signer and
`client_credentials` accept the same canonical domain, so one value works for both.

A development store whose permanent domain is not a `myshopify.com` domain is rejected by the signer. Pass
`audience:` in that case, built as
`https://{permanent domain}/admin/oauth/access_token`, and keep it out of production code paths.

Your app still needs its real client secret configured: `ShopifyAPI::Context.setup` requires
`api_secret_key`, and other parts of this library use it, such as webhook HMAC and session-token
verification. On the assertion path it is never read, never sent, and never used.

#### Signing keys

| Key | Algorithm | Use it for |
| --- | --------- | ---------- |
| ML-DSA-65 private key | `ML-DSA-65` | New keys. ML-DSA-65 is a post-quantum signature algorithm. It needs a Ruby whose `openssl` links OpenSSL 3.5 or later. |
| RSA private key of 3072 bits or more | `RS256` | New keys, when your Ruby's OpenSSL is older than 3.5. |

> [!NOTE]
> Shopify no longer accepts new `ES256` (EC P-256) keys or new RSA keys shorter than 3072 bits for
> client assertions, while existing registered keys continue to work. `ClientAssertion.create` still
> signs with `ES256` and 2048-to-3071-bit RSA keys, and logs a deprecation warning once per process
> (per deprecated key type) through `ShopifyAPI::Logger.warn`. Rotate existing deprecated keys to an
> `ML-DSA-65` key or an RSA key of at least 3072 bits.

Check the OpenSSL that your Ruby uses with `ruby -ropenssl -e 'puts OpenSSL::OPENSSL_LIBRARY_VERSION'`. An
older OpenSSL cannot load an ML-DSA key, so `OpenSSL::PKey.read` raises before the helper sees the key.

The helper signs with pure ML-DSA-65 and the empty context string, as RFC 9964 defines for JWTs. It refuses
ML-DSA-44 and ML-DSA-87 keys, because Shopify verifies only ML-DSA-65, and it never signs with another
algorithm instead.

To create an ML-DSA-65 key with the OpenSSL 3.5 command line, and the public JWK that you register for it:

```bash
openssl genpkey -algorithm ML-DSA-65 -out private.pem  # Keep it in your secret manager.
```

```ruby
private_key = OpenSSL::PKey.read(File.read("private.pem"))
# The JWK "pub" is the raw 1952-byte public key, base64url-encoded without padding.
raw_public_key = OpenSSL::ASN1.decode(private_key.public_to_der).value[1].value
jwk = {
  kty: "AKP",
  alg: "ML-DSA-65",
  kid: "my-registered-key-id",
  pub: Base64.urlsafe_encode64(raw_public_key, padding: false),
}
puts JSON.generate(jwk)
```

Register an RSA key as an `RSA` JWK with `alg` `RS256`. Use the same `kid` in the JWK and in the `kid:`
argument.

#### Troubleshooting

A `401 invalid_client` response means the assertion was rejected. The response doesn't say why, so check
that:

- the `kid` names an active key registered for this app
- the assertion was signed with that key's private key
- the registered JWK's `alg` is the algorithm that the key signs with: `ML-DSA-65`, `RS256`, or `ES256`
- `aud` is `https://{the shop's permanent domain}/admin/oauth/access_token`
- `iss` and `sub` are the `client_id` the request sends
- the assertion is new: each one can only be used once

A `5xx` response is temporary. Sign a new assertion before you retry.

## Expiring Offline Access Tokens


To start requesting expiring offline access tokens, set the `expiring_offline_access_tokens` parameter to `true` when setting up the Shopify context:

```ruby
ShopifyAPI::Context.setup(
  api_key: <SHOPIFY_API_KEY>,
  api_secret_key: <SHOPIFY_API_SECRET>,
  api_version: <SHOPIFY_API_VERSION>,
  scope: <SHOPIFY_API_SCOPES>,
  expiring_offline_access_tokens: true, # Enable expiring offline access tokens
  ...
)
```

When enabled:
- **Authorization Code Grant**: The OAuth flow will request expiring offline access tokens by sending `expiring: 1` parameter
- **Token Exchange**: When requesting offline access tokens via token exchange, the flow will request expiring tokens

The resulting `Session` object will contain:
- `access_token`: The access token that will eventually expire
- `expires`: The expiration time for the access token
- `refresh_token`: A token that can be used to refresh the access token
- `refresh_token_expires`: The expiration time for the refresh token

### Refreshing Access Tokens

When your access token expires, you can use the refresh token to obtain a new access token using the `ShopifyAPI::Auth::RefreshToken.refresh_access_token` method.

#### Input
| Parameter      | Type     | Required? | Notes                                                                                           |
| -------------- | -------- | :-------: | ----------------------------------------------------------------------------------------------- |
| `shop`         | `String` | Yes       | A Shopify domain name in the form `{exampleshop}.myshopify.com`.                               |
| `refresh_token`| `String` | Yes       | The refresh token from the session.                                                             |

#### Output
This method returns a new `ShopifyAPI::Auth::Session` object with a fresh access token and a new refresh token. Your app should store this new session to replace the expired one.

#### Example
```ruby
def refresh_session(shop, refresh_token)
  begin
    # Refresh the access token using the refresh token
    new_session = ShopifyAPI::Auth::RefreshToken.refresh_access_token(
      shop: shop,
      refresh_token: refresh_token
    )

    # Store the new session, replacing the old one
    MyApp::SessionRepository.store_shop_session(new_session)
  rescue ShopifyAPI::Errors::HttpResponseError => e
    puts("Failed to refresh access token: #{e.message}")
    raise e
  end
end
```
#### Checking Token Expiration
The `Session` object provides helper methods to check if tokens have expired:

```ruby
session = MyApp::SessionRepository.retrieve_shop_session_by_shopify_domain(shop)

# Check if the access token has expired
if session.expired?
  # Access token has expired, refresh it
  new_session = ShopifyAPI::Auth::RefreshToken.refresh_access_token(
    shop: session.shop,
    refresh_token: session.refresh_token
  )
  MyApp::SessionRepository.store_shop_session(new_session)
end

# Check if the refresh token has expired
if session.refresh_token_expired?
  # Refresh token has expired, need to re-authenticate with OAuth
end
```

### Migrating Non-Expiring Tokens to Expiring Tokens

If you have existing non-expiring offline access tokens and want to migrate them to expiring tokens, you can use the `ShopifyAPI::Auth::TokenExchange.migrate_to_expiring_token` method. This performs a token exchange that converts your non-expiring offline token into an expiring one with a refresh token.

> [!WARNING]
> This is a **one-time, irreversible migration** per shop. Once you migrate a shop's token to an expiring token, you cannot convert it back to a non-expiring token. The shop would need to reinstall your app with `expiring_offline_access_tokens: false` in your Context configuration to obtain a new non-expiring token.

#### Input
| Parameter      | Type     | Required? | Notes                                                                                           |
| -------------- | -------- | :-------: | ----------------------------------------------------------------------------------------------- |
| `shop`         | `String` | Yes       | A Shopify domain name in the form `{exampleshop}.myshopify.com`.                               |
| `non_expiring_offline_token` | `String` | Yes | The non-expiring offline access token to migrate. |

#### Output
This method returns a new `ShopifyAPI::Auth::Session` object with an expiring access token and refresh token. Your app should store this new session to replace the non-expiring one.

#### Example
```ruby
def migrate_shop_to_expiring_offline_token(shop)
  # Retrieve the existing non-expiring session
  old_session = MyApp::SessionRepository.retrieve_shop_session_by_shopify_domain(shop)

  # Migrate to expiring token
  new_session = ShopifyAPI::Auth::TokenExchange.migrate_to_expiring_token(
    shop: shop,
    non_expiring_offline_token: old_session.access_token
  )

  # Store the new expiring session, replacing the old one
  MyApp::SessionRepository.store_shop_session(new_session)
end
```

#### Migration Strategy
When migrating your app to use expiring tokens, follow this order:

1. **Update your database schema** to add `expires_at` (timestamp), `refresh_token` (string) and `refresh_token_expires` (timestamp) columns to your session storage
2. **Implement refresh logic** in your app to handle token expiration using `ShopifyAPI::Auth::RefreshToken.refresh_access_token`
3. **Enable expiring tokens in your Context setup** so new installations will request and receive expiring tokens:
   ```ruby
   ShopifyAPI::Context.setup(
     expiring_offline_access_tokens: true,
     # ... other config
   )
   ```
4. **Migrate existing non-expiring tokens** for shops that have already installed your app using the migration method above

## Using OAuth Session to make authenticated API calls
Once your OAuth flow is complete, and you have persisted your `Session` object, you may use that `Session` object to make authenticated API calls.

Example:
```ruby
def make_api_request(shop)
  # 1. Retrieve the Session object stored from previous step
  session = MyApp::SessionRepository.retrieve_session_for_shop(shop)

  # 2. Create API client with the session information
  # session must be type `ShopifyAPI::Auth::Session`
  graphql_client = ShopifyAPI::Clients::Graphql::Admin.new(session: session)

  # 3. Use API client to make queries
  response = graphql_client.query(query: MY_API_QUERY)

  # 4. Use the response for your app
  ...
end
```

#### Setting `active_session`
Alternatively, if you don't want to keep having to retrieve a Session object for a shop, you may set [`ShopifyAPI::Context.active_session`](https://github.com/Shopify/shopify-api-ruby/blob/main/lib/shopify_api/context.rb#L144).
All of the API client classes will [use the `active_session`](https://github.com/Shopify/shopify-api-ruby/blob/c3bb9d8f8b6053756149a4cf9299e059ec337544/lib/shopify_api/clients/http_client.rb#L13) if the `session` passed in is `nil`.

Example:
```ruby
#### Configuration
def configure_app
  # This method is called before making authenticated API calls
  session = retrieve_session_from_file # your implementation of retrieving a session

  # Activate session to be used in all API calls
  # session must be type `ShopifyAPI::Auth::Session`
  ShopifyAPI::Context.activate_session(session)

end

#### Using clients to make authenticated API calls
def make_api_request
  # 1. Create API client without session information
  # The graphql_client will use `ShopifyAPI::Context.active_session` when making API calls
  graphql_client = ShopifyAPI::Clients::Graphql::Admin.new

  # 2. Use API client to make queries
  ...
end

```

⚠️ See following docs on how to use the API clients:
- [Make a GraphQL API call](https://github.com/Shopify/shopify-api-ruby/blob/main/docs/usage/graphql.md)
- [Make a REST API call](https://github.com/Shopify/shopify-api-ruby/blob/main/docs/usage/rest.md)
