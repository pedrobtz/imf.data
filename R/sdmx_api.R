#' IMF SDMX 3.0 API
#'
#' Low-level access to the IMF SDMX 3.0 structure, data, availability, and
#' metadata endpoints. These functions return the API response without
#' converting it to a tidy data frame. See [get_data()] for the higher-level
#' interface.
#'
#' @name sdmx_api
NULL

sdmx_base_url <- "https://api.imf.org/external/sdmx/3.0"

imf_data_state <- new.env(parent = emptyenv())

structure_types <- c(
  "datastructure",
  "metadatastructure",
  "dataflow",
  "metadataflow",
  "provisionagreement",
  "structureset",
  "process",
  "categorisation",
  "dataconstraint",
  "metadataconstraint",
  "conceptscheme",
  "codelist",
  "categoryscheme",
  "hierarchy",
  "hierarchyassociation",
  "agencyscheme",
  "dataproviderscheme",
  "dataconsumerscheme",
  "organisationunitscheme",
  "transformationscheme",
  "rulesetscheme",
  "userdefinedoperatorscheme",
  "customtypescheme",
  "namepersonalisationscheme",
  "vtlmappingscheme",
  "valuelist",
  "structuremap",
  "representationmap",
  "conceptschememap",
  "categoryschememap",
  "organisationschememap",
  "reportingtaxonomymap",
  "*"
)

query_contexts <- c("dataflow", "datastructure", "provisionagreement", "*")

proxy_auth_methods <- c(
  "basic",
  "digest",
  "digest_ie",
  "gssnegotiate",
  "ntlm",
  "any"
)

validate_scalar_character <- function(x, name, allow_null = FALSE) {
  if (allow_null && is.null(x)) {
    return(invisible(x))
  }
  if (!is.character(x) || length(x) != 1L || is.na(x) || !nzchar(x)) {
    stop(
      sprintf("`%s` must be one non-empty character value.", name),
      call. = FALSE
    )
  }
  invisible(x)
}

validate_choice <- function(x, choices, name) {
  validate_scalar_character(x, name)
  if (!x %in% choices) {
    stop(
      sprintf(
        "`%s` must be one of: %s.",
        name,
        paste(paste0("'", choices, "'"), collapse = ", ")
      ),
      call. = FALSE
    )
  }
  invisible(x)
}

validate_count <- function(x, name) {
  if (is.null(x)) {
    return(invisible(x))
  }
  if (length(x) != 1L || is.na(x) || !is.numeric(x) || x < 1 || x %% 1 != 0) {
    stop(sprintf("`%s` must be a positive whole number.", name), call. = FALSE)
  }
  invisible(x)
}

validate_period <- function(x, name) {
  if (is.null(x)) {
    return(invisible(x))
  }
  validate_scalar_character(x, name)

  calendar_year <- "^[0-9]{4}$"
  calendar_month <- "^[0-9]{4}-(0[1-9]|1[0-2])$"
  calendar_date <- "^[0-9]{4}-(0[1-9]|1[0-2])-[0-9]{2}$"
  timezone <- "(Z|[+-](14:00|((0[0-9]|1[0-3]):[0-5][0-9])))?"
  reporting_period <- paste0(
    "^[0-9]{4}-(",
    "A1|S[1-2]|T[1-3]|Q[1-4]|M(0[1-9]|1[0-2])|",
    "W(0[1-9]|[1-4][0-9]|5[0-3])|",
    "D(00[1-9]|0[1-9][0-9]|[1-2][0-9]{2}|3[0-5][0-9]|36[0-6])",
    ")",
    timezone,
    "$"
  )
  valid_date <- grepl(calendar_date, x) &&
    !is.na(as.Date(x, format = "%Y-%m-%d"))
  valid <- grepl(calendar_year, x) ||
    grepl(calendar_month, x) ||
    valid_date ||
    grepl(reporting_period, x) ||
    is_rfc3339(x)
  if (!valid) {
    stop(sprintf("`%s` is not a supported SDMX period.", name), call. = FALSE)
  }
  invisible(x)
}

