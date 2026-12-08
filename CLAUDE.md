# CLAUDE.md

<!-- markdownlint-disable-next-line MD013 -->
This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Shared conventions

<!-- r-skills: shared-rules -->

The portfolio's shared rules (`workflow`, `r-package`, `ci`, `native-code`,
`correctness`, `assurance`) come from the
[r-skills](https://github.com/pedrobtz/r-skills) plugin's `rules/`, loaded at
session start because of the marker above. Never copy them here. Where this
file and a shared rule disagree, this file wins for this package. Cloud
sessions do not load the plugin and run without them.

This package predates those files and departs from them in a few places.
Each departure is stated as one below, in the section it belongs to.

## What this is

An R client for the IMF SDMX 3.0 REST API at
`https://api.imf.org/external/sdmx/3.0`. It has two layers: a raw layer
(`sdmx_structure()`, `sdmx_data()`, `sdmx_availability()`,
`sdmx_metadata()`) that returns the API response as a nested list (JSON) or
text (XML), and a tidy layer (`list_datasets()`, `list_dimensions()`,
`list_dimension_values()`, `get_data()`) that returns tibbles.
`set_imf_proxy()` and `clear_imf_proxy()` configure an HTTP proxy for the
session. Every call goes to the API; nothing is cached between calls.

Deviation from the zero-dependency rule: runtime dependencies are `tibble`,
`zuhttp` (>= 0.1.1, HTTP) and `zujson` (>= 0.1.1, JSON). `zujson` is called
directly rather than through `zuhttp::zu_resp_json()`, so a session-wide
`zu_set_json_backend()` cannot change what the package returns; it parses
exactly as `jsonlite::fromJSON(simplifyVector = FALSE)` did under httr2, and a
test checks that on every cassette.

There is no design or roadmap document and no `.agents/` directory. The
exported docs, the two vignettes (`getting-started`, `migration`) and the
tests are the contract.

## Current state

0.3.0 was submitted to CRAN on 2026-12-08 (tag `0.3.0` on 29fe21a); 0.2.0,
published 2026-07-06, is the version on CRAN until it is accepted. `main` is
the development version, `0.3.0.9000`. Version 0.3.0 replaced httr2 with
zuhttp. Version 0.2.0
replaced the decommissioned IMF JSON API used by 0.1.x with SDMX 3.0, a
breaking change; `vignettes/migration.Rmd` maps the old functions to the new
ones.

Gaps from the shared rules, as of 2026-12-08:

- No `.agents/assurance.md`.
- Errors are plain `stop(..., call. = FALSE)` and warnings plain `warning()`,
  with no condition classes. Tests pin the wording with snapshots instead of
  asserting on classes.

## Versions and dependents

The current version's parent issue is
[#21](https://github.com/pedrobtz/imf.data/issues/21), `v0.3.0`: httr2
replaced by zuhttp (#32) and CI moved to r-actions (#23). The
`cran-release` reminder is
[#20](https://github.com/pedrobtz/imf.data/issues/20). Sibling packages that
depend on this one: none.

## Commands

The shared commands apply. Specific to this package:

```sh
Rscript -e 'lintr::lint_package()'               # as lint.yaml runs it
VCR_RECORD=all Rscript -e 'devtools::test()'     # re-record every cassette
```

Any lint fails `lint.yaml`. Re-recording calls the live API.

`VCR_RECORD` accepts `none` (the default), `once`, `new_episodes` or `all`.
The name is kept from when vcr did the recording; `helper-cassette.R` does it
now. Recording needs network access to the IMF API; review the cassette diff
before committing it.

## Architecture

Two R files, collated in a fixed order (`Collate:` in `DESCRIPTION`):
`R/sdmx_api.R` first, then `R/imf_api.R`.

- **`R/sdmx_api.R`, the raw layer.** Argument validators
  (`validate_scalar_character()`, `validate_path_part()` for every
  identifier that goes into the URL path, `validate_choice()`,
  `validate_period()`, `validate_rfc3339()`, `validate_filters()` and the
  proxy validators), the
  request builder `sdmx_request()` (URL and `Accept` header), the client
  `sdmx_client()` and `sdmx_perform()`. `sdmx_client()` is built per
  attempt: an `imf.data/<version>` user agent, 60 seconds per attempt,
  three attempts (`zu_retry()`, which retries 408, 429 and 5xx statuses and
  connection, DNS, timeout and closed-connection errors), `check = FALSE`,
  `max_body = Inf` (zuhttp's default is 16 MiB), `pool = NULL` (no
  connection outlives the call) and the proxy from `proxy_url()`.
  `sdmx_send()` is the one place a request is performed. It also retries
  what zuhttp does not, a response cut off mid-headers or mid-body
  (`sdmx_transient_errors`), within what is left of the call's 200 seconds,
  sleeping through `sdmx_sleep()` so tests can replace it. It turns a status
  of 400 or more into an error with the status and the API's message, cut at
  `sdmx_error_chars`.
  `sdmx_perform()` returns `NULL` for HTTP 204 and refuses a JSON request
  whose response is not `application/json` or `application/*+json`.
- **Proxy.** zuhttp takes one proxy URL. `parse_proxy_url()` splits and
  checks `url` once, when it is set (host required, port 1 to 65535,
  credentials percent-encoded); `format_proxy_url()` rebuilds it.
  `proxy_url()` builds the URL zuhttp gets from the `set_imf_proxy()`
  arguments: `username` and `password` percent-encoded into the userinfo,
  replacing any in `url`, and `port` appended only when the URL has none.
  zuhttp supports
  `http://` proxies with Basic authentication only, so the other `auth`
  methods and schemes are refused when set. CRAN's macOS binaries of zuhttp
  built on the 11 SDK refuse HTTPS through any proxy
  ([zuhttp#365](https://github.com/pedrobtz/zuhttp/issues/365)).
- **`R/imf_api.R`, the tidy layer.** `resolve_dsd()` follows a dataflow to
  its data structure definition (two `sdmx_structure()` calls, with
  `references = "datastructure"` then `"children"`). `codelist_labels()`
  turns a codelist into `code`, `name`, `description`. `parse_data_message()`
  decodes an SDMX-JSON data message into rows; `decode_key()`,
  `zero_based_position()` and the attribute decoders map the message's
  zero-based indices onto dimension and attribute values. Malformed input
  goes through `malformed_response()`.
- **State.** `imf_data_state`, an environment in `R/sdmx_api.R`, holds the
  proxy configuration, and in tests the transport `sdmx_client()` uses
  (`imf_data_state$transport`, `NULL` meaning the network). Credentials stay there; the
  functions return only `proxy_summary()`, which redacts them.

## Invariants that are easy to break

- **No network during checks.** Tests replay the vcr-format YAML cassettes
  in `tests/fixtures/` through a zuhttp mock transport
  (`tests/testthat/helper-cassette.R`). `cassette_record_mode()` returns
  `"none"` whenever `_R_CHECK_PACKAGE_NAME_` is set or
  `_R_CHECK_CRAN_INCOMING_` is true, whatever `VCR_RECORD` says.
  `test-cassette.R` asserts that guard, each record mode (against a stand-in
  for the network passed as `cassette_handler(live = )`), and that an
  unmatched request fails with `imf_data_cassette_unhandled`.
  `cran-comments.md` promises CRAN this.
- **Cassettes are matched on method and URI only.** The URI is compared
  canonically (`cassette_key()`): percent-decoded, so vcr's `/%2B/%2A` and
  zuhttp's `/+/*` match, but with a literal `+` in a query read as a space,
  and parameters in order. A change to the query string a function builds
  (parameter names, order, the `c[DIM]` filter syntax, `ge:`/`le:` period
  bounds) breaks replay until the cassette is re-recorded.
- **Proxy credentials never leave the package.** `set_imf_proxy()` and
  `clear_imf_proxy()` return the redacted summary, which also drops
  credentials embedded in `url`. Recording stores no request headers, and
  drops volatile response headers and the encoding headers of a body stored
  decoded.
- **SDMX-JSON indices are zero-based.** Series keys such as `"0:1"` and
  observation keys index into the structure's `values` lists, and
  `zero_based_position()` adds one and rejects anything that is not a
  non-negative whole number below `.Machine$integer.max`.
- **Empty results are a warning and a typed empty tibble, not an error.**
  `get_data()` warns on HTTP 204 and on zero matched observations, and
  returns a tibble with the expected column types.
- **`first_n_obs` and `last_n_obs` exclude each other**, and periods must be
  one of the SDMX forms `validate_period()` accepts (year, month, date,
  reporting period, RFC 3339).

## Testing

- `tests/testthat/test-sdmx-api.R` covers the raw layer,
  `tests/testthat/test-imf-api.R` the tidy layer and
  `tests/testthat/test-cassette.R` the cassette helper. Each HTTP test wraps its
  calls in `use_cassette("<name>", ...)` from `helper-cassette.R`, with the
  cassette at `tests/fixtures/<name>.yml`. vcr cannot intercept zuhttp; the
  helper reads vcr's format, including `raw_gzip` bodies.
- `with_mock_api()` and `capture_request()` (same helper file) answer
  requests from a function, for error, retry and content-type paths and for
  asserting the request and client policy the transport receives.
  `local_imf_proxy()` clears the proxy for one test and restores it after.
- `helper-proxy.R` starts a scripted HTTP proxy in a separate R process; a
  test asserts the `CONNECT` line and the decoded Basic credentials it
  receives. It is skipped on CRAN and on macOS (zuhttp#365).
- `tests/testthat/helper-fixtures.R` provides `fixture_data_response()`, a
  hand-built SDMX-JSON data message (two series, one empty variant) for
  testing the parser without a cassette.
- Validation errors are checked with `expect_snapshot(error = TRUE, ...)`,
  snapshots in `tests/testthat/_snaps/`. This is a deviation from asserting
  on condition classes, because the package raises none.
- The live API is exercised only by `live-api-smoke.yaml`, never by the
  test suite.

## Continuous integration

- `R-CMD-check.yaml`: calls r-actions `r-cmd-check.yml@v1`, `profile: auto`
  (quick on pull requests, full weekly on Saturday 05:17 UTC, on dispatch
  and under `full-ci`), with the shared runners plus Windows R-devel.
- `coverage.yaml`: r-actions `coverage.yml`, pinned by commit (it holds a
  write token), Saturday 05:47 UTC, with `fail-under: 95` (97.8% at
  0.3.0).
- `cran-checks.yaml`: r-actions `cran-checks.yml` and `cran-accepted.yml`,
  daily.
- `cran-release.yaml`: r-actions `cran-release.yml`, pinned by commit, on a
  push that changes `CRAN-SUBMISSION` (`just cran-submitted`). It tags the
  submitted commit with the bare version, creates the GitHub release and
  opens the `post-release-<version>` bump pull request.
- `lint.yaml`: `lintr::lint_package()` with `LINTR_ERROR_ON_LINT=true`, so
  any lint fails. `.lintr` allows lines up to 120 characters, CamelCase or
  snake_case names, and drops `return_linter`; `R/imf_api.R` turns off
  `object_usage_linter` for the whole file.
- `live-api-smoke.yaml`: weekly (Saturday 05:32 UTC) and on dispatch, fetches
  the last two US CPI observations from the live API and checks their shape.
  It is the only place the real API is called.
- `pkgdown.yaml`: the r-lib template, deploying to `gh-pages` with
  `clean: false`. `_pkgdown.yml` uses `development: mode: auto`.
