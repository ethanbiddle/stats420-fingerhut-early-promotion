# =============================================================================
# 03_check_interventional_data.R
# The project handout notes the export might contain an intervention in which
# a promotion was given to everyone. This script looks for such a day.
#
# Output:
#   output/tables/promotion_coverage_by_day.csv  (one row per day)
#   output/tables/promotion_coverage_top_days.csv (days with highest coverage)
#   output/promotion_coverage_by_day.png
# =============================================================================

source(file.path(if (basename(getwd()) == "R") ".." else ".", "R", "00_config.R"))

coverage <- DBI::dbGetQuery(con, read_sql("promotion_coverage_by_day.sql"))
coverage$event_date <- as.Date(coverage$day_num, origin = "1970-01-01")

save_table(coverage, "promotion_coverage_by_day")

# Days with the highest share of active journeys promoted, restricted to days
# with a meaningful number of promoted journeys
top_days <- coverage %>%
  filter(journeys_promoted >= 1000) %>%
  arrange(desc(percent_of_active_journeys_promoted)) %>%
  head(20)

print(top_days)
save_table(top_days, "promotion_coverage_top_days")

summary(coverage$percent_of_active_journeys_promoted)

coverage_plot <- ggplot(coverage,
                        aes(event_date, percent_of_active_journeys_promoted)) +
  geom_line(linewidth = 0.3) +
  labs(x = "Date (UTC)",
       y = "% of journeys with an event that day that were promoted",
       title = "Daily promotion coverage") +
  theme_minimal()

ggsave(file.path(output_dir, "promotion_coverage_by_day.png"),
       coverage_plot, width = 8, height = 3.5, dpi = 200)

# Interpretation guide:
# If no day approaches full coverage among active journeys, the data contain
# no blanket-promotion intervention that could be used as interventional data,
# and the analysis must rely on observational adjustment (scripts 06-09).
