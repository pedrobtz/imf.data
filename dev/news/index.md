# Changelog

## imf.data (development version)

## imf.data 0.3.0

CRAN release: 2026-12-08

### Breaking changes

- HTTP requests now go through
  [zuhttp](https://cran.r-project.org/package=zuhttp), a minimal client
  on the system’s own TLS stack, instead of httr2, and JSON is parsed
  with zujson instead of jsonlite
  ([\#32](https://github.com/pedrobtz/imf.data/issues/32)). The data
  returned is unchanged. What differs is around the edges:
  - [`set_imf_proxy()`](https://pedrobtz.github.io/imf.data/dev/reference/set_imf_proxy.md)
    supports `http://` proxies with Basic authentication only.
    `auth = "digest"`, `"digest_ie"`, `"gssnegotiate"`, `"ntlm"` and
    `"any"` now raise an error, as do `https://` and `socks5://` proxy
    URLs ([\#49](https://github.com/pedrobtz/imf.data/issues/49)). A
    proxy taken from the environment (`HTTPS_PROXY`, `ALL_PROXY`) must
    be an `http://` proxy too; any other makes every request fail.
  - With
    [`set_imf_proxy()`](https://pedrobtz.github.io/imf.data/dev/reference/set_imf_proxy.md),
    `NO_PROXY` is no longer consulted.
  - On macOS, HTTPS through a proxy, whether set with
    [`set_imf_proxy()`](https://pedrobtz.github.io/imf.data/dev/reference/set_imf_proxy.md)
    or taken from the environment, currently fails with CRAN’s zuhttp
    binaries for Intel Macs and for every Mac on R-oldrel; installing
    zuhttp from source avoids it (see
    [`?set_imf_proxy`](https://pedrobtz.github.io/imf.data/dev/reference/set_imf_proxy.md),
    [zuhttp#365](https://github.com/pedrobtz/zuhttp/issues/365)).
  - An HTTP error from the API is now a plain error carrying the status
    and the API’s message, not an `httr2_http_<status>` condition
    ([\#45](https://github.com/pedrobtz/imf.data/issues/45)). Network
    failures raise zuhttp’s classed conditions (`zu_error`).
  - Statuses 408, 429, 500, 502, 503 and 504 are retried (httr2 retried
    429 and 503), and a `Retry-After` of up to 60 seconds is honoured.
    The 60-second timeout is now per attempt, with 200 seconds for the
    whole call across its three attempts.
  - Responses are requested with `Accept-Encoding: gzip` only, and a
    gzip body that inflates more than 1000-fold is refused.
  - A few JSON inputs that jsonlite accepted are now errors: nesting
    deeper than 1000 levels, `\u0000` in a string, and lone UTF-16
    surrogates. The IMF API sends none of them.
- [`set_imf_proxy()`](https://pedrobtz.github.io/imf.data/dev/reference/set_imf_proxy.md)
  now checks the whole proxy URL when it is set, rather than at the
  first request: a host is required, a port must be a whole number from
  1 to 65535 (in `url` or in `port`), and credentials in `url` must be
  percent-encoded
  ([\#35](https://github.com/pedrobtz/imf.data/issues/35),
  [\#38](https://github.com/pedrobtz/imf.data/issues/38)).
- Identifiers that go into the request path (`dataflow`, `agency_id`,
  `resource_id`, `version`, `key`, `component_id`, `provider_id`,
  `metadataset_id`) may contain only letters, digits and
  `_ @ $ . + * ~ , -`; anything else, such as `/`, `?` or `..`, is an
  error rather than a different request
  ([\#48](https://github.com/pedrobtz/imf.data/issues/48)).

### Minor improvements and bug fixes

- A response cut off mid-headers or mid-body is retried, as it was under
  httr2 ([\#37](https://github.com/pedrobtz/imf.data/issues/37)).
- [`set_imf_proxy()`](https://pedrobtz.github.io/imf.data/dev/reference/set_imf_proxy.md)
  percent-encodes the username and password, so credentials containing
  `@`, `:`, `/` or `%` reach the proxy intact
  ([\#32](https://github.com/pedrobtz/imf.data/issues/32)). The summary
  it returns never shows credentials embedded in `url`
  ([\#36](https://github.com/pedrobtz/imf.data/issues/36)), and reports
  the port the proxy is reached on.
- Each call opens its own connection and closes it when done, so no idle
  connection is left open between calls
  ([\#46](https://github.com/pedrobtz/imf.data/issues/46)).
- A JSON request answered without a content type now says
  `content type <none>`.
- The package no longer relies on jsonlite without declaring it
  ([\#32](https://github.com/pedrobtz/imf.data/issues/32)).

## imf.data 0.2.0

CRAN release: 2026-07-06

- This release migrates `imf.data` to the new IMF SDMX 3.0 API. This is
  a breaking change from the API used by version 0.1.x.

## imf.data 0.1.7

CRAN release: 2024-09-14

- [\#11](https://github.com/pedrobtz/imf.data/issues/11) fix issue with
  handling Series with empty/NULL data for some dimensions.

## imf.data 0.1.6

CRAN release: 2024-07-16

- [\#9](https://github.com/pedrobtz/imf.data/issues/9) fix issue with
  handling Series with multiple value (Obs + other indicators).

## imf.data 0.1.5

CRAN release: 2024-03-06

- [\#5](https://github.com/pedrobtz/imf.data/issues/5) fix/change
  behavior of ‘template_get’ to evaluate function arguments within the
  calling environment.

## imf.data 0.1.4

CRAN release: 2024-01-25

- set ‘curl’ timeout to 5 minutes.

## imf.data 0.1.3

CRAN release: 2023-11-28

- improve error handling, when service responds with html message.

## imf.data 0.1.2

CRAN release: 2023-11-23

- [\#2](https://github.com/pedrobtz/imf.data/issues/2) fix bug while
  extracting the dimensions for database, when a dimension has a single
  value.

## imf.data 0.1.1

CRAN release: 2023-11-14

- make methods fail gracefully with an informative message if the
  resource is not available.

## imf.data 0.1.0

CRAN release: 2023-11-07

- Initial GitHub version.