is_rfc3339 <- function(x) {
  pattern <- paste0(
    "^[0-9]{4}-(0[1-9]|1[0-2])-[0-9]{2}",
    "[Tt]([01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]",
    "(\\.[0-9]+)?",
    "([Zz]|[+-](14:00|((0[0-9]|1[0-3]):[0-5][0-9])))$"
  )
  grepl(pattern, x) &&
    !is.na(as.Date(substr(x, 1L, 10L), format = "%Y-%m-%d"))
}

validate_rfc3339 <- function(x, name) {
  if (is.null(x)) {
    return(invisible(x))
  }
  validate_scalar_character(x, name)
  if (!is_rfc3339(x)) {
    stop(sprintf("`%s` must be an RFC 3339 timestamp.", name), call. = FALSE)
  }
  invisible(x)
}

validate_filters <- function(filters) {
  if (!is.list(filters)) {
    stop("`filters` must be a named list.", call. = FALSE)
  }
  if (!length(filters)) {
    return(invisible(filters))
  }
  filter_names <- names(filters)
  if (is.null(filter_names) || any(!nzchar(filter_names))) {
    stop(
      "Every element of `filters` must have a dimension name.",
      call. = FALSE
    )
  }
  if (anyDuplicated(filter_names)) {
    stop("Dimension names in `filters` must be unique.", call. = FALSE)
  }
  valid_name <- grepl("^[A-Za-z][A-Za-z0-9_]*$", filter_names)
  if (any(!valid_name)) {
    stop(
      "Filter names may contain only letters, numbers, and underscores.",
      call. = FALSE
    )
  }
  valid_value <- vapply(
    filters,
    function(value) {
      is.atomic(value) && length(value) > 0L && !anyNA(value)
    },
    logical(1)
  )
  if (any(!valid_value)) {
    stop(
      "Every filter must contain one or more non-missing atomic values.",
      call. = FALSE
    )
  }
  invisible(filters)
}

validate_proxy_port <- function(port) {
  if (is.null(port)) {
    return(invisible(port))
  }
  if (
    length(port) != 1L ||
      is.na(port) ||
      !is.numeric(port) ||
      port %% 1 != 0 ||
      port < 1 ||
      port > 65535
  ) {
    stop("`port` must be a whole number between 1 and 65535.", call. = FALSE)
  }
  invisible(port)
}

validate_proxy_credentials <- function(username, password) {
  if (xor(is.null(username), is.null(password))) {
    stop(
      "`username` and `password` must be supplied together.",
      call. = FALSE
    )
  }
  if (!is.null(username)) {
    validate_scalar_character(username, "username")
    if (!is.character(password) || length(password) != 1L || is.na(password)) {
      stop("`password` must be one character value.", call. = FALSE)
    }
  }
  invisible(NULL)
}

# Splits a proxy URL into scheme, authority and the rest. The scheme is
# optional: a bare "host:port" is an http:// proxy, as in curl and zuhttp.
proxy_url_parts <- function(url) {
  m <- regmatches(
    url,
    regexec(
      "^(?:([A-Za-z][A-Za-z0-9+.-]*)://)?([^/?#]*)(.*)$",
      url,
      perl = TRUE
    )
  )[[1L]]
  list(scheme = m[[2L]], authority = m[[3L]], rest = m[[4L]])
}

validate_proxy_url <- function(url) {
  validate_scalar_character(url, "url")
  parts <- proxy_url_parts(url)
  if (nzchar(parts$scheme) && tolower(parts$scheme) != "http") {
    stop(
      sprintf(
        "Only http:// proxies are supported, not %s://.",
        parts$scheme
      ),
      call. = FALSE
    )
  }
  host <- sub("^.*@", "", parts$authority)
  if (!nzchar(host)) {
    stop("`url` must name the proxy host.", call. = FALSE)
  }
  invisible(url)
}

validate_proxy_auth <- function(auth) {
  if (!identical(auth, "basic")) {
    stop(
      sprintf(
        paste0(
          "Proxy authentication `auth = \"%s\"` is no longer supported; ",
          "only \"basic\" is, since imf.data 0.3.0."
        ),
        auth
      ),
      call. = FALSE
    )
  }
  invisible(auth)
}

