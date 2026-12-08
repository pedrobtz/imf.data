# The cassette helper is what keeps R CMD check off the network
# (cran-comments.md), so its record modes are tested like package code.

test_that("R CMD check always replays, whatever VCR_RECORD says (#39)", {
  withr::local_envvar(
    VCR_RECORD = "all",
    `_R_CHECK_PACKAGE_NAME_` = "imf.data",
    `_R_CHECK_CRAN_INCOMING_` = NA
  )
  expect_identical(cassette_record_mode(), "none")

  withr::local_envvar(
    `_R_CHECK_PACKAGE_NAME_` = NA,
    `_R_CHECK_CRAN_INCOMING_` = "TRUE"
  )
  expect_identical(cassette_record_mode(), "none")

  withr::local_envvar(`_R_CHECK_CRAN_INCOMING_` = NA)
  expect_identical(cassette_record_mode(), "all")

  withr::local_envvar(VCR_RECORD = NA)
  expect_identical(cassette_record_mode(), "none")

  withr::local_envvar(VCR_RECORD = "sometimes")
  expect_snapshot(error = TRUE, cassette_record_mode())
})

test_that("\"none\" replays and refuses a miss (#39)", {
  skip_if_not_installed("yaml")
  path <- withr::local_tempfile(fileext = ".yml")
  write_tape(path, "https://example.org/a")
  fake <- fake_live()
  handler <- cassette_handler(path, "none", live = fake$live)

  expect_identical(fetch(handler, "https://example.org/a"), '{"tape":true}')
  expect_error(
    fetch(handler, "https://example.org/b"),
    class = "imf_data_cassette_unhandled"
  )
  expect_identical(fake$calls(), 0L)
})

test_that("\"once\" records only into a cassette that does not exist (#39)", {
  skip_if_not_installed("yaml")
  path <- withr::local_tempfile(fileext = ".yml")
  fake <- fake_live()

  handler <- cassette_handler(path, "once", live = fake$live)
  expect_identical(fetch(handler, "https://example.org/a"), '{"live":1}')
  expect_identical(fetch(handler, "https://example.org/a"), '{"live":1}')
  expect_identical(fetch(handler, "https://example.org/b"), '{"live":2}')
  expect_identical(fake$calls(), 2L)
  expect_identical(
    tape_uris(path),
    c("https://example.org/a", "https://example.org/b")
  )

  # Now the file exists: replay only.
  handler <- cassette_handler(path, "once", live = fake$live)
  expect_identical(fetch(handler, "https://example.org/b"), '{"live":2}')
  expect_error(
    fetch(handler, "https://example.org/c"),
    class = "imf_data_cassette_unhandled"
  )
  expect_identical(fake$calls(), 2L)
})

test_that("\"new_episodes\" replays hits and appends misses (#39)", {
  skip_if_not_installed("yaml")
  path <- withr::local_tempfile(fileext = ".yml")
  write_tape(path, "https://example.org/a")
  fake <- fake_live()
  handler <- cassette_handler(path, "new_episodes", live = fake$live)

  expect_identical(fetch(handler, "https://example.org/a"), '{"tape":true}')
  expect_identical(fetch(handler, "https://example.org/b"), '{"live":1}')
  expect_identical(fake$calls(), 1L)
  expect_identical(
    tape_uris(path),
    c("https://example.org/a", "https://example.org/b")
  )
})

test_that("\"all\" records every request and replaces the cassette (#39)", {
  skip_if_not_installed("yaml")
  path <- withr::local_tempfile(fileext = ".yml")
  write_tape(path, c("https://example.org/a", "https://example.org/old"))
  fake <- fake_live()
  handler <- cassette_handler(path, "all", live = fake$live)

  expect_identical(fetch(handler, "https://example.org/a"), '{"live":1}')
  # A repeat goes to the network again and replaces its entry.
  expect_identical(fetch(handler, "https://example.org/a"), '{"live":2}')
  expect_identical(fake$calls(), 2L)
  expect_identical(tape_uris(path), "https://example.org/a")
  expect_identical(
    cassette_body(cassette_read(path)[[1L]]$response$body),
    '{"live":2}'
  )
})
