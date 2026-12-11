# surveyBurden hex logo: a survey that branches into a longer and a shorter route,
# both ending at a clock (burden measured as time). Sister design to the surveyQC logo.
# Run from the package root: Rscript data-raw/make_logo.R  -> man/figures/logo.png
library(grid)
png("man/figures/logo.png", width = 518, height = 600, res = 144, bg = "transparent")
grid.newpage()
pushViewport(viewport(xscale = c(-1, 1), yscale = c(-1.1547, 1.1547)))
angle <- seq(90, 450, by = 60) * pi / 180
hex <- function(r) list(x = r * cos(angle), y = r * sin(angle))
grid.polygon(hex(0.99)$x, hex(0.99)$y * 1.1547, default.units = "native", gp = gpar(fill = "#3FB8AF", col = NA))
grid.polygon(hex(0.93)$x, hex(0.93)$y * 1.1547, default.units = "native", gp = gpar(fill = "#2B2A5C", col = NA))
line <- gpar(col = "#A9A8D4", lwd = 5, lineend = "round")
box <- function(x, y, fill = "#FFFFFF") grid.roundrect(x, y, width = 0.16, height = 0.16, default.units = "native",
                                                       r = unit(0.15, "snpc"), gp = gpar(fill = fill, col = NA))
# Routes: start -> Q1 -> upper (Q2, Q3) or lower (Q4) -> clock
grid.lines(c(-0.62, -0.36), c(0.12, 0.12), default.units = "native", gp = line)
grid.lines(c(-0.36, -0.2, -0.04, 0.16, 0.30, 0.42), c(0.12, 0.42, 0.42, 0.42, 0.42, 0.12), default.units = "native", gp = line)
grid.lines(c(-0.36, -0.2, 0.06, 0.30, 0.42), c(0.12, -0.18, -0.18, -0.18, 0.12), default.units = "native", gp = line)
grid.circle(-0.66, 0.12, r = 0.05, default.units = "native", gp = gpar(fill = "#A9A8D4", col = NA))
box(-0.36, 0.12); box(-0.04, 0.42); box(0.20, 0.42); box(0.06, -0.18, "#F2B134")
# Clock: burden as time
grid.circle(0.50, 0.12, r = 0.17, default.units = "native", gp = gpar(fill = "#3FB8AF", col = NA))
hand <- gpar(col = "#FFFFFF", lwd = 6, lineend = "round")
grid.lines(c(0.50, 0.50), c(0.12, 0.22), default.units = "native", gp = hand)
grid.lines(c(0.50, 0.58), c(0.12, 0.08), default.units = "native", gp = hand)
grid.text("surveyBurden", 0, -0.66, default.units = "native", gp = gpar(col = "#FFFFFF", fontsize = 21, fontface = "bold"))
dev.off()
