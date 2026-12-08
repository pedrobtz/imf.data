test_that("sdmx_request configures JSON requests", {
  req <- sdmx_request("structure/dataflow/IMF.STA/*/+")

  expect_s3_class(req, "zu_request")
  expect_identical(
    req$url,
    "https://api.imf.org/external/sdmx/3.0/structure/dataflow/IMF.STA/*/+"
  )
  expect_identical(req$headers[["Accept"]], "application/json")
})

test_that("sdmx_request configures XML requests", {
  req <- sdmx_request("structure/dataflow/IMF.STA/*/+", format = "xml")

  expect_identical(req$headers[["Accept"]], "application/xml")
})

test_that("requests reach the transport with the client policy", {
  local_imf_proxy()
  seen <- capture_request(
    sdmx_structure("dataflow", agency_id = "IMF.STA", resource_id = "CPI")
  )
  policy <- seen$resolved

  expect_identical(
    seen$url,
    "https://api.imf.org/external/sdmx/3.0/structure/dataflow/IMF.STA/CPI/+"
  )
  expect_identical(seen$headers[["Accept"]], "application/json")
  expect_identical(
    policy$user_agent,
    sprintf(
      "imf.data/%s (https://github.com/pedrobtz/imf.data)",
      utils::packageVersion("imf.data")
    )
  )
  # What is left of the 200 seconds when the first attempt starts.
  expect_gt(policy$timeout, 199)
  expect_lte(policy$timeout, 200)
  expect_identical(policy$retry$attempts, 3L)
  expect_identical(policy$retry$attempt_timeout, 60)
  expect_identical(policy$max_body, Inf)
  expect_false(policy$check)
  expect_null(policy$proxy)
  expect_null(seen$pool)
})

test_that("proxy configuration is applied to every request", {
  local_imf_proxy()

  previous <- set_imf_proxy(
    "http://proxy.example.com",
    port = 8080,
    username = "proxy-user",
    password = "proxy-password"
  )
  seen <- capture_request(sdmx_structure("dataflow"))

  expect_null(previous)
  expect_identical(
    seen$resolved$proxy,
    "http://proxy-user:proxy-password@proxy.example.com:8080"
  )
  expect_null(getOption("imf.data.proxy"))

  configured <- clear_imf_proxy()
  expect_identical(configured$url, "http://proxy.example.com")
  expect_identical(configured$port, 8080L)
  expect_identical(configured$authenticated, TRUE)
  expect_identical(configured$auth, "basic")
  expect_identical(
    intersect(names(configured), c("username", "password")),
    character()
  )
  expect_null(capture_request(sdmx_structure("dataflow"))$resolved$proxy)
})

test_that("proxy credentials are percent-encoded byte for byte", {
  local_imf_proxy()
  username <- "us@er:name"
  password <- "p/a%s s:wé#?"

  set_imf_proxy(
    "proxy.example.com:3128",
    username = username,
    password = password
  )
  proxy <- capture_request(sdmx_structure("dataflow"))$resolved$proxy

  # The oracle is RFC 3986 decoding: the userinfo decodes back to the
  # credentials' UTF-8 bytes, and holds no character that ends it early.
  userinfo <- sub("^http://([^@]*)@proxy\\.example\\.com:3128$", "\\1", proxy)
  parts <- strsplit(userinfo, ":", fixed = TRUE)[[1L]]
  expect_length(parts, 2L)
  expect_false(grepl("[@/?#]", userinfo))
  expect_identical(utils::URLdecode(parts[[1L]]), username)
  expect_identical(
    charToRaw(utils::URLdecode(parts[[2L]])),
    charToRaw(enc2utf8(password))
  )
})

test_that("a port in the proxy URL wins over `port`", {
  local_imf_proxy()

  set_imf_proxy("http://proxy.example.com:3128", port = 8080)
  expect_identical(
    capture_request(sdmx_structure("dataflow"))$resolved$proxy,
    "http://proxy.example.com:3128"
  )
  expect_identical(clear_imf_proxy()$port, 3128L)
})

