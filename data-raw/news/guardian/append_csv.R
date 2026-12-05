# Install packages if you don't have them: install.packages(c("dplyr", "readr", "purrr"))
library(dplyr)
library(readr)
library(purrr)

append_csv_files <- function(folder_path, output_filename) {
  # 1. Get a list of all .csv files in the specified directory
  file_list <- list.files(path = folder_path, pattern = "\\.csv$", full.names = TRUE)

  if(length(file_list) == 0) {
    stop("No .csv files found in the specified directory.")
  }

  # 2. Read and combine all files
  # We use read_csv2() because your sample data is separated by semicolons
  combined_data <- file_list %>%
    map_dfr(~read_csv2(.x, show_col_types = FALSE))

  # 3. Write the combined data to a new file (this inherently writes only one header)
  write_csv2(combined_data, output_filename)

  message(sprintf("Successfully combined %d files into '%s'.", length(file_list), output_filename))

  # Return the data frame invisibly in case you want to use it immediately in R
  return(invisible(combined_data))
}

# How to use it:
# my_data <- append_csv_files("path/to/your/folder", "combined_output.csv")
