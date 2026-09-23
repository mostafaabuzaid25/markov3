# Every R package the app sources must be present. %files enumerations
# of the shared runtime lib have returned partial listings under Lustre
# load (janitor was skipped once) — fail the build instead of shipping
# an app that dies at library() time.
# snakecase is a janitor dep (also enumeration-invisible on the nodes).
for p in colourpicker data.table dplyr DT edgeR ggplot2 ggthemes ggvis \
         gplots heatmaply janitor snakecase limma markdown NMF pheatmap \
         plotly RColorBrewer readr reshape2 scales shiny shinyBS tidyr; do
    test -d "/opt/rshiny/lib/R/library/$p" \
        || { echo "FATAL: R package $p missing from /opt/rshiny/lib/R/library" >&2; exit 1; }
done