test_that("`port` applies when the proxy URL has none (#35)", {
  local_imf_proxy()
  proxy_for <- function(url, port = 8080) {
    set_imf_proxy(url, port = port)
    capture_request(sdmx_structure("dataflow"))$resolved$proxy
  }

  expect_identical(proxy_for("http://[::1]"), "http://[::1]:8080")
  expect_identical(
    proxy_for("proxy.example.com"),
    "http://proxy.example.com:8080"
  )
  expect_identical(
    proxy_for("http://proxy.example.com:"),
    "http://proxy.example.com:8080"
  )
  expect_identical(
    proxy_for("proxy.example.com", port = NULL),
    "http://proxy.example.com"
  )
})

test_that("malformed proxy URLs are refused when set (#35)", {
  local_imf_proxy()
  malformed <- c(
    "proxy:abc",
    "http://proxy:99999",
    "http://proxy:0",
    "proxy:3128:99",
    " proxy:3128",
    "http://::1",
    "http://:3128",
    "http://",
    "http://user@",
    "http://u:p%zz@proxy",
    "http://user:p@ss@proxy",
    "https://proxy.example.com",
    "socks5://proxy.example.com"
  )
  for (url in malformed) {
    expect_error(set_imf_proxy(url), label = url)
  }
  expect_null(imf_data_state$proxy)

  expect_snapshot(error = TRUE, set_imf_proxy("https://proxy.example.com"))
  expect_snapshot(error = TRUE, set_imf_proxy("proxy:abc"))
  expect_snapshot(error = TRUE, set_imf_proxy("http://proxy:65536"))
  expect_snapshot(error = TRUE, set_imf_proxy("http://u:p%zz@proxy"))
  expect_no_error(set_imf_proxy("http://proxy:65535"))
  expect_no_error(set_imf_proxy("http://proxy:1"))
})

test_that("credentials in the proxy URL stay out of the summary (#36)", {
  local_imf_proxy()

  set_imf_proxy("http://user:se%2Fcret@proxy.example.com:3128/")
  configured <- clear_imf_proxy()

  expect_identical(configured$url, "http://proxy.example.com:3128/")
  expect_true(configured$authenticated)
  expect_false(grepl("cret", paste(unlist(configured), collapse = " ")))

  # A raw "/", "?" or "#" would end the authority early and hide the "@":
  # refused, so it can never reach the summary.
  for (password in c("pa/ss", "pa?ss", "pa#ss")) {
    url <- sprintf("http://user:%s@proxy.example.com:3128", password)
    expect_error(set_imf_proxy(url), "percent-encoded", label = url)
  }
  expect_null(imf_data_state$proxy)
})

test_that("auth methods other than Basic are refused (#49)", {
  local_imf_proxy()

  for (auth in c(
    "digest",
    "digest_ie",
    "gssnegotiate",
    "ntlm",
    "any",
    "bearer"
  )) {
    expect_error(
      set_imf_proxy("http://proxy.example.com", auth = auth),
      sprintf("`auth` must be \"basic\"; \"%s\" is not supported", auth),
      fixed = TRUE
    )
  }
  expect_snapshot(
    error = TRUE,
    set_imf_proxy("http://proxy.example.com", auth = "ntlm")
  )
  expect_null(imf_data_state$proxy)
  expect_no_error(set_imf_proxy("http://proxy.example.com", auth = "basic"))
})

test_that("proxy ports are whole numbers from 1 to 65535 (#38)", {
  local_imf_proxy()

  expect_snapshot(
    error = TRUE,
    set_imf_proxy("http://proxy.example.com", port = 70000)
  )
  for (port in c(0, 65536, -1, 8080.5, NA)) {
    expect_error(
      set_imf_proxy("http://proxy.example.com", port = port),
      "`port` must be a whole number between 1 and 65535.",
      fixed = TRUE,
      label = format(port)
    )
  }
  for (port in c(1, 65535)) {
    expect_no_error(set_imf_proxy("http://proxy.example.com", port = port))
  }
})