# Percent-encodes every byte of the UTF-8 form of `x` that is not an RFC 3986
# unreserved character, so `@`, `:`, `/` and `%` in a credential cannot end
# the userinfo early. zuhttp decodes the userinfo before sending it.
percent_encode <- function(x) {
  codes <- as.integer(charToRaw(enc2utf8(x)))
  unreserved <- c(48:57, 65:90, 97:122, utf8ToInt("-._~"))
  out <- ifelse(
    codes %in% unreserved,
    vapply(codes, intToUtf8, character(1)),
    sprintf("%%%02X", codes)
  )
  paste(out, collapse = "")
}

# The proxy URL zuhttp receives: credentials as userinfo, and `port` only
# when the URL carries none, as curl treated a separate proxy port.
proxy_url <- function(proxy) {
  if (is.null(proxy)) {
    return(NULL)
  }
  parts <- proxy_url_parts(proxy$url)
  scheme <- if (nzchar(parts$scheme)) parts$scheme else "http"
  authority <- parts$authority
  has_port <- grepl(":[0-9]*$", sub("^.*@", "", authority))
  if (!is.null(proxy$port) && !has_port) {
    authority <- paste0(authority, ":", proxy$port)
  }
  if (!is.null(proxy$username)) {
    authority <- paste0(
      percent_encode(proxy$username),
      ":",
      percent_encode(proxy$password),
      "@",
      sub("^.*@", "", authority)
    )
  }
  paste0(scheme, "://", authority, parts$rest)
}

proxy_summary <- function(proxy) {
  if (is.null(proxy)) {
    return(NULL)
  }
  parts <- proxy_url_parts(proxy$url)
  userinfo <- grepl("@", parts$authority, fixed = TRUE)
  url <- proxy$url
  if (userinfo) {
    url <- paste0(
      if (nzchar(parts$scheme)) paste0(parts$scheme, "://"),
      sub("^.*@", "", parts$authority),
      parts$rest
    )
  }
  list(
    url = url,
    port = proxy$port,
    authenticated = !is.null(proxy$username) || userinfo,
    auth = proxy$auth
  )
}

#' Configure an HTTP proxy
#'
#' Configure a proxy for all subsequent IMF API requests in the current R
#' session. Credentials are kept in package-private session state, sent to
#' the proxy by the HTTP client, and omitted from returned configuration
#' summaries.
#'
#' Standard proxy environment variables such as `HTTPS_PROXY`, `HTTP_PROXY`,
#' and `NO_PROXY` continue to work when no package-specific proxy is set.
#'
#' Requests go through [zuhttp](https://cran.r-project.org/package=zuhttp),
#' which supports `http://` proxies with Basic authentication. HTTPS requests
#' reach the API through the proxy's `CONNECT` tunnel.
#'
#' @section macOS:
#' On macOS, HTTPS through a proxy needs macOS 14 or later and a zuhttp built
#' against the macOS 14 SDK or newer. CRAN's macOS binaries of zuhttp for
#' Intel Macs, and for every Mac on R-oldrel, are built against an older SDK
#' and refuse every request through a proxy, whatever the macOS version
#' ([zuhttp#365](https://github.com/pedrobtz/zuhttp/issues/365)). Installing
#' zuhttp from source with a current Xcode avoids it. Without a proxy, and on
#' Windows and Linux, this does not apply.
#'
#' @param url Proxy URL: an `http://` URL or a bare `host` or `host:port`.
#' @param port Optional proxy port, used when `url` does not give one.
#' @param username,password Optional proxy credentials. Supply both or neither.
#' @param auth Proxy authentication method. Only `"basic"` is supported; the
#'   other methods accepted before imf.data 0.3.0 raise an error.
#'
#' @return A redacted summary of the previous proxy configuration, invisibly.
#' @export
#'
#' @examples
#' # Not run: requires a reachable proxy server. The example points at a
#' # placeholder host, so executing it would route a real request through a
#' # non-existent proxy and fail.
#' \dontrun{
#' set_imf_proxy(
#'   "http://proxy.example.com",
#'   port = 8080,
#'   username = "proxy_user",
#'   password = "proxy_password"
#' )
#'
#' list_datasets("IMF.STA")
#' clear_imf_proxy()
#' }
set_imf_proxy <- function(
  url,
  port = NULL,
  username = NULL,
  password = NULL,
  auth = proxy_auth_methods
) {
  validate_proxy_url(url)
  validate_proxy_port(port)
  validate_proxy_credentials(username, password)
  auth <- match.arg(auth)
  validate_proxy_auth(auth)

  previous <- imf_data_state$proxy
  imf_data_state$proxy <- list(
    url = url,
    port = if (is.null(port)) NULL else as.integer(port),
    username = username,
    password = password,
    auth = auth
  )
  invisible(proxy_summary(previous))
}

