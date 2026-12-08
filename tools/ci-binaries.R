# Run by R-CMD-check.yaml's `pre-install`, before the dependencies are
# installed. pak keeps a package already installed that satisfies
# DESCRIPTION, so what this installs stays.
#
# Posit Package Manager's macOS arm64 binary of zuhttp 0.1.1 does not load
# ("symbol not found in flat namespace '___isPlatformVersionAtLeast'",
# pedrobtz/zuhttp#364); CRAN's own macOS binaries do. On macOS, take zuhttp
# from CRAN until a fixed release reaches PPM.
if (Sys.info()[["sysname"]] != "Darwin") {
  quit(save = "no")
}
install.packages(
  "zuhttp",
  repos = "https://cloud.r-project.org",
  type = "binary"
)
# Fail here, not in R CMD check, if the binary still does not load.
loadNamespace("zuhttp")
cat("zuhttp", format(utils::packageVersion("zuhttp")), "from CRAN loads\n")