test_that("proxy credentials come in pairs", {
  local_imf_proxy()

  expect_snapshot(
    error = TRUE,
    set_imf_proxy("http://proxy.example.com", username = "proxy-user")
  )
})

test_that("sdmx_data serializes filters and limits", {
  use_cassette("sdmx_data_filters", {
    result <- sdmx_data(
      "CPI",
      filters = list(
        COUNTRY = "USA",
        INDEX_TYPE = "CPI",
        COICOP_1999 = "_T",
        TYPE_OF_TRANSFORMATION = "IX",
        FREQUENCY = "M"
      ),
      start_period = "2026-M04",
      end_period = "2026-M05",
      last_n_obs = 2,
      include_history = TRUE
    )
  })

  series <- result$data$dataSets[[1L]]$series[[1L]]
  expect_length(series$observations, 2)
})

test_that("raw endpoint helpers return recorded responses", {
  use_cassette("sdmx_structure_codelist", {
    structure <- sdmx_structure(
      "codelist",
      agency_id = "IMF",
      resource_id = "CL_FREQ",
      version = "1.0+.0",
      detail = "full"
    )
  })
  expect_identical(structure$data$codelists[[1L]]$id, "CL_FREQ")

  use_cassette("sdmx_availability_cpi", {
    availability <- sdmx_availability(
      "CPI",
      key = "USA.CPI._T.IX.M",
      component_id = "FREQUENCY",
      mode = "available",
      references = "none"
    )
  })
  expect_length(availability$data$dataConstraints, 1)

  use_cassette("sdmx_metadata_finstats", {
    metadata <- sdmx_metadata(
      provider_id = "IMF",
      metadataset_id = "FINSTATS",
      version = "1.0.0",
      detail = "full"
    )
  })
  expect_length(metadata$data$metadataSets, 1)
})

test_that("SDMX period validation accepts standard reporting periods", {
  periods <- c(
    "2026",
    "2026-06",
    "2026-06-13",
    "2026-A1",
    "2026-S2",
    "2026-T3",
    "2026-Q4",
    "2026-M12",
    "2026-W53",
    "2026-D366",
    "2026-06-13T10:15:30+02:00"
  )

  for (period in periods) {
    expect_no_error(validate_period(period, "period"))
  }
})

test_that("request validation covers malformed scalar and filter inputs", {
  expect_no_error(validate_scalar_character(
    NULL,
    "optional",
    allow_null = TRUE
  ))
  expect_s3_class(add_query(sdmx_request("data"), list()), "zu_request")
  expect_snapshot(error = TRUE, sdmx_request(""))
  expect_snapshot(error = TRUE, sdmx_structure(agency_id = character()))
  expect_snapshot(
    error = TRUE,
    sdmx_data("CPI", filters = "COUNTRY=USA")
  )
  expect_snapshot(
    error = TRUE,
    sdmx_data("CPI", filters = list(COUNTRY = "USA", COUNTRY = "CAN"))
  )
  expect_snapshot(
    error = TRUE,
    sdmx_data("CPI", filters = list("BAD-NAME" = "USA"))
  )
  expect_snapshot(
    error = TRUE,
    sdmx_data("CPI", filters = list(COUNTRY = NA_character_))
  )
  expect_snapshot(error = TRUE, sdmx_data("CPI", include_history = NA))
})

test_that("sdmx_perform returns NULL for HTTP 204 (#42)", {
  result <- with_mock_api(
    function(req) zuhttp::zu_response(204L),
    sdmx_data("CPI")
  )

  expect_null(result)
})