#' @rdname set_imf_proxy
#' @export
clear_imf_proxy <- function() {
  previous <- imf_data_state$proxy
  imf_data_state$proxy <- NULL
  invisible(proxy_summary(previous))
}

add_query <- function(req, query) {
  query <- query[!vapply(query, is.null, logical(1))]
  if (!length(query)) {
    return(req)
  }
  do.call(zuhttp::zu_query, c(list(req), query))
}

filter_query <- function(filters) {
  validate_filters(filters)
  if (!length(filters)) {
    return(list())
  }
  values <- lapply(filters, function(value) {
    paste(as.character(value), collapse = ",")
  })
  names(values) <- paste0("c[", names(filters), "]")
  values
}

sdmx_error_body <- function(resp) {
  body <- tryCatch(
    zuhttp::zu_resp_text(resp, on_invalid = "substitute"),
    error = function(cnd) ""
  )
  body <- trimws(gsub("[\r\n]+", " ", body))
  if (nzchar(body)) {
    sprintf("IMF API request failed: %s", body)
  } else {
    sprintf(
      "IMF API request failed with HTTP status %s.",
      zuhttp::zu_resp_status(resp)
    )
  }
}

# The client every request goes through. Built per call, so a proxy set with
# set_imf_proxy() applies to the next request. Each attempt has 60 seconds;
# the whole call, three attempts and their backoff, has 200. `max_body = Inf`
# keeps the earlier behaviour of no cap on response size. Tests replace the
# transport through `imf_data_state$transport`.
sdmx_client <- function() {
  args <- list(
    user_agent = sprintf(
      "imf.data/%s (https://github.com/pedrobtz/imf.data)",
      utils::packageVersion("imf.data")
    ),
    timeout = 200,
    retry = zuhttp::zu_retry(attempts = 3L, attempt_timeout = 60),
    check = FALSE,
    max_body = Inf,
    proxy = proxy_url(imf_data_state$proxy)
  )
  if (!is.null(imf_data_state$transport)) {
    args$transport <- imf_data_state$transport
  }
  do.call(zuhttp::zu_client, args)
}

sdmx_send <- function(req) {
  resp <- zuhttp::zu_perform(req, client = sdmx_client())
  if (zuhttp::zu_resp_status(resp) >= 400L) {
    stop(sdmx_error_body(resp), call. = FALSE)
  }
  resp
}

sdmx_request <- function(path, format = c("json", "xml")) {
  format <- match.arg(format)
  validate_scalar_character(path, "path")
  accept <- if (format == "json") "application/json" else "application/xml"

  req <- zuhttp::zu_request("GET", paste0(sdmx_base_url, "/", path))
  zuhttp::zu_headers(req, Accept = accept)
}

# application/json, or any application/<type>+json, as httr2's check_type
# accepted.
is_json_type <- function(type) {
  is.character(type) &&
    length(type) == 1L &&
    !is.na(type) &&
    grepl("^application/([^;]+\\+)?json\\s*(;|$)", type, ignore.case = TRUE)
}

sdmx_perform <- function(req, format = c("json", "xml")) {
  format <- match.arg(format)
  resp <- sdmx_send(req)
  if (zuhttp::zu_resp_status(resp) == 204L) {
    return(NULL)
  }
  if (format == "xml") {
    return(zuhttp::zu_resp_text(resp))
  }
  type <- zuhttp::zu_resp_header(resp, "Content-Type")
  if (!is_json_type(type)) {
    stop(
      sprintf(
        "IMF API returned content type '%s', not JSON.",
        if (length(type) == 1L && !is.na(type)) type else ""
      ),
      call. = FALSE
    )
  }
  # zujson directly, not zu_resp_json(): a session-wide zu_set_json_backend()
  # must not change what this package returns.
  zujson::json_parse(zuhttp::zu_resp_text(resp), simplify = FALSE)
}

