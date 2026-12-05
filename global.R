# Intentionally (almost) empty. Before WorldWrapped became a package, this file sourced R/ by hand,
# which now defines copies of the package's functions in the global environment ("ww_app masks
# WorldWrapped::ww_app()"). Copying this version over an older folder replaces the old global.R with
# this one. app.R loads the package; nothing is needed here. (Excluded from the package build.)
invisible(NULL)
