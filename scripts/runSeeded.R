## A seeded run of global.R into its own output folder, so two runs can be compared cell by cell
## (e.g. before and after a module update).
##
## Run from the project folder:  Rscript scripts/runSeeded.R <runName> [seed]
## Outputs go to outputs/<runName>/; the run refuses a folder that already holds harvest rasters.
## Settings are global.R's; define them before, as for global.R, to change one.
##
## Randomness: ws3's spatial allocation (sda_mode "randblk") draws its cells with Python's
## numpy.random, which set.seed() does not reach, so Python's random and numpy.random are seeded too.
## PYTHONHASHSEED fixes Python's string hashing (and so set iteration order); it is read when Python
## starts, so it is set before global.R. The seeds are set after the module inits and before the first
## ws3 solve: inits taken from the cache draw no random numbers and the same inits computed afresh may,
## so a seed set earlier would make a run depend on what was cached.
args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1L) stop("usage: Rscript scripts/runSeeded.R <runName> [seed]")
runName <- args[[1]]
seed <- if (length(args) >= 2L) as.integer(args[[2]]) else 1L

Sys.setenv(PYTHONHASHSEED = "0")
doRun <- FALSE
source("global.R")

outDir <- file.path(out$paths$outputPath, runName)
if (length(dir(file.path(outDir, "harvest"), pattern = "\\.tif$")))
  stop(outDir, " already holds harvest rasters of an earlier run; choose another runName")
dir.create(outDir, recursive = TRUE, showWarnings = FALSE)
out$paths$outputPath <- outDir
options(spades.outputPath = outDir)

modules <- dir("modules")
record <- list(
  runName = runName, seed = seed, start = Sys.time(),
  projectCommit = system("git rev-parse HEAD", intern = TRUE),
  moduleCommits = vapply(modules, function(m)
    system(paste("git -C", shQuote(file.path("modules", m)), "rev-parse HEAD"), intern = TRUE), ""),
  packages = vapply(c("SpaDES.core", "SpaDES.project", "reproducible", "LandR", "reticulate"),
                    function(p) as.character(utils::packageVersion(p)), "")
)

sim <- SpaDES.core::simInit2(out)
sim <- SpaDES.core::spades(sim, events = list(.stopBefore = list(biomass_ws3Harvest = "ws3Plan")))
set.seed(seed)
reticulate::py_set_seed(seed, disable_hash_randomization = FALSE)
record$ws3Version <- reticulate::py_eval("__import__('importlib.metadata').metadata.version('ws3')")
record$python <- reticulate::py_config()$python
sim <- SpaDES.core::spades(sim)

record$end <- Sys.time()
record$ws3YieldCurves <- sim$ws3YieldCurves
record$cohortData <- sim$cohortData
record$pixelGroupMap <- terra::wrap(sim$pixelGroupMap)
saveRDS(record, file.path(outDir, "runRecord.rds"))
message("runSeeded: finished ", runName, " in ",
        format(round(difftime(record$end, record$start, units = "mins"), 1)))
