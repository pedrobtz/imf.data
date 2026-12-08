## Submission

This is an update, 0.2.0 to 0.3.0. The package's HTTP client changes from
httr2 to zuhttp, and JSON is parsed with zujson; both are on CRAN. Results
are unchanged; NEWS.md lists the behaviour changes at the edges (proxy
support, retries, error messages).

## R CMD check results

0 errors | 0 warnings | 0 notes

`R CMD check --as-cran` on GitHub Actions:

* Ubuntu (latest), R release and R oldrel-1
* R-devel in R-hub's `ubuntu-gcc16`, `ubuntu-clang` and `clang23` containers
* macOS (latest), R release
* Windows (latest), R release and R-devel

## Internet access

The tests make no network requests. HTTP tests replay recorded responses
committed under `tests/fixtures/`, through a mock transport, and any request
without a recorded response is an error. Recording is switched off whenever
`_R_CHECK_PACKAGE_NAME_` is set or `_R_CHECK_CRAN_INCOMING_` is true. A
separate scheduled GitHub Actions workflow calls the live IMF API.

## Reverse dependencies

There are no reverse dependencies on CRAN.
