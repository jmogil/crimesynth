## tools/run_twice.R: reproducibility check for generate.R
## Runs generate.R twice in fresh environments and compares MD5 checksums.
## Usage (from the folder that holds generate.R):  Rscript tools/run_twice.R
run_once <- function(dir) {
  unlink(dir, recursive = TRUE)
  Sys.setenv(CS_OUT = dir)
  e <- new.env()
  sys.source("generate.R", envir = e)
  f <- list.files(dir, pattern = "\\.csv$", full.names = TRUE, recursive = TRUE)
  tools::md5sum(f)
}
a <- run_once("output")
b <- suppressMessages(run_once("output_check"))
same <- identical(unname(a), unname(b)) && identical(sub("^[^/]+/", "", names(a)), sub("^[^/]+/", "", names(b)))
unlink("output_check", recursive = TRUE)
cat(if (same) "IDENTICAL: both runs produced the same files\n" else "DIFFERENT: the runs did not match\n")
print(data.frame(file = sub("^output/", "", names(a)), md5 = unname(a)), row.names = FALSE)
if (!same) quit(status = 1)
