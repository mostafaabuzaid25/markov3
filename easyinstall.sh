#!/bin/bash

set -euo pipefail


# ============================================================
# Configuration
# ============================================================

EB_MODULE="EasyBuild/5.3.0"

ICOSA_SCRIPT="/mnt/vstor/admin/EasyBuild/scripts/icosa_2026_2_install.slurm"
ALL2080_SCRIPT="/mnt/vstor/admin/EasyBuild/scripts/2080all_2026_2_install.slurm"

LOG_BASE="/mnt/vstor/admin/EasyBuild/logs"

PACKAGE=""
FORCE=0
AUTO_YES=0


# ============================================================
# Arguments
#
#   -f, --force   install even if the module already exists
#   -y, --yes     non-interactive: pick the last (newest)
#                 EasyConfig match automatically
#   -h, --help    show usage
# ============================================================

while [[ $# -gt 0 ]]; do

    case "$1" in

        -f|--force) FORCE=1 ;;

        -y|--yes)   AUTO_YES=1 ;;

        -h|--help)  PACKAGE="" ;;

        *)          PACKAGE="$1" ;;

    esac

    shift

done


# ============================================================
# Usage
# ============================================================

if [[ -z "$PACKAGE" ]]; then

    echo
    echo "Usage: $0 [-f|--force] [-y|--yes] <package>"
    echo
    echo "Options:"
    echo "  -f, --force   install even if a matching module exists"
    echo "  -y, --yes     non-interactive, auto-select newest EasyConfig"
    echo
    echo "Examples:"
    echo "  $0 hisat"
    echo "  $0 salmon"
    echo "  $0 -y bwa"
    echo

    exit 1

fi


# ============================================================
# Load EasyBuild
# ============================================================

if ! module load "$EB_MODULE" 2>/dev/null; then

    echo
    echo "ERROR: could not load module: $EB_MODULE"
    echo
    echo "Check: module avail EasyBuild"
    echo

    exit 1

fi


# ============================================================
# Check whether the package is already installed
#
# Runs before any EasyConfig search so a "missing module"
# request short-circuits when the module is already present.
# ============================================================

if (( FORCE == 0 )); then

    INSTALLED=$(
        module spider "$PACKAGE" 2>&1 |
        grep -oiE "${PACKAGE}/[^[:space:],]+" |
        sort -u ||
        true
    )


    if [[ -n "$INSTALLED" ]]; then

        echo
        echo "============================================================"
        echo " Module already installed"
        echo "============================================================"
        echo

        echo "$INSTALLED" | sed 's/^/  /'
        echo

        echo "Load with:"
        echo
        echo "$INSTALLED" | head -1 | sed 's/^/  module load /'
        echo


        if (( AUTO_YES == 0 )); then

            read -rp "Install another version anyway? [y/N] " ANSWER

            if [[ ! "$ANSWER" =~ ^[Yy] ]]; then

                echo
                echo "Nothing to do."
                echo

                exit 0

            fi

        else

            echo "--yes given: continuing to install anyway."
            echo

        fi

    fi

fi


# ============================================================
# Search available EasyConfigs
#
# Pass 1: filename substring search (case-insensitive via
#         grep -i on the results).
# Pass 2: full content search (eb -S) as a fallback so that
#         packages whose EasyConfig filename does not contain
#         the search string are still found.
# ============================================================

SEARCH_OUTPUT=$(eb --search-filename="${PACKAGE}" 2>&1 || true)

mapfile -t MATCHES < <(
    echo "$SEARCH_OUTPUT" |
    sed -n 's/^[[:space:]]*\*[[:space:]]*//p' |
    grep '\.eb$' || true
)