test_that("sdmx_perform decodes JSON and returns XML unchanged", {
  use_cassette("sdmx_structure_cpi_json", {
    json <- sdmx_structure(
      "dataflow",
      agency_id = "IMF.STA",
      resource_id = "CPI"
    )
  })
  expect_identical(json$data$dataflows[[1L]]$id, "CPI")

  use_cassette("sdmx_structure_cpi_xml", {
    xml <- sdmx_structure(
      "dataflow",
      agency_id = "IMF.STA",
      resource_id = "CPI",
      detail = "referencestubs",
      format = "xml"
    )
  })
  expect_match(xml, "<message:Structure", fixed = TRUE)
})

test_that("HTTP errors carry the status and the API's message (#45)", {
  expect_identical(
    sdmx_error_body(zuhttp::zu_response(400L, body = " invalid\nrequest ")),
    "IMF API request failed (HTTP 400): invalid request"
  )
  expect_identical(
    sdmx_error_body(zuhttp::zu_response(503L, body = raw())),
    "IMF API request failed (HTTP 503)."
  )

  # The message is cut at `sdmx_error_chars` characters, not before.
  at_limit <- strrep("x", sdmx_error_chars)
  expect_identical(
    sdmx_error_body(zuhttp::zu_response(400L, body = at_limit)),
    paste0("IMF API request failed (HTTP 400): ", at_limit)
  )
  expect_identical(
    sdmx_error_body(zuhttp::zu_response(400L, body = paste0(at_limit, "y"))),
    paste0("IMF API request failed (HTTP 400): ", at_limit, "...")
  )
})

test_that("an HTTP error status stops with the API's message", {
  calls <- 0L
  condition <- with_mock_api(
    function(req) {
      calls <<- calls + 1L
      zuhttp::zu_response(404L, body = "No such dataflow\n")
    },
    tryCatch(sdmx_data("NOT_A_DATAFLOW"), error = identity)
  )

  expect_identical(
    conditionMessage(condition),
    "IMF API request failed (HTTP 404): No such dataflow"
  )
  expect_identical(calls, 1L)
})

test_that("statuses from 400 up are errors, below 400 are not", {
  reply <- function(status) {
    function(req) {
      zuhttp::zu_response(
        status,
        headers = c("Content-Type" = "application/json"),
        body = "{}"
      )
    }
  }

  expect_no_error(with_mock_api(reply(399L), sdmx_data("CPI")))
  for (status in c(400L, 401L)) {
    expect_error(
      with_mock_api(reply(status), sdmx_data("CPI")),
      sprintf("(HTTP %d)", status),
      fixed = TRUE
    )
  }
})

test_that("transient failures are retried three times in all", {
  calls <- 0L
  unavailable <- function(req) {
    calls <<- calls + 1L
    zuhttp::zu_response(503L, headers = c("Retry-After" = "0"), body = "")
  }
  condition <- with_mock_api(
    unavailable,
    tryCatch(sdmx_data("CPI"), error = identity)
  )
  expect_identical(calls, 3L)
  expect_identical(
    conditionMessage(condition),
    "IMF API request failed (HTTP 503)."
  )

  calls <- 0L
  recovers <- function(req) {
    calls <<- calls + 1L
    if (calls == 1L) {
      return(zuhttp::zu_response(
        503L,
        headers = c("Retry-After" = "0"),
        body = ""
      ))
    }
    zuhttp::zu_response(
      200L,
      headers = c("Content-Type" = "application/json"),
      body = '{"data":{}}'
    )
  }
  result <- with_mock_api(recovers, sdmx_data("CPI"))
  expect_identical(calls, 2L)
  expect_identical(result, list(data = structure(list(), names = character())))
})

