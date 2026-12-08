# Configure an HTTP proxy

Configure a proxy for all subsequent IMF API requests in the current R
session. Credentials are kept in package-private session state, sent to
the proxy by the HTTP client, and omitted from returned configuration
summaries.

## Usage

``` r
set_imf_proxy(
  url,
  port = NULL,
  username = NULL,
  password = NULL,
  auth = proxy_auth_methods
)

clear_imf_proxy()
```

## Arguments

- url:

  Proxy URL: an `http://` URL or a bare `host` or `host:port`.

- port:

  Optional proxy port, used when `url` does not give one.

- username, password:

  Optional proxy credentials. Supply both or neither.

- auth:

  Proxy authentication method. Only `"basic"` is supported; the other
  methods accepted before imf.data 0.3.0 raise an error.

## Value

A redacted summary of the previous proxy configuration, invisibly.

## Details

Standard proxy environment variables such as `HTTPS_PROXY`,
`HTTP_PROXY`, and `NO_PROXY` continue to work when no package-specific
proxy is set.

Requests go through [zuhttp](https://cran.r-project.org/package=zuhttp),
which supports `http://` proxies with Basic authentication. HTTPS
requests reach the API through the proxy's `CONNECT` tunnel.

## macOS

On macOS, HTTPS through a proxy needs macOS 14 or later and a zuhttp
built against the macOS 14 SDK or newer. CRAN's macOS binaries of zuhttp
for Intel Macs, and for every Mac on R-oldrel, are built against an
older SDK and refuse every request through a proxy, whatever the macOS
version ([zuhttp#365](https://github.com/pedrobtz/zuhttp/issues/365)).
Installing zuhttp from source with a current Xcode avoids it. Without a
proxy, and on Windows and Linux, this does not apply.

## Examples

``` r
# Not run: requires a reachable proxy server. The example points at a
# placeholder host, so executing it would route a real request through a
# non-existent proxy and fail.
if (FALSE) { # \dontrun{
set_imf_proxy(
  "http://proxy.example.com",
  port = 8080,
  username = "proxy_user",
  password = "proxy_password"
)

list_datasets("IMF.STA")
clear_imf_proxy()
} # }
```
