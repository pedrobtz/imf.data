# Record and replay of HTTP interactions for the test suite.
#
# Cassettes are the vcr YAML files in tests/fixtures/. vcr cannot intercept
# zuhttp, so use_cassette() puts a zuhttp mock transport in
# imf_data_state$transport for the duration of `code`; every request the
# package makes then goes to cassette_handler() instead of the network.
#
# Requests match on method and URI, as vcr matched them. The URI is compared
# in a canonical form (see cassette_key()), because vcr wrote some paths
# percent-encoded ("/%2B/%2A") and zuhttp sends them as they are ("/+/*").

if_null <- function(x, y) if (is.null(x)) y else x

cassette_dir <- function() testthat::test_path("..", "fixtures")

cassette_path <- function(name, dir = cassette_dir()) {
  file.path(dir, paste0(name, ".yml"))
}

# Percent-decodes `x`. In a query, a literal "+" is a space, as servers read
# form-encoded queries; so a query that sends "+" where the cassette has
# "%2B" does not match, and the change is caught rather than replayed.
cassette_decode <- function(x, plus_is_space) {
  if (plus_is_space) {
    x <- gsub("+", " ", x, fixed = TRUE)
  }
  utils::URLdecode(x)
}

# Method, decoded scheme, host and path, then each query parameter in order
# as a decoded name and value. Separators are control characters, so a
# decoded "&" or "=" inside a value cannot forge another parameter.
cassette_key <- function(method, uri) {
  split <- regexpr("?", uri, fixed = TRUE)
  path <- if (split > 0L) substr(uri, 1L, split - 1L) else uri
  query <- if (split > 0L) substr(uri, split + 1L, nchar(uri)) else ""
  pairs <- if (nzchar(query)) {
    strsplit(query, "&", fixed = TRUE)[[1L]]
  } else {
    character()
  }
  pairs <- vapply(
    pairs,
    function(pair) {
      eq <- regexpr("=", pair, fixed = TRUE)
      name <- if (eq > 0L) substr(pair, 1L, eq - 1L) else pair
      value <- if (eq > 0L) substr(pair, eq + 1L, nchar(pair)) else ""
      paste0(
        cassette_decode(name, TRUE),
        "\x1e",
        cassette_decode(value, TRUE)
      )
    },
    character(1),
    USE.NAMES = FALSE
  )
  paste(
    c(toupper(method), cassette_decode(path, FALSE), pairs),
    collapse = "\x1f"
  )
}

cassette_read <- function(path) {
  if (!file.exists(path)) {
    return(list())
  }
  if_null(yaml::read_yaml(path)$http_interactions, list())
}

# Response headers dropped on record and on replay. The body is stored
# decoded, so the encoding and length headers would describe other bytes.
cassette_drop_headers <- c(
  "content-encoding",
  "content-length",
  "transfer-encoding",
  "date",
  "request-context",
  "set-cookie",
  "x-correlation-id",
  "x-envoy-upstream-service-time"
)

base64_decode <- function(x) {
  alphabet <- c(LETTERS, letters, 0:9, "+", "/")
  chars <- strsplit(gsub("[^A-Za-z0-9+/]", "", x), "")[[1L]]
  values <- match(chars, alphabet) - 1L
  bits <- as.vector(vapply(
    values,
    function(v) as.integer(intToBits(v))[6:1],
    integer(6)
  ))
  bits <- bits[seq_len(length(bits) %/% 8L * 8L)]
  if (!length(bits)) {
    return(raw())
  }
  packBits(as.integer(matrix(bits, 8L)[8:1, , drop = FALSE]), "raw")
}

# vcr stored a body as `string`, or as `raw_gzip`: base64 of the
# zlib-compressed bytes.
cassette_body <- function(body) {
  if (!is.null(body$raw_gzip)) {
    bytes <- memDecompress(base64_decode(body$raw_gzip), type = "gzip")
    return(rawToChar(bytes))
  }
  if_null(body$string, "")
}

cassette_response <- function(interaction) {
  headers <- if_null(interaction$response$headers, list())
  headers <- headers[!tolower(names(headers)) %in% cassette_drop_headers]
  zuhttp::zu_response(
    status = as.integer(interaction$response$status),
    headers = vapply(headers, as.character, character(1)),
    body = cassette_body(interaction$response$body)
  )
}

cassette_record <- function(req) {
  # The same request, performed on the network by a plain client. Retries
  # are the package client's business: it calls this handler once per
  # attempt.
  live <- zuhttp::zu_request(req$method, req$url)
  live <- do.call(zuhttp::zu_headers, c(list(live), as.list(req$headers)))
  resp <- zuhttp::zu_perform(
    live,
    client = zuhttp::zu_client(
      timeout = req$resolved$timeout,
      user_agent = req$resolved$user_agent,
      max_body = Inf,
      check = FALSE
    )
  )
  headers <- zuhttp::zu_resp_headers(resp)
  headers <- headers[!tolower(names(headers)) %in% cassette_drop_headers]
  names(headers) <- tolower(names(headers))
  list(
    interaction = list(
      request = list(method = toupper(req$method), uri = req$url),
      response = list(
        status = zuhttp::zu_resp_status(resp),
        headers = as.list(headers),
        body = list(string = zuhttp::zu_resp_text(resp))
      ),
      recorded_at = format(Sys.time(), "%Y-%m-%d %H:%M:%S")
    ),
    response = resp
  )
}