test_that("a dropped connection is retried like a 5xx (#37)", {
  local_mocked_bindings(sdmx_sleep = function(seconds) NULL)
  dropped <- function(class) {
    structure(
      class = c(class, "zu_error", "error", "condition"),
      list(message = "connection dropped", call = NULL)
    )
  }

  for (class in sdmx_transient_errors) {
    calls <- 0L
    recovers <- function(req) {
      calls <<- calls + 1L
      if (calls == 1L) {
        stop(dropped(class))
      }
      zuhttp::zu_response(
        200L,
        headers = c("Content-Type" = "application/json"),
        body = "{}"
      )
    }
    expect_no_error(with_mock_api(recovers, sdmx_data("CPI")))
    expect_identical(calls, 2L, label = class)

    calls <- 0L
    condition <- with_mock_api(
      function(req) {
        calls <<- calls + 1L
        stop(dropped(class))
      },
      tryCatch(sdmx_data("CPI"), error = identity)
    )
    expect_s3_class(condition, class)
    expect_identical(calls, 3L, label = class)
  }

  # Anything else fails at once: a refused proxy, and the errors zuhttp's
  # own retry has already tried again.
  for (class in c("zu_proxy_error", "zu_io_error", "zu_connect_error")) {
    calls <- 0L
    condition <- with_mock_api(
      function(req) {
        calls <<- calls + 1L
        stop(dropped(class))
      },
      tryCatch(sdmx_data("CPI"), error = identity)
    )
    expect_s3_class(condition, class)
    expect_identical(calls, 1L, label = class)
  }
})

test_that("no retry starts that the call's time budget cannot hold (#37)", {
  slept <- NULL
  local_mocked_bindings(
    sdmx_retry_wait = function(attempt) 1e6,
    sdmx_sleep = function(seconds) slept <<- c(slept, seconds)
  )
  calls <- 0L
  condition <- with_mock_api(
    function(req) {
      calls <<- calls + 1L
      stop(structure(
        class = c("zu_http_parse_error", "zu_error", "error", "condition"),
        list(message = "connection dropped", call = NULL)
      ))
    },
    tryCatch(sdmx_data("CPI"), error = identity)
  )
  expect_s3_class(condition, "zu_http_parse_error")
  expect_identical(calls, 1L)
  expect_null(slept)
})

test_that("RFC 3339 offsets are accepted up to 14:00 (#38)", {
  expect_no_error(validate_rfc3339("2026-06-13T10:15:30+14:00", "x"))
  expect_no_error(validate_rfc3339("2026-06-13T10:15:30-14:00", "x"))
  expect_error(
    validate_rfc3339("2026-06-13T10:15:30+14:01", "x"),
    "RFC 3339"
  )
})

test_that("filters, observation limits and timestamps reach the query (#43)", {
  seen <- capture_request(sdmx_data(
    "CPI",
    filters = list(COUNTRY = c("USA", "CAN")),
    first_n_obs = 1,
    updated_after = "2026-06-13T10:15:30+02:00"
  ))
  query <- sub("^[^?]*\\?", "", seen$url)

  expect_identical(
    strsplit(query, "&", fixed = TRUE)[[1L]],
    c(
      "c%5BCOUNTRY%5D=USA%2CCAN",
      "firstNObservations=1",
      "updatedAfter=2026-06-13T10%3A15%3A30%2B02%3A00",
      "attributes=dsd",
      "measures=all"
    )
  )
})

test_that("an error body that is not valid UTF-8 still reports (#50)", {
  body <- c(charToRaw("bad "), as.raw(0xff), charToRaw(" byte"))

  message <- sdmx_error_body(zuhttp::zu_response(400L, body = body))
  expect_match(message, "^IMF API request failed \\(HTTP 400\\): bad .+ byte$")
  expect_true(validUTF8(message))
})

test_that("a proxy URL with credentials but no host is refused (#50)", {
  local_imf_proxy()

  expect_error(set_imf_proxy("http://user:pass@"), "must name the proxy host")
  expect_error(
    set_imf_proxy("http://user:pass@:3128"),
    "must name the proxy host"
  )
  expect_null(imf_data_state$proxy)
})

