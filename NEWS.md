# imf.data (development version)

## Breaking changes

* HTTP requests now go through [zuhttp](https://cran.r-project.org/package=zuhttp),
  a minimal client on the system's own TLS stack, instead of httr2 (#32).
  Results are unchanged; what differs is around the edges:
  * `set_imf_proxy()` supports `http://` proxies with Basic authentication
    only. `auth = "digest"`, `"digest_ie"`, `"gssnegotiate"`, `"ntlm"` and
    `"any"` now raise an error, as do `https://` and `socks5://` proxy URLs.
    On macOS, HTTPS through a proxy currently fails with CRAN's zuhttp
    binaries for Intel Macs and for every Mac on R-oldrel; installing zuhttp
    from source avoids it (see `?set_imf_proxy`,
    [zuhttp#365](https://github.com/pedrobtz/zuhttp/issues/365)).
  * An HTTP error from the API is now a plain error carrying the API's
    message, not an `httr2_http_<status>` condition. Network failures raise
    zuhttp's classed conditions (`zu_error`).
  * The 60-second timeout is now per attempt, with 200 seconds for the whole
    call across its three attempts.

## Minor improvements

* `set_imf_proxy()` percent-encodes the username and password, so
  credentials containing `@`, `:`, `/` or `%` reach the proxy intact, and the
  summary it returns no longer shows credentials embedded in `url` (#32).
* JSON is parsed with zujson, which gives the same nested lists as jsonlite
  did; the package no longer relies on jsonlite without declaring it (#32).

# imf.data 0.2.0

* This release migrates `imf.data` to the new IMF SDMX 3.0 API. This is a
  breaking change from the API used by version 0.1.x.

# imf.data 0.1.7

* [#11](https://github.com/pedrobtz/imf.data/issues/11) fix issue with handling Series with empty/NULL data for some dimensions.

# imf.data 0.1.6

* [#9](https://github.com/pedrobtz/imf.data/issues/9) fix issue with handling Series with multiple value (Obs + other indicators).

# imf.data 0.1.5

* [#5](https://github.com/pedrobtz/imf.data/issues/5) fix/change behavior of 'template_get' to evaluate function arguments within the calling environment.

# imf.data 0.1.4

* set 'curl' timeout to 5 minutes.

# imf.data 0.1.3

* improve error handling, when service responds with html message.

# imf.data 0.1.2

* [#2](https://github.com/pedrobtz/imf.data/issues/2) fix bug while extracting the dimensions for database, when a dimension has a single value. 

# imf.data 0.1.1

* make methods fail gracefully with an informative message if the resource is not available.

# imf.data 0.1.0

* Initial GitHub version.