cassette_unhandled <- function(req, path) {
  structure(
    class = c("imf_data_cassette_unhandled", "error", "condition"),
    list(
      message = sprintf(
        "No interaction in cassette '%s' matches %s %s.",
        basename(path),
        toupper(req$method),
        req$url
      ),
      call = NULL
    )
  )
}

# The mock transport's handler. `record` is one of the VCR_RECORD modes:
# "none" replays and fails on a miss; "once" records only when the cassette
# file does not exist yet; "new_episodes" replays hits and records misses;
# "all" records every request, replacing the cassette. `live` performs a
# request on the network and returns list(interaction, response); tests of
# the record modes pass a stand-in.
cassette_handler <- function(path, record, live = cassette_record) {
  existed <- file.exists(path)
  # The tape grows as requests are recorded, so it lives in an environment
  # the handler updates.
  state <- new.env(parent = emptyenv())
  state$tape <- if (record == "all") list() else cassette_read(path)
  state$keys <- vapply(
    state$tape,
    function(i) cassette_key(i$request$method, i$request$uri),
    character(1)
  )
  can_record <- record %in%
    c("all", "new_episodes") ||
    (record == "once" && !existed)

  function(req) {
    key <- cassette_key(req$method, req$url)
    hit <- match(key, state$keys)
    # "all" goes to the network every time, so a retry replaces the failed
    # attempt's entry instead of replaying it.
    if (!is.na(hit) && record != "all") {
      return(cassette_response(state$tape[[hit]]))
    }
    if (!can_record) {
      stop(cassette_unhandled(req, path))
    }
    recorded <- live(req)
    at <- if (is.na(hit)) length(state$tape) + 1L else hit
    state$tape[[at]] <- recorded$interaction
    state$keys[[at]] <- key
    yaml::write_yaml(
      list(http_interactions = state$tape, recorded_with = "imf.data cassette"),
      path
    )
    recorded$response
  }
}

# Maintainers may set VCR_RECORD=all when running devtools::test() to refresh
# cassettes. Package checks always replay only: "none" whenever R CMD check is
# running, whatever VCR_RECORD says.
cassette_record_modes <- c("none", "once", "new_episodes", "all")

cassette_record_mode <- function() {
  running_package_check <- nzchar(Sys.getenv("_R_CHECK_PACKAGE_NAME_")) ||
    identical(tolower(Sys.getenv("_R_CHECK_CRAN_INCOMING_")), "true")
  if (running_package_check) {
    return("none")
  }
  mode <- Sys.getenv("VCR_RECORD", unset = "none")
  if (!mode %in% cassette_record_modes) {
    stop(
      "`VCR_RECORD` must be one of: none, once, new_episodes, or all.",
      call. = FALSE
    )
  }
  mode
}

# Runs `code` with every package request answered from cassette `name`.
use_cassette <- function(
  name,
  code,
  record = cassette_record_mode(),
  dir = cassette_dir()
) {
  testthat::skip_if_not_installed("yaml")
  previous <- imf_data_state$transport
  on.exit(imf_data_state$transport <- previous, add = TRUE)
  imf_data_state$transport <- zuhttp::zu_mock_transport(
    cassette_handler(cassette_path(name, dir), record)
  )
  force(code)
}

# Runs `code` with every package request answered by `handler`, a function
# of the zuhttp request as the transport receives it.
with_mock_api <- function(handler, code) {
  previous <- imf_data_state$transport
  on.exit(imf_data_state$transport <- previous, add = TRUE)
  imf_data_state$transport <- zuhttp::zu_mock_transport(handler)
  force(code)
}

# Performs `code` against a transport that records the request it receives
# and answers 200 with an empty JSON object; returns that request.
capture_request <- function(code) {
  seen <- NULL
  with_mock_api(
    function(req) {
      seen <<- req
      zuhttp::zu_response(
        200L,
        headers = c("Content-Type" = "application/json"),
        body = "{}"
      )
    },
    code
  )
  seen
}

# Clears the package proxy for the calling test and restores whatever was set
# before when the test ends.
local_imf_proxy <- function(env = parent.frame()) {
  previous <- imf_data_state$proxy
  imf_data_state$proxy <- NULL
  withr::defer(imf_data_state$proxy <- previous, envir = env)
  invisible(previous)
}

# Stand-ins for testing the record modes without a network: fake_live()
# answers each request with a body that counts the calls, and returns
# list(live, calls) for cassette_handler(live = ).
fake_live <- function() {
  state <- new.env(parent = emptyenv())
  state$calls <- 0L
  live <- function(req) {
    state$calls <- state$calls + 1L
    body <- sprintf('{"live":%d}', state$calls)
    list(
      interaction = list(
        request = list(method = toupper(req$method), uri = req$url),
        response = list(
          status = 200L,
          headers = list(`content-type` = "application/json"),
          body = list(string = body)
        )
      ),
      response = zuhttp::zu_response(
        200L,
        headers = c("Content-Type" = "application/json"),
        body = body
      )
    )
  }
  list(live = live, calls = function() state$calls)
}

write_tape <- function(path, uris, body = '{"tape":true}') {
  yaml::write_yaml(
    list(
      http_interactions = lapply(uris, function(uri) {
        list(
          request = list(method = "GET", uri = uri),
          response = list(
            status = 200L,
            headers = list(`content-type` = "application/json"),
            body = list(string = body)
          )
        )
      })
    ),
    path
  )
}

fetch <- function(handler, uri) {
  req <- zuhttp::zu_request("GET", uri)
  zuhttp::zu_resp_text(handler(req))
}

tape_uris <- function(path) {
  vapply(cassette_read(path), function(i) i$request$uri, character(1))
}