test_that("path parts are restricted to SDMX identifier characters (#48)", {
  seen <- capture_request(
    sdmx_data("CPI", key = "USA+CAN.CPI.*.IX.M", agency_id = "IMF.STA")
  )
  expect_identical(
    sub("\\?.*$", "", seen$url),
    paste0(sdmx_base_url, "/data/dataflow/IMF.STA/CPI/+/USA+CAN.CPI.*.IX.M")
  )

  for (bad in c(
    "../CPI",
    "CPI/../x",
    "CPI?x=1",
    "CPI#x",
    "C PI",
    "..",
    ".",
    "CPI%2F"
  )) {
    expect_error(sdmx_data(bad), "may contain only", label = bad)
    expect_error(sdmx_data("CPI", key = bad), "may contain only", label = bad)
  }
  expect_snapshot(error = TRUE, sdmx_data("../CPI"))
  expect_snapshot(error = TRUE, sdmx_structure(agency_id = "IMF/STA"))
  expect_snapshot(error = TRUE, sdmx_metadata(provider_id = "IMF?x"))
})

test_that("JSON responses must carry a JSON content type", {
  reply <- function(type) {
    function(req) {
      zuhttp::zu_response(200L, headers = c("Content-Type" = type), body = "{}")
    }
  }
  for (type in c(
    "application/json",
    "application/json; charset=utf-8",
    "application/vnd.sdmx.data+json;version=2.0.0",
    "Application/JSON"
  )) {
    expect_no_error(with_mock_api(reply(type), sdmx_data("CPI")))
  }
  expect_snapshot(
    error = TRUE,
    with_mock_api(reply("text/html"), sdmx_data("CPI"))
  )
  expect_snapshot(
    error = TRUE,
    with_mock_api(reply("application/jsonp"), sdmx_data("CPI"))
  )
  expect_snapshot(
    error = TRUE,
    with_mock_api(reply("text/json"), sdmx_data("CPI"))
  )
  expect_snapshot(
    error = TRUE,
    with_mock_api(
      function(req) zuhttp::zu_response(200L, body = "{}"),
      sdmx_data("CPI")
    )
  )
})

test_that("JSON bodies decode as jsonlite decoded them under httr2", {
  skip_if_not_installed("jsonlite")
  compared <- 0L
  for (path in list.files(cassette_dir(), "\\.yml$", full.names = TRUE)) {
    for (interaction in cassette_read(path)) {
      resp <- cassette_response(interaction)
      if (!is_json_type(zuhttp::zu_resp_header(resp, "Content-Type"))) {
        next
      }
      text <- zuhttp::zu_resp_text(resp)
      expect_identical(
        zujson::json_parse(text, simplify = FALSE),
        jsonlite::fromJSON(text, simplifyVector = FALSE),
        label = basename(path)
      )
      compared <- compared + 1L
    }
  }
  expect_gt(compared, 10L)
})

test_that("replay blocks unmatched network requests", {
  dir <- tempfile("cassettes-")
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)

  condition <- tryCatch(
    use_cassette(
      "unmatched-imf-request",
      sdmx_data("CPI"),
      record = "none",
      dir = dir
    ),
    error = identity
  )

  expect_s3_class(condition, "imf_data_cassette_unhandled")
  expect_false(file.exists(file.path(dir, "unmatched-imf-request.yml")))
})

test_that("cassette matching is canonical but keeps query semantics", {
  base <- "https://api.imf.org/external/sdmx/3.0/data/dataflow/IMF.STA/CPI"
  key <- function(uri) cassette_key("GET", uri)

  expect_identical(key(paste0(base, "/%2B/%2A")), key(paste0(base, "/+/*")))
  expect_identical(
    key(paste0(base, "/+/*?c%5BTIME_PERIOD%5D=ge%3A2026%2Ble%3A2027")),
    key(paste0(base, "/+/*?c[TIME_PERIOD]=ge:2026%2Ble:2027"))
  )
  # A literal "+" in a query is a space to the server, not a plus.
  expect_false(identical(
    key(paste0(base, "/+/*?c%5BTIME_PERIOD%5D=ge%3A2026%2Ble%3A2027")),
    key(paste0(base, "/+/*?c[TIME_PERIOD]=ge:2026+le:2027"))
  ))
  expect_false(identical(
    key(paste0(base, "?a=1&b=2")),
    key(paste0(base, "?b=2&a=1"))
  ))
  expect_false(identical(
    key(paste0(base, "?a=1%26b%3D2")),
    key(paste0(base, "?a=1&b=2"))
  ))
  expect_false(identical(key(paste0(base, "/+")), key(paste0(base, "/%2B/"))))
  expect_false(identical(cassette_key("POST", base), key(base)))
})