#' Query structural metadata
#'
#' Retrieve IMF SDMX structural metadata such as dataflows, data structures,
#' codelists, and concept schemes.
#'
#' @param structure_type Type of structure to retrieve.
#' @param agency_id Maintainer ID. Use `"*"` for all maintainers.
#' @param resource_id Resource ID. Use `"*"` for all resources.
#' @param version Resource version. `"+"` selects the latest stable version.
#' @param detail Optional SDMX detail level.
#' @param references Optional referenced artefacts to include.
#' @param format Response format. XML responses are returned as text.
#'
#' @return A nested list for JSON, a character value for XML, or `NULL` for
#'   an HTTP 204 response.
#' @export
#'
#' @examples
#' \donttest{
#' sdmx_structure("dataflow", agency_id = "IMF.STA", detail = "allstubs")
#' sdmx_structure("codelist", "IMF", "CL_FREQ")
#' }
sdmx_structure <- function(
  structure_type = "dataflow",
  agency_id = "*",
  resource_id = "*",
  version = "+",
  detail = NULL,
  references = NULL,
  format = c("json", "xml")
) {
  validate_choice(structure_type, structure_types, "structure_type")
  validate_scalar_character(agency_id, "agency_id")
  validate_scalar_character(resource_id, "resource_id")
  validate_scalar_character(version, "version")
  validate_scalar_character(detail, "detail", allow_null = TRUE)
  validate_scalar_character(references, "references", allow_null = TRUE)
  format <- match.arg(format)

  path <- paste(
    "structure",
    structure_type,
    agency_id,
    resource_id,
    version,
    sep = "/"
  )
  req <- sdmx_request(path, format)
  req <- add_query(req, list(detail = detail, references = references))
  sdmx_perform(req, format)
}

#' Query statistical data
#'
#' Retrieve an SDMX data message from the IMF API. This is the raw interface;
#' use [get_data()] to obtain a tidy data frame.
#'
#' @param dataflow Dataflow ID.
#' @param key SDMX series key. Use `"*"` with `filters` for named filtering.
#' @param agency_id Maintainer ID.
#' @param version Dataflow version.
#' @param context Query context.
#' @param filters Named list of component filters.
#' @param start_period,end_period Optional SDMX period bounds.
#' @param first_n_obs,last_n_obs Optional positive observation limits. They
#'   cannot be used together.
#' @param updated_after Optional RFC 3339 timestamp.
#' @param include_history Include historical versions.
#' @param attributes Attribute detail requested from the API.
#' @param measures Measures requested from the API.
#' @param format Response format. XML responses are returned as text.
#'
#' @return A nested list for JSON, a character value for XML, or `NULL` for
#'   an HTTP 204 response.
#' @export
#'
#' @examples
#' \donttest{
#' sdmx_data(
#'   "CPI",
#'   agency_id = "IMF.STA",
#'   key = "USA.CPI._T.IX.M",
#'   last_n_obs = 2
#' )
#' }
sdmx_data <- function(
  dataflow,
  key = "*",
  agency_id = "IMF.STA",
  version = "+",
  context = "dataflow",
  filters = list(),
  start_period = NULL,
  end_period = NULL,
  first_n_obs = NULL,
  last_n_obs = NULL,
  updated_after = NULL,
  include_history = FALSE,
  attributes = "dsd",
  measures = "all",
  format = c("json", "xml")
) {
  validate_scalar_character(dataflow, "dataflow")
  validate_scalar_character(key, "key")
  validate_scalar_character(agency_id, "agency_id")
  validate_scalar_character(version, "version")
  validate_choice(context, query_contexts, "context")
  validate_filters(filters)
  validate_period(start_period, "start_period")
  validate_period(end_period, "end_period")
  validate_count(first_n_obs, "first_n_obs")
  validate_count(last_n_obs, "last_n_obs")
  validate_rfc3339(updated_after, "updated_after")
  if (
    !is.logical(include_history) ||
      length(include_history) != 1L ||
      is.na(include_history)
  ) {
    stop("`include_history` must be TRUE or FALSE.", call. = FALSE)
  }
  if (!is.null(first_n_obs) && !is.null(last_n_obs)) {
    stop("Use only one of `first_n_obs` and `last_n_obs`.", call. = FALSE)
  }
  format <- match.arg(format)

  path <- paste("data", context, agency_id, dataflow, version, key, sep = "/")
  query <- filter_query(filters)
  time_filter <- character()
  if (!is.null(start_period)) {
    time_filter <- c(time_filter, paste0("ge:", start_period))
  }
  if (!is.null(end_period)) {
    time_filter <- c(time_filter, paste0("le:", end_period))
  }
  if (length(time_filter)) {
    query[["c[TIME_PERIOD]"]] <- paste(time_filter, collapse = "+")
  }
  query$firstNObservations <- first_n_obs
  query$lastNObservations <- last_n_obs
  query$updatedAfter <- updated_after
  query$includeHistory <- if (include_history) "true" else NULL
  query$attributes <- attributes
  query$measures <- measures

  req <- add_query(sdmx_request(path, format), query)
  sdmx_perform(req, format)
}

