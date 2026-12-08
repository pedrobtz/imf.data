# A scripted HTTP proxy for tests that assert what a proxy receives.
#
# local_fake_proxy() starts a separate R process listening on 127.0.0.1. It
# reads each request head, appends it to a log, and answers 407 with a Basic
# challenge when the head has no Proxy-Authorization, 403 otherwise, so no
# request ever goes further. It serves at most `connections` requests and
# exits after `lifetime` seconds either way.

fake_proxy_script <- '
args <- commandArgs(TRUE)
log <- args[[1L]]
ready <- args[[2L]]
connections <- as.integer(args[[3L]])
lifetime <- as.numeric(args[[4L]])
server <- NULL
for (port in sample(20000:45000, 50L)) {
  server <- tryCatch(serverSocket(port), error = function(e) NULL)
  if (!is.null(server)) break
}
writeLines(c(as.character(port), as.character(Sys.getpid())), paste0(ready, ".tmp"))
file.rename(paste0(ready, ".tmp"), ready)
started <- Sys.time()
for (i in seq_len(connections)) {
  left <- lifetime - as.numeric(difftime(Sys.time(), started, units = "secs"))
  if (left <= 0) break
  con <- tryCatch(
    socketAccept(server, blocking = TRUE, open = "r+b", timeout = left),
    error = function(e) NULL
  )
  if (is.null(con)) break
  head <- character()
  repeat {
    line <- readLines(con, n = 1L, warn = FALSE)
    if (!length(line) || !nzchar(line)) break
    head <- c(head, line)
  }
  cat(head, "", sep = "\n", file = log, append = TRUE)
  reply <- if (any(grepl("^proxy-authorization:", head, ignore.case = TRUE))) {
    c("HTTP/1.1 403 Forbidden", "Content-Length: 0", "Connection: close")
  } else {
    c(
      "HTTP/1.1 407 Proxy Authentication Required",
      "Proxy-Authenticate: Basic realm=\\"imf.data\\"",
      "Content-Length: 0",
      "Connection: close"
    )
  }
  writeBin(charToRaw(paste0(paste(reply, collapse = "\\r\\n"), "\\r\\n\\r\\n")), con)
  flush(con)
  close(con)
}
close(server)
'

# Starts the proxy and returns list(port, stop, log): `stop()` ends it and
# removes its files; `log()` reads the request heads received so far, one
# character vector per request.
start_fake_proxy <- function(connections = 6L, lifetime = 60) {
  dir <- tempfile("fake-proxy-")
  dir.create(dir)
  script <- file.path(dir, "proxy.R")
  log <- file.path(dir, "requests.log")
  ready <- file.path(dir, "ready")
  writeLines(fake_proxy_script, script)
  system2(
    file.path(R.home("bin"), "Rscript"),
    c(
      "--vanilla",
      shQuote(script),
      shQuote(log),
      shQuote(ready),
      connections,
      lifetime
    ),
    wait = FALSE,
    stdout = FALSE,
    stderr = FALSE
  )
  waited <- 0
  while (!file.exists(ready) && waited < 30) {
    Sys.sleep(0.1)
    waited <- waited + 0.1
  }
  if (!file.exists(ready)) {
    testthat::skip("the fake proxy did not start")
  }
  info <- readLines(ready)
  pid <- as.integer(info[[2L]])
  list(
    port = as.integer(info[[1L]]),
    stop = function() {
      tools::pskill(pid)
      unlink(dir, recursive = TRUE)
    },
    log = function() {
      if (!file.exists(log)) {
        return(list())
      }
      lines <- readLines(log, warn = FALSE)
      groups <- cumsum(c(TRUE, utils::head(!nzchar(lines), -1L)))
      heads <- split(lines, groups)
      heads <- lapply(heads, function(h) h[nzchar(h)])
      unname(heads[lengths(heads) > 0L])
    }
  )
}