test_that("cassette base64 decoding matches the RFC 4648 vectors", {
  plain <- c("", "f", "fo", "foo", "foob", "fooba", "foobar")
  encoded <- c("", "Zg==", "Zm8=", "Zm9v", "Zm9vYg==", "Zm9vYmE=", "Zm9vYmFy")
  for (i in seq_along(plain)) {
    expect_identical(base64_decode(encoded[[i]]), charToRaw(plain[[i]]))
  }
})

test_that("raw client validation is informative", {
  expect_snapshot(error = TRUE, sdmx_structure("not-a-structure"))
  expect_snapshot(error = TRUE, sdmx_data("CPI", first_n_obs = 0))
  expect_snapshot(
    error = TRUE,
    sdmx_data("CPI", first_n_obs = 1, last_n_obs = 1)
  )
  expect_snapshot(error = TRUE, sdmx_data("CPI", start_period = "January"))
  expect_snapshot(error = TRUE, sdmx_data("CPI", start_period = "2026-02-30"))
  expect_snapshot(
    error = TRUE,
    sdmx_data("CPI", updated_after = "2026-06-13")
  )
  expect_snapshot(error = TRUE, sdmx_data("CPI", filters = list("USA")))
})

test_that("recorded CPI query contains real observations", {
  use_cassette("sdmx_data_cpi_valid", {
    result <- sdmx_data(
      "CPI",
      key = "USA.CPI._T.IX.M",
      last_n_obs = 2
    )
  })

  series <- result$data$dataSets[[1L]]$series[[1L]]
  periods <- result$data$structures[[1L]]$dimensions$observation[[1L]]$values

  expect_length(series$observations, 2)
  expect_equal(
    vapply(periods, `[[`, character(1), "value"),
    c("2026-M03", "2026-M04")
  )
})

test_that("the proxy receives the CONNECT and the Basic credentials", {
  skip_on_cran()
  # CRAN's macOS zuhttp binaries are built on the macOS 11 SDK, without
  # Network.framework's CONNECT API, and refuse every proxied HTTPS request
  # (pedrobtz/zuhttp#365). The Linux and Windows legs run this test.
  skip_on_os("mac")
  local_imf_proxy()
  proxy <- start_fake_proxy()
  withr::defer(proxy$stop())
  username <- "us@er"
  password <- "p:a/s%s é"

  set_imf_proxy(
    "http://127.0.0.1",
    port = proxy$port,
    username = username,
    password = password
  )
  # The fake proxy refuses the tunnel, so the call fails at the proxy.
  expect_error(sdmx_structure("dataflow"), class = "zu_proxy_error")

  heads <- proxy$log()
  expect_gte(length(heads), 1L)
  expect_true(all(vapply(
    heads,
    function(h) identical(h[[1L]], "CONNECT api.imf.org:443 HTTP/1.1"),
    logical(1)
  )))
  auth <- unlist(lapply(heads, function(h) {
    h[grepl("^proxy-authorization:", h, ignore.case = TRUE)]
  }))
  expect_gte(length(auth), 1L)
  # The oracle is the Basic scheme itself (RFC 7617): base64 of the UTF-8
  # bytes of "user:password", decoded here with a decoder checked against
  # RFC 4648's vectors.
  credentials <- sub(
    "^proxy-authorization:\\s*basic\\s+",
    "",
    auth,
    ignore.case = TRUE
  )
  for (value in credentials) {
    expect_identical(
      base64_decode(value),
      charToRaw(enc2utf8(paste0(username, ":", password)))
    )
  }
})