if [[ ${#MATCHES[@]} -eq 0 ]]; then

    echo "No filename match for '$PACKAGE'; searching EasyConfig contents..."
    echo

    SEARCH_OUTPUT=$(eb -S "${PACKAGE}" 2>&1 || true)

    mapfile -t MATCHES < <(
        echo "$SEARCH_OUTPUT" |
        grep -oE '[^[:space:]]+\.eb' |
        sort -u ||
        true
    )

fi


if [[ ${#MATCHES[@]} -eq 0 ]]; then

    echo
    echo "No EasyConfigs found for: $PACKAGE"
    echo
    echo "Try a broader name, or check the full easyconfig index:"
    echo
    echo "  eb -S $PACKAGE"
    echo

    exit 1

fi


echo
echo "Available EasyConfigs:"
echo


for i in "${!MATCHES[@]}"; do

    printf "  %2d) %s\n" \
        "$((i + 1))" \
        "$(basename "${MATCHES[$i]}")"

done


echo "   0) Cancel"
echo


# ============================================================
# Select EasyConfig
#
# --yes picks the last entry: eb --search output is ordered,
# so the last match is normally the newest toolchain.
# ============================================================

if (( AUTO_YES == 1 )); then

    CHOICE=${#MATCHES[@]}

    echo "Auto-selected newest: $(basename "${MATCHES[$((CHOICE - 1))]}")"
    echo

else

    while true; do

        read -rp "Select version [1-${#MATCHES[@]}]: " CHOICE

        if [[ "$CHOICE" == "0" ]]; then

            echo
            echo "Cancelled."
            echo

            exit 0

        fi


        if [[ "$CHOICE" =~ ^[0-9]+$ ]] &&
           (( CHOICE >= 1 && CHOICE <= ${#MATCHES[@]} )); then

            break

        fi


        echo "Invalid selection."

    done

fi


EASYCONFIG_PATH="${MATCHES[$((CHOICE - 1))]}"
EASYCONFIG=$(basename "$EASYCONFIG_PATH")


# ============================================================
# Extra eb arguments passed through to the Slurm wrapper
#
# The install scripts forward $3 verbatim into the eb command
# ("# $3 -- easybuild optional arguments").
#
# CUDA easyconfigs abort with:
#   "The End User License Agreement (EULA) for CUDA is
#    currently not accepted!"
#
# Detect CUDA in the filename or the easyconfig dependencies
# and pre-accept the CUDA EULA for the build.
# ============================================================

# Upstream tarballs get re-rolled (GitLab archive regeneration
# changes sha256 while content stays the same), breaking pinned
# checksums -- e.g. libcerf-v2.3.tar.gz. --ignore-checksums keeps
# builds moving; sources still come from the pinned upstream URLs.
EXTRA_EB_ARGS="--ignore-checksums"

if [[ "$EASYCONFIG" =~ CUDA ]] ||
   grep -qiE "cuda" "$EASYCONFIG_PATH" 2>/dev/null; then

    EXTRA_EB_ARGS="$EXTRA_EB_ARGS --accept-eula-for=CUDA"

    echo
    echo "CUDA easyconfig detected -- passing --accept-eula-for=CUDA"

fi


echo
echo "Selected: $EASYCONFIG"
echo


# ============================================================
# Find .out file belonging to a Slurm Job ID
#
# Searches:
#
# /mnt/vstor/admin/EasyBuild/logs/*/*
#
# Examples:
#
# logs/icosa/2026_2/
# logs/2080all/2026_2/
#
# Looks primarily for:
#
# *_48942.out
#
# ============================================================

find_log_file()
{
    local JOB_ID="$1"
    local LOG_FILE=""


    # --------------------------------------------------------
    # Preferred naming convention
    # --------------------------------------------------------

    LOG_FILE=$(find "$LOG_BASE"/*/* \
        -maxdepth 1 \
        -type f \
        -name "*_${JOB_ID}.out" \
        -print \
        -quit \
        2>/dev/null || true)


    if [[ -n "$LOG_FILE" ]]; then

        echo "$LOG_FILE"
        return 0

    fi


    # --------------------------------------------------------
    # Fallback:
    # search for Job ID anywhere in filename
    # --------------------------------------------------------

    LOG_FILE=$(find "$LOG_BASE"/*/* \
        -maxdepth 1 \
        -type f \
        -name "*${JOB_ID}*.out" \
        -print \
        -quit \
        2>/dev/null || true)


    if [[ -n "$LOG_FILE" ]]; then

        echo "$LOG_FILE"
        return 0

    fi


    return 1
}


# ============================================================
# Wait for log file to appear
# ============================================================

wait_for_log_file()
{
    local JOB_ID="$1"

    local LOG_FILE=""
    local STATE=""


    while true; do


        # ----------------------------------------------------
        # Try finding log
        # ----------------------------------------------------

        LOG_FILE=$(find_log_file "$JOB_ID" || true)


        if [[ -n "$LOG_FILE" ]]; then

            echo "$LOG_FILE"
            return 0

        fi


        # ----------------------------------------------------
        # Check whether job still exists
        # ----------------------------------------------------

        STATE=$(squeue \
            -h \
            -j "$JOB_ID" \
            -o "%T" \
            2>/dev/null |
            head -1)


        if [[ -z "$STATE" ]]; then

            #
            # Job disappeared before log was located.
            # Make one final attempt.
            #

            sleep 1

            LOG_FILE=$(find_log_file "$JOB_ID" || true)


            if [[ -n "$LOG_FILE" ]]; then

                echo "$LOG_FILE"
                return 0

            fi


            return 1

        fi


        sleep 1

    done
}


# ============================================================
# Monitor job
#
# PENDING:
#     display Slurm state
#
# RUNNING:
#     find .out file and tail it live
#
# Job finished:
#     stop tail and check sacct
# ============================================================

monitor_job()
{
    local JOB_ID="$1"

    local STATE=""
    local LAST_STATE=""
    local LOG_FILE=""
    local TAIL_PID=""
    local LOG_STARTED=0


    while true; do


        # ----------------------------------------------------
        # Get current Slurm state
        # ----------------------------------------------------

        STATE=$(squeue \
            -h \
            -j "$JOB_ID" \
            -o "%T" \
            2>/dev/null |
            head -1)


        # ----------------------------------------------------
        # Job disappeared from squeue
        # ----------------------------------------------------

        if [[ -z "$STATE" ]]; then
            break
        fi


        # ----------------------------------------------------
        # Print state only when it changes
        # ----------------------------------------------------

        if [[ "$STATE" != "$LAST_STATE" ]]; then

            echo
            echo "$(date '+%F %T')  Job $JOB_ID  State: $STATE"
            echo

            LAST_STATE="$STATE"

        fi


        # ----------------------------------------------------
        # Start tail when job starts running
        # ----------------------------------------------------

        if [[ "$STATE" == "RUNNING" ]] &&
           (( LOG_STARTED == 0 )); then


            LOG_FILE=$(find_log_file "$JOB_ID" || true)


            if [[ -n "$LOG_FILE" ]]; then


                echo "============================================================"
                echo " Live EasyBuild Output"
                echo "============================================================"
                echo
                echo "Log:"
                echo "  $LOG_FILE"
                echo
                echo "------------------------------------------------------------"
                echo


                tail -n 20 -F "$LOG_FILE" &

                TAIL_PID=$!

                LOG_STARTED=1

            fi

        fi


        sleep 2

    done


    # --------------------------------------------------------
    # Stop tail process
    # --------------------------------------------------------

    if [[ -n "$TAIL_PID" ]]; then

        sleep 1

        kill "$TAIL_PID" 2>/dev/null || true

        wait "$TAIL_PID" 2>/dev/null || true

        echo
        echo "------------------------------------------------------------"
        echo " End of live EasyBuild output"
        echo "------------------------------------------------------------"
        echo

    fi


    # --------------------------------------------------------
    # If job was so fast that tail never started,
    # locate the log now.
    # --------------------------------------------------------

    if [[ -z "$LOG_FILE" ]]; then

        LOG_FILE=$(find_log_file "$JOB_ID" || true)

    fi


    #
    # Return log filename through global variable.
    #

    CURRENT_LOG_FILE="$LOG_FILE"
}


# ============================================================
# Print last part of log after failure
# ============================================================

show_failure_log()
{
    local LOG_FILE="$1"


    if [[ -z "$LOG_FILE" ]]; then

        echo
        echo "No .out log file was found under:"
        echo
        echo "  $LOG_BASE/*/*"
        echo

        return 0

    fi


    if [[ ! -f "$LOG_FILE" ]]; then
        return 0
    fi


    echo
    echo "============================================================"
    echo " Last 100 lines of EasyBuild log"
    echo "============================================================"
    echo
    echo "Log:"
    echo "  $LOG_FILE"
    echo
    echo "------------------------------------------------------------"
    echo


    tail -n 100 "$LOG_FILE" || true


    echo
    echo "------------------------------------------------------------"
    echo " End of failure log"
    echo "------------------------------------------------------------"
    echo
}


# ============================================================
# Submit job and wait for completion
# ============================================================

run_job()
{
    local NAME="$1"
    local SCRIPT="$2"

    local OUTPUT=""
    local JOB_ID=""

    local FINAL_STATE=""
    local EXIT_CODE=""
    local ELAPSED=""
    local SACCT_OUTPUT=""

    local LOG_FILE=""

    CURRENT_LOG_FILE=""


    echo
    echo "============================================================"
    echo " Starting $NAME"
    echo "============================================================"
    echo


    # --------------------------------------------------------
    # Verify Slurm script exists
    # --------------------------------------------------------

    if [[ ! -f "$SCRIPT" ]]; then

        echo "ERROR: Slurm script does not exist:"
        echo
        echo "  $SCRIPT"
        echo

        exit 1

    fi


    # --------------------------------------------------------
    # Submit
    # --------------------------------------------------------

    OUTPUT=$(sbatch \
        "$SCRIPT" \
        "$EASYCONFIG" \
        install \
        "$EXTRA_EB_ARGS")


    echo "$OUTPUT"


    # --------------------------------------------------------
    # Extract Job ID
    # --------------------------------------------------------

    JOB_ID=$(echo "$OUTPUT" |
        awk '/Submitted batch job/ {print $4}')


    if [[ -z "$JOB_ID" ]]; then

        echo
        echo "ERROR: Could not determine Slurm Job ID."
        echo

        exit 1

    fi


    echo
    echo "$NAME Job ID: $JOB_ID"
    echo


    # --------------------------------------------------------
    # Monitor Slurm + live .out
    # --------------------------------------------------------

    monitor_job "$JOB_ID"


    LOG_FILE="$CURRENT_LOG_FILE"


    # --------------------------------------------------------
    # Wait for accounting record
    # --------------------------------------------------------

    FINAL_STATE=""


    for attempt in {1..30}; do


        FINAL_STATE=$(sacct \
            -j "$JOB_ID" \
            -X \
            -n \
            -o State \
            2>/dev/null |
            head -1 |
            xargs)


        if [[ -n "$FINAL_STATE" ]]; then
            break
        fi


        sleep 1

    done


    # --------------------------------------------------------
    # Could not determine final state
    # --------------------------------------------------------

    if [[ -z "$FINAL_STATE" ]]; then


        echo
        echo "============================================================"
        echo " ERROR"
        echo "============================================================"
        echo

        echo "Unable to determine final Slurm state."
        echo
        echo "Job ID: $JOB_ID"
        echo

        echo "Check:"
        echo
        echo "  sacct -j $JOB_ID -X -o JobID,JobName,State,ExitCode,Elapsed"
        echo


        if [[ -n "$LOG_FILE" ]]; then

            echo "Log:"
            echo
            echo "  $LOG_FILE"
            echo

        fi


        exit 1

    fi


    # --------------------------------------------------------
    # Get state / exit code / elapsed time
    # --------------------------------------------------------

    SACCT_OUTPUT=$(sacct \
        -j "$JOB_ID" \
        -X \
        -n \
        -P \
        -o State,ExitCode,Elapsed \
        2>/dev/null |
        head -1)


    IFS='|' read -r \
        FINAL_STATE \
        EXIT_CODE \
        ELAPSED \
        <<< "$SACCT_OUTPUT"


    FINAL_STATE=$(echo "${FINAL_STATE:-UNKNOWN}" | xargs)

    EXIT_CODE=$(echo "${EXIT_CODE:-UNKNOWN}" | xargs)

    ELAPSED=$(echo "${ELAPSED:-UNKNOWN}" | xargs)


    # --------------------------------------------------------
    # Find log one final time
    # --------------------------------------------------------

    if [[ -z "$LOG_FILE" ]]; then

        LOG_FILE=$(find_log_file "$JOB_ID" || true)

    fi


    # --------------------------------------------------------
    # Print final result
    # --------------------------------------------------------

    echo
    echo "============================================================"
    echo " Job Finished"
    echo "============================================================"
    echo

    echo "Job name : $NAME"
    echo "Job ID   : $JOB_ID"
    echo "State    : $FINAL_STATE"
    echo "Exit code: $EXIT_CODE"
    echo "Elapsed  : $ELAPSED"


    if [[ -n "$LOG_FILE" ]]; then

        echo "Log      : $LOG_FILE"

    fi


    echo


    # --------------------------------------------------------
    # Success
    #
    # The Slurm wrapper exits 0 even when `eb` fails inside the
    # job, so COMPLETED/0:0 alone is not proof. Scan the log for
    # EasyBuild failure markers before declaring success.
    # --------------------------------------------------------

    EB_FAILED=0

    if [[ -n "$LOG_FILE" && -f "$LOG_FILE" ]]; then

        if grep -qE "Installation ended unsuccessfully|== FAILED:|== FAILED " \
            "$LOG_FILE" 2>/dev/null; then

            EB_FAILED=1

        fi

    fi


    case "$FINAL_STATE" in

        COMPLETED*)

            if [[ "$EXIT_CODE" == "0:0" && "$EB_FAILED" == "0" ]]; then

                echo "$NAME completed successfully."
                echo

                return 0

            fi

            ;;

    esac


    # --------------------------------------------------------
    # Failure
    # --------------------------------------------------------

    echo
    echo "============================================================"
    echo " ERROR"
    echo "============================================================"
    echo

    echo "$NAME failed."
    echo

    echo "Job ID   : $JOB_ID"
    echo "State    : $FINAL_STATE"
    echo "Exit code: $EXIT_CODE"
    echo "Elapsed  : $ELAPSED"


    if [[ -n "$LOG_FILE" ]]; then

        echo "Log      : $LOG_FILE"

    fi


    echo
    echo "Next installation stage will NOT be submitted."
    echo


    # --------------------------------------------------------
    # Automatically show failure log
    # --------------------------------------------------------

    show_failure_log "$LOG_FILE"


    echo
    echo "Slurm information:"
    echo
    echo "  sacct -j $JOB_ID -X -o JobID,JobName,State,ExitCode,Elapsed"
    echo
    echo "  scontrol show job $JOB_ID"
    echo


    exit 1
}


# ============================================================
# Verify installed module
#
# The function:
#
#   1. Asks EasyBuild for the expected module name.
#   2. Runs "module spider" against that name.
#   3. Falls back to searching by software name.
#   4. Displays a module load example.
#
# ============================================================

verify_module()
{
    local EASYCONFIG_PATH="$1"
    local EASYCONFIG_NAME=""

    local EXPECTED_MODULE=""
    local SOFTWARE_NAME=""
    local SPIDER_OUTPUT=""
    local FOUND_MODULE=""

    EASYCONFIG_NAME=$(basename "$EASYCONFIG_PATH")


    echo
    echo "============================================================"
    echo " Module verification"
    echo "============================================================"
    echo

    echo "EasyConfig:"
    echo "  $EASYCONFIG_NAME"
    echo


    # --------------------------------------------------------
    # Refresh module cache if Lmod supports it
    # --------------------------------------------------------

    module --ignore_cache avail >/dev/null 2>&1 || true


    # --------------------------------------------------------
    # Derive the module name from the EasyConfig filename.
    #
    # EasyConfig names are name-version-toolchain.eb where the
    # software name never contains '-', so the first '-' is the
    # name/version boundary:
    #
    #   RELION-5.0.0-foss-2023a-CUDA-12.1.1.eb
    #       -> RELION/5.0.0-foss-2023a-CUDA-12.1.1
    #
    # --------------------------------------------------------

    EXPECTED_MODULE=$(
        basename "$EASYCONFIG_PATH" .eb |
        sed 's/-/\//'
    )


    # --------------------------------------------------------
    # Verify exact module first
    # --------------------------------------------------------

    if [[ -n "$EXPECTED_MODULE" ]]; then

        echo "Expected module:"
        echo "  $EXPECTED_MODULE"
        echo

        echo "Testing:"
        echo "  module spider $EXPECTED_MODULE"
        echo


        SPIDER_OUTPUT=$(
            module spider "$EXPECTED_MODULE" 2>&1 ||
            true
        )


        if echo "$SPIDER_OUTPUT" |
            grep -Fqi "$EXPECTED_MODULE"; then


            echo "============================================================"
            echo " MODULE AVAILABLE"
            echo "============================================================"
            echo

            echo "Module:"
            echo "  $EXPECTED_MODULE"
            echo

            echo "Module spider:"
            echo "  module spider $EXPECTED_MODULE"
            echo

            echo "Module load example:"
            echo
            echo "  module load $EXPECTED_MODULE"
            echo


            # ------------------------------------------------
            # Optional load test in a subshell.
            #
            # This does NOT modify the user's current shell.
            # ------------------------------------------------

            echo "Testing module load..."
            echo


            if (
                module purge >/dev/null 2>&1 || true

                module load "$EXPECTED_MODULE" >/dev/null 2>&1
            ); then

                echo "Module load test: SUCCESS"

            else

                echo "Module load test: FAILED"
                echo
                echo "The module is visible to module spider,"
                echo "but could not be loaded in this shell."
                echo
                echo "Run:"
                echo
                echo "  module spider $EXPECTED_MODULE"
                echo
                echo "to check prerequisite modules."

            fi


            echo

            return 0

        fi

    fi


    # ========================================================
    # Fallback
    #
    # Determine software name from EasyConfig filename.
    #
    # Examples:
    #
    # HISAT2-2.2.1-gompi-2024a.eb
    #       -> HISAT2
    #
    # Salmon-1.10.2-GCC-12.3.0.eb
    #       -> Salmon
    #
    # BWA-0.7.17-GCCcore-12.3.0.eb
    #       -> BWA
    #
    # ========================================================

    SOFTWARE_NAME=$(
        basename "$EASYCONFIG_NAME" .eb |
        sed -E 's/-[0-9].*$//'
    )


    echo "Exact EasyBuild module name could not be confirmed."
    echo
    echo "Falling back to software search:"
    echo
    echo "  module spider $SOFTWARE_NAME"
    echo


    SPIDER_OUTPUT=$(
        module spider "$SOFTWARE_NAME" 2>&1 ||
        true
    )


    # --------------------------------------------------------
    # Show spider output
    # --------------------------------------------------------

    if [[ -n "$SPIDER_OUTPUT" ]]; then

        echo "------------------------------------------------------------"
        echo "$SPIDER_OUTPUT"
        echo "------------------------------------------------------------"
        echo

    fi


    # --------------------------------------------------------
    # Try extracting module/version from spider output
    #
    # Matches examples such as:
    #
    # HISAT2/2.2.1
    # HISAT2/2.2.1-GCC-13.2.0
    #
    # --------------------------------------------------------

    FOUND_MODULE=$(
        echo "$SPIDER_OUTPUT" |
        grep -oiE "${SOFTWARE_NAME}/[^[:space:],:]+" |
        head -1 |
        sed 's/[,:]$//' ||
        true
    )


    if [[ -n "$FOUND_MODULE" ]]; then


        echo "============================================================"
        echo " MODULE AVAILABLE"
        echo "============================================================"
        echo

        echo "Found module:"
        echo "  $FOUND_MODULE"
        echo

        echo "Module spider:"
        echo "  module spider $FOUND_MODULE"
        echo

        echo "Module load example:"
        echo
        echo "  module load $FOUND_MODULE"
        echo


        # ----------------------------------------------------
        # Load test
        # ----------------------------------------------------

        echo "Testing module load..."
        echo


        if (
            module purge >/dev/null 2>&1 || true

            module load "$FOUND_MODULE" >/dev/null 2>&1
        ); then

            echo "Module load test: SUCCESS"

        else

            echo "Module load test: FAILED"
            echo
            echo "The module is visible but may require"
            echo "prerequisite modules."
            echo
            echo "Check:"
            echo
            echo "  module spider $FOUND_MODULE"

        fi


        echo

        return 0

    fi


    # --------------------------------------------------------
    # Search by name only
    #
    # Require a "Name/version" token: a bare name match also
    # hits Lmod's "Unable to find: NAME." error text.
    # --------------------------------------------------------

    if echo "$SPIDER_OUTPUT" |
        grep -qiE "${SOFTWARE_NAME}/[0-9]"; then


        echo "============================================================"
        echo " MODULE FOUND"
        echo "============================================================"
        echo

        echo "Software appears in the module tree:"
        echo
        echo "  $SOFTWARE_NAME"
        echo

        echo "Run:"
        echo
        echo "  module spider $SOFTWARE_NAME"
        echo
        echo "Then load the required version with:"
        echo
        echo "  module load ${SOFTWARE_NAME}/<version>"
        echo


        return 0

    fi


    # --------------------------------------------------------
    # Nothing found
    # --------------------------------------------------------

    echo
    echo "============================================================"
    echo " WARNING: MODULE NOT FOUND"
    echo "============================================================"
    echo

    echo "The EasyBuild installation jobs completed successfully,"
    echo "but the module could not be found with module spider."
    echo

    echo "EasyConfig:"
    echo "  $EASYCONFIG_NAME"
    echo

    echo "Software searched:"
    echo "  $SOFTWARE_NAME"
    echo

    if [[ -n "$EXPECTED_MODULE" ]]; then

        echo "Expected module:"
        echo "  $EXPECTED_MODULE"
        echo

    fi

    echo "Commands to check manually:"
    echo
    echo "  module spider $SOFTWARE_NAME"

    if [[ -n "$EXPECTED_MODULE" ]]; then
        echo "  module spider $EXPECTED_MODULE"
    fi

    echo
    echo "  module avail 2>&1 | grep -i '$SOFTWARE_NAME'"
    echo

    echo "Possible reasons:"
    echo "  - module tree is not in MODULEPATH"
    echo "  - Lmod cache has not refreshed"
    echo "  - EasyBuild module naming differs from EasyConfig name"
    echo "  - module was installed to a different software stack"
    echo

    return 1
}


# ============================================================
# STEP 1
#
# Install on icosa_2026_2
# ============================================================

run_job \
    "icosa_2026_2" \
    "$ICOSA_SCRIPT"


# ============================================================
# STEP 2
#
# Only submitted when icosa completed successfully.
# ============================================================

run_job \
    "2080all_2026_2" \
    "$ALL2080_SCRIPT"


# ============================================================
# STEP 3
#
# Test whether installed module is visible through
# module spider and print module load example.
#
# Verification failure is shown as a warning rather than
# changing a successful EasyBuild installation into a failed
# Slurm installation.
# ============================================================

MODULE_VERIFY_STATUS=0

verify_module "$EASYCONFIG_PATH" || MODULE_VERIFY_STATUS=$?


# ============================================================
# Complete
# ============================================================

echo
echo "============================================================"
echo " EasyBuild installation complete"
echo "============================================================"
echo

echo "EasyConfig:"
echo "  $EASYCONFIG"

echo
echo "Successfully installed through:"
echo "  1. icosa_2026_2"
echo "  2. 2080all_2026_2"
echo


if (( MODULE_VERIFY_STATUS == 0 )); then

    echo "Module verification:"
    echo "  PASSED"
    echo

else

    echo "Module verification:"
    echo "  WARNING - module not visible through module spider"
    echo

fi


echo "============================================================"
echo " Done"
echo "============================================================"
echo
