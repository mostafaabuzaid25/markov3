#!/bin/bash
# post.sh pass 6 for rshiny.sif — last-mile deps:
# proj4 needs system proj (CRB or conda), QUBIC needs C++14,
# biclust/ggalt from CRAN Archive, pavian via GitHub, idepGolem local.
set -x
# UTF-8 locale needed for packages with multibyte chars in R sources (idepGolem)
export LC_ALL=C.UTF-8 LANG=C.UTF-8
export R_LIBS_SITE=/opt/rshiny/lib/R/library
export PATH=/opt/rshiny/bin:/opt/mamba/bin:$PATH
LIB=/opt/rshiny/lib/R/library
CRANBIN="https://packagemanager.posit.co/cran/__linux__/rhel9/latest"
CRANSRC="https://packagemanager.posit.co/cran/latest"

# proj for the proj4 R package: CRB first, conda-forge fallback
dnf -y install -q gcc-c++ libstdc++-devel proj-devel pkgconfig 2>/dev/null || \
dnf -y install -q --enablerepo=crb proj-devel pkgconfig 2>/dev/null || {
    /opt/mamba/bin/micromamba install -y -p /opt/rshiny -c conda-forge \
        proj pkg-config && export PKG_CONFIG_PATH=/opt/rshiny/lib/pkgconfig; }
which pkg-config || true

# conda's ld only searches /opt/rshiny/lib — bridge dnf-installed proj in
mkdir -p /opt/rshiny/lib/pkgconfig
ln -sf /usr/lib64/libproj*.so* /opt/rshiny/lib/ 2>/dev/null
ln -sf /usr/include/proj*.h /usr/include/proj /opt/rshiny/include/ 2>/dev/null
ln -sf /usr/lib64/pkgconfig/proj.pc /opt/rshiny/lib/pkgconfig/ 2>/dev/null
ls /opt/rshiny/lib/libproj.so && echo "proj linked into env"

# QUBIC (and others) compile C++ with RcppArmadillo which needs C++14
mkdir -p /root/.R
printf 'CXX_STD = CXX14\nCXX14STD = -std=gnu++14\nCXX11STD = -std=gnu++14\n' > /root/.R/Makevars

# CRAN pkgs (binary first, source fallback)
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

# CRAN-Archived pkgs
/opt/rshiny/bin/Rscript -e 'options(warn=1, Ncpus=4);
    arc <- c("https://cran.r-project.org/src/contrib/Archive/biclust/biclust_2.0.3.1.tar.gz",
             "https://cran.r-project.org/src/contrib/Archive/ggalt/ggalt_0.4.0.tar.gz");
    install.packages(arc, repos=NULL, type="source", lib="'$LIB'")' \
    || echo "WARN: archive pass failed"

# Bioconductor leftovers
/opt/rshiny/bin/Rscript -e 'options(warn=1, Ncpus=4);
    BiocManager::install(c("QUBIC","WGCNA"), lib="'$LIB'",
        update=FALSE, ask=FALSE)' || echo "WARN: BiocManager pass failed"

# pavian (removed from CRAN -> GitHub)
/opt/rshiny/bin/Rscript -e 'remotes::install_github("fbreitwieser/pavian",
    lib="'$LIB'", upgrade="never")' || echo "WARN: pavian failed"

# idepGolem from baked source
/opt/rshiny/bin/Rscript -e 'remotes::install_local("/opt/apps/idep",
    lib="'$LIB'", upgrade="never", repos="'$CRANBIN'")' || \
    echo "WARN: idepGolem install failed"

# verification gate
/opt/rshiny/bin/Rscript -e 'for (p in c("shiny","radiant","pavian",
    "idepGolem","iSEE","shinyMethyl","DESeq2","GSVA","QUBIC","WGCNA",
    "biclust","ggalt","proj4")) {
    cat(p, ":", requireNamespace(p, quietly=TRUE), "\n")}'
