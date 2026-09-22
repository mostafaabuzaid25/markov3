#!/bin/bash
# post.sh pass 3 for rshiny.sif — fills the last gaps:
# gridExtra/SnowballC (correct case), biclust+ggalt (CRAN Archive),
# pavian (GitHub), QUBIC/WGCNA (BiocManager), then idepGolem.
set -x
dnf -y install -q proj-devel pkgconfig && dnf clean all
export R_LIBS_SITE=/opt/rshiny/lib/R/library
export PATH=/opt/rshiny/bin:$PATH
LIB=/opt/rshiny/lib/R/library
CRANBIN="https://packagemanager.posit.co/cran/__linux__/rhel9/latest"
CRANSRC="https://packagemanager.posit.co/cran/latest"

# 1. still-missing CRAN pkgs (binary first, source fallback)
/opt/rshiny/bin/Rscript -e 'options(warn=1, Ncpus=4);
    need <- c("gridExtra","SnowballC","tidytext","mnormt","psych",
              "polycor","randomizr","AlgDesign","flexclust","additivityTests",
              "ash","maps","extrafont","proj4");
    have <- rownames(installed.packages(lib.loc="'$LIB'"));
    miss <- setdiff(need, have);
    if (length(miss)) install.packages(miss, repos="'$CRANBIN'", lib="'$LIB'");
    have <- rownames(installed.packages(lib.loc="'$LIB'"));
    miss <- setdiff(need, have);
    if (length(miss)) install.packages(miss, repos="'$CRANSRC'", lib="'$LIB'")' \
    || echo "WARN: CRAN pass had failures"

# 2. CRAN-Archived pkgs (removed from current CRAN)
/opt/rshiny/bin/Rscript -e 'options(warn=1, Ncpus=4);
    arc <- c("https://cran.r-project.org/src/contrib/Archive/biclust/biclust_2.0.3.1.tar.gz",
             "https://cran.r-project.org/src/contrib/Archive/ggalt/ggalt_0.4.0.tar.gz");
    install.packages(arc, repos=NULL, type="source", lib="'$LIB'")' \
    || echo "WARN: archive pass failed"

# 3. Bioconductor leftovers
/opt/rshiny/bin/Rscript -e 'options(warn=1, Ncpus=4);
    BiocManager::install(c("QUBIC","WGCNA"), lib="'$LIB'",
        update=FALSE, ask=FALSE)' || echo "WARN: BiocManager pass failed"

# 4. pavian (removed from CRAN entirely -> GitHub)
/opt/rshiny/bin/Rscript -e 'remotes::install_github("fbreitwieser/pavian",
    lib="'$LIB'", upgrade="never")' || echo "WARN: pavian failed"

# 5. idepGolem from baked source
/opt/rshiny/bin/Rscript -e 'remotes::install_local("/opt/apps/idep",
    lib="'$LIB'", upgrade="never", repos="'$CRANBIN'")' || \
    echo "WARN: idepGolem install failed"

# verification gate
/opt/rshiny/bin/Rscript -e 'for (p in c("shiny","radiant","pavian",
    "idepGolem","iSEE","shinyMethyl","DESeq2","GSVA","QUBIC","WGCNA",
    "biclust","ggalt")) {
    cat(p, ":", requireNamespace(p, quietly=TRUE), "\n")}'