#' Query data availability
#'
#' Retrieve the available dimension values matching a data query without
#' downloading observations.
#'
#' @inheritParams sdmx_data
#' @param component_id Dimension for which availability is requested.
#' @param mode Return exact matches or values that remain available.
#' @param references Referenced artefacts to include.
#'
#' @return A nested list for JSON, a character value for XML, or `NULL` for
#'   an HTTP 204 response.
#' @export
#'
#' @examples
#' \donttest{
#' sdmx_availability("CPI", component_id = "COUNTRY")
#' }
sdmx_availability <- function(
  dataflow,
  key = "*",
  component_id = "*",
  agency_id = "IMF.STA",
  version = "+",
  context = "dataflow",
  filters = list(),
  mode = c("exact", "available"),
  references = "none",
  format = c("json", "xml")
) {
  validate_scalar_character(dataflow, "dataflow")
  validate_scalar_character(key, "key")
  validate_scalar_character(component_id, "component_id")
  validate_scalar_character(agency_id, "agency_id")
  validate_scalar_character(version, "version")
  validate_choice(context, query_contexts, "context")
  validate_filters(filters)
  validate_scalar_character(references, "references")
  mode <- match.arg(mode)
  format <- match.arg(format)

  path <- paste(
    "availability",
    context,
    agency_id,
    dataflow,
    version,
    key,
    component_id,
    sep = "/"
  )
  query <- filter_query(filters)
  query$mode <- mode
  query$references <- references
  req <- add_query(sdmx_request(path, format), query)
  sdmx_perform(req, format)
}

#' Query metadata reports
#'
#' Retrieve metadatasets from the IMF SDMX API.
#'
#' @param provider_id Metadata provider ID.
#' @param metadataset_id Metadataset ID.
#' @param version Metadataset version.
#' @param detail Metadata detail level.
#' @param format Response format. XML responses are returned as text.
#'
#' @return A nested list for JSON, a character value for XML, or `NULL` for
#'   an HTTP 204 response.
#' @export
#'
#' @examples
#' \donttest{
#' sdmx_metadata(detail = "allstubs")
#' }
sdmx_metadata <- function(
  provider_id = "*",
  metadataset_id = "*",
  version = "+",
  detail = c("allstubs", "full"),
  format = c("json", "xml")
) {
  validate_scalar_character(provider_id, "provider_id")
  validate_scalar_character(metadataset_id, "metadataset_id")
  validate_scalar_character(version, "version")
  detail <- match.arg(detail)
  format <- match.arg(format)

  path <- paste(
    "metadata/metadataset",
    provider_id,
    metadataset_id,
    version,
    sep = "/"
  )
  req <- add_query(sdmx_request(path, format), list(detail = detail))
  sdmx_perform(req, format)
}
