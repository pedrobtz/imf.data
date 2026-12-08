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
  clear_imf_proxy()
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
  expect_identical(policy$timeout, 200)
  expect_identical(policy$retry$attempts, 3L)
  expect_identical(policy$retry$attempt_timeout, 60)
  expect_identical(policy$max_body, Inf)
  expect_false(policy$check)
  expect_null(policy$proxy)
})

test_that("proxy configuration is applied to every request", {
  previous_proxy <- imf_data_state$proxy
  on.exit(imf_data_state$proxy <- previous_proxy, add = TRUE)
  clear_imf_proxy()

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
  previous_proxy <- imf_data_state$proxy
  on.exit(imf_data_state$proxy <- previous_proxy, add = TRUE)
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
  previous_proxy <- imf_data_state$proxy
  on.exit(imf_data_state$proxy <- previous_proxy, add = TRUE)

  set_imf_proxy("http://proxy.example.com:3128", port = 8080)
  expect_identical(
    capture_request(sdmx_structure("dataflow"))$resolved$proxy,
    "http://proxy.example.com:3128"
  )
  set_imf_proxy("http://[::1]", port = 8080)
  expect_identical(
    capture_request(sdmx_structure("dataflow"))$resolved$proxy,
    "http://[::1]:8080"
  )
  set_imf_proxy("proxy.example.com")
  expect_identical(
    capture_request(sdmx_structure("dataflow"))$resolved$proxy,
    "http://proxy.example.com"
  )
})

test_that("credentials in the proxy URL stay out of the summary", {
  previous_proxy <- imf_data_state$proxy
  on.exit(imf_data_state$proxy <- previous_proxy, add = TRUE)

  set_imf_proxy("http://user:secret@proxy.example.com:3128/")
  configured <- clear_imf_proxy()

  expect_identical(configured$url, "http://proxy.example.com:3128/")
  expect_true(configured$authenticated)
  expect_false(grepl("secret", paste(unlist(configured), collapse = " ")))
})

test_that("unsupported proxy schemes and auth methods are refused", {
  previous_proxy <- imf_data_state$proxy
  on.exit(imf_data_state$proxy <- previous_proxy, add = TRUE)
  clear_imf_proxy()

  expect_snapshot(error = TRUE, set_imf_proxy("https://proxy.example.com"))
  expect_snapshot(error = TRUE, set_imf_proxy("socks5://proxy.example.com"))
  expect_snapshot(error = TRUE, set_imf_proxy("http://"))
  for (auth in setdiff(proxy_auth_methods, "basic")) {
    expect_error(
      set_imf_proxy("http://proxy.example.com", auth = auth),
      sprintf("`auth = \"%s\"` is no longer supported", auth),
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

test_that("proxy configuration validates credentials and ports", {
  expect_snapshot(
    error = TRUE,
    set_imf_proxy("http://proxy.example.com", port = 70000)
  )
  expect_snapshot(
    error = TRUE,
    set_imf_proxy("http://proxy.example.com", username = "proxy-user")
  )
  expect_snapshot(
    error = TRUE,
    set_imf_proxy("http://proxy.example.com", auth = "bearer")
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

test_that("sdmx_perform handles no-content responses", {
  use_cassette("sdmx_no_content", record = "none", {
    result <- sdmx_data("NO_CONTENT")
  })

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

test_that("HTTP errors include response bodies or status codes", {
  expect_identical(
    sdmx_error_body(zuhttp::zu_response(400L, body = " invalid\nrequest ")),
    "IMF API request failed: invalid request"
  )
  expect_identical(
    sdmx_error_body(zuhttp::zu_response(503L, body = raw())),
    "IMF API request failed with HTTP status 503."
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
    "IMF API request failed: No such dataflow"
  )
  expect_identical(calls, 1L)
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
    "IMF API request failed with HTTP status 503."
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
  previous_proxy <- imf_data_state$proxy
  on.exit(imf_data_state$proxy <- previous_proxy, add = TRUE)
  proxy <- start_fake_proxy()
  on.exit(proxy$stop(), add = TRUE)
  username <- "us@er"
  password <- "p:a/s%s é"

  set_imf_proxy(
    "http://127.0.0.1",
    port = proxy$port,
    username = username,
    password = password
  )
  expect_error(sdmx_structure("dataflow"))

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
