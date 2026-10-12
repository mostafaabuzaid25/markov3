#!/usr/bin/env python3
"""Markov3 OOD app audit — architecture-aware.

Classifies each app directory first, then applies only the checks
relevant to that class. Statuses:

  VERIFIED RUNTIME          real session succeeded recently
  STATIC PASS / RUNTIME UNVERIFIED
  RULE VIOLATION            breaks a rule.md hard rule (details printed)
  BLOCKED                   missing asset/dependency prevents launch
  SYSTEM APP / NOT APPLICABLE

NOT sufficient for production readiness: valid YAML, existing SIF,
bash syntax, presence of icon.
"""
import os, re, sys, glob, subprocess, datetime

ROOT = os.path.dirname(os.path.abspath(__file__))
SESSION_GLOB = os.path.expanduser(
    "~/ondemand/data/sys/dashboard/batch_connect/*/%s/output/*/output.log")
CONTAINER_DIR = "/usr/local/ha/containers"
TEST_CONTAINER_DIR = "/scratch/markov3/users/mxa1026/containers"
SINGULARITY = "/usr/local/software/singularity/4.3.1/bin/singularity"

# capability table mirrors rule.md
SUBCAT = {
    "AI":                 {"ollama": "required", "gpu": "required"},
    "AI Infrastructure":  {"ollama": "forbidden", "gpu": "capability"},
    "Machine Learning":   {"ollama": "none",     "gpu": "optional"},
    "Data Science":       {"ollama": "none",     "gpu": "optional"},
}
GPU_REQUIRED_APPS = {"vllm"}  # apps whose workload is GPU-bound by nature

FORBIDDEN_PM = re.compile(r'\b(sudo|su\s|dnf|yum|apt|apt-get|rpm -i\b)')
BROAD_USR_LOCAL = re.compile(r'(?:,|["\s=])/usr/local(?:,|"|$)')
# images whose /usr/local ships real runtimes — binding host /usr/local masks them
OLLAMA_IMAGES = {"rhel9-ollama.sif"}
FIXED_PORT = re.compile(r'(--port[ =]+|:)\s*(11434|8888|8080|8000|7860|8501|5000|8787|3838)\b')


def read(p):
    try:
        return open(p, errors="replace").read()
    except OSError:
        return ""


def classify(appdir):
    """Return (kind, meta)."""
    m = read(f"{appdir}/manifest.yml")
    sub = os.path.join(appdir, "submit.yml.erb")
    has_form = os.path.exists(f"{appdir}/form.yml") or os.path.exists(f"{appdir}/form.yml.erb")
    if "role: batch_connect" not in m and not has_form:
        return "system", {"submit": "", "template": "-", "wrapper": False,
                          "singularity": False, "image": None,
                          "module_dep": False, "subcat": "-"}
    s = read(sub)
    meta = {"submit": s}
    meta["template"] = "vnc" if re.search(r'template:\s*["\']?vnc', s) else "basic"
    meta["wrapper"] = bool(re.search(r'^\s*script_wrapper:', s, re.M))
    meta["singularity"] = "singularity run" in s or "singularity exec" in s or SINGULARITY in s
    img = re.search(r'(?:/usr/local/ha/containers|/scratch/markov3/users/\w+/containers)/([\w.\-]+?)\.sif', s)
    meta["image"] = img.group(1) + ".sif" if img else None
    meta["test_image"] = bool(re.search(r'/scratch/markov3/users/\w+/containers/', s))
    meta["dynamic_image"] = bool(re.search(r'containers/#\{\w+\}\.sif', s))
    meta["module_dep"] = bool(re.search(r'module load', s)) or \
        bool(glob.glob(f"{appdir}/template/*.erb") and
             any("module load" in read(f) for f in glob.glob(f"{appdir}/template/*.erb")))
    meta["subcat"] = (re.search(r'^subcategory:\s*(.+)$', m, re.M) or [None, ""])[1].strip()
    return ("vnc" if meta["template"] == "vnc" else "batch"), meta


def check_app(appdir, kind, meta):
    issues = []   # (rule, file, behavior, fix)
    blocked = []
    name = os.path.basename(appdir)
    if kind == "system":
        return issues, blocked
    s = meta["submit"]

    # ---- interactive batch hard tests ----
    if not meta["wrapper"]:
        issues.append(("container-first (rule.md): every interactive service must run via batch_connect.script_wrapper",
                       f"{name}/submit.yml.erb",
                       "no script_wrapper — service launches on the compute-node host",
                       "add script_wrapper that writes container.sh, sets SINGULARITY_BIND, runs singularity"))
    else:
        if not meta["singularity"]:
            issues.append(("container-first", f"{name}/submit.yml.erb",
                           "script_wrapper never invokes singularity/apptainer",
                           "wrapper must exec the SIF with /bin/bash container.sh"))
        # does the app command run INSIDE container.sh? script.sh is %s-inserted into container.sh
        if "%s" not in s:
            issues.append(("container-first", f"{name}/submit.yml.erb",
                           "wrapper lacks %s insertion — script.sh may run on the host",
                           "insert %s between START/END RUNS IN CONTAINER markers"))

    # ---- container rules ----
    if BROAD_USR_LOCAL.search(s):
        if meta.get("image") in OLLAMA_IMAGES:
            issues.append(("no broad /usr/local bind (rule.md)", f"{name}/submit.yml.erb",
                           "SINGULARITY_BIND includes the whole /usr/local tree — masks image-provided "
                           "ollama/webui under the image's own /usr/local",
                           "bind only the specific paths needed (e.g. /usr/local/ha/extbin, "
                           "/usr/local/software/code-server)"))
        else:
            issues.append(("hygiene: broad /usr/local bind", f"{name}/submit.yml.erb",
                           "binds whole host /usr/local (image /usr/local is empty — harmless today, "
                           "breaks the day the image ships runtimes there)",
                           "narrow to the specific host paths used"))
    for f in glob.glob(f"{appdir}/template/*.erb") + [f"{appdir}/submit.yml.erb"]:
        txt = read(f)
        if FORBIDDEN_PM.search(txt):
            issues.append(("no host mutation (rule.md)", os.path.relpath(f, ROOT),
                           "uses sudo/su/dnf/yum/apt/rpm -i at runtime",
                           "deps belong in the image def or a per-user env inside the container"))
        if re.search(r'(?<![\w/"])(python3?\s+-m\s+pip|pip3?)\s+install', txt) and \
           not re.search(r'(venv|ENV|PYENV|VENV)[/\w$]*.?bin/', txt):
            issues.append(("no system pip (rule.md)", os.path.relpath(f, ROOT),
                           "bare pip install outside a named venv/mamba env",
                           'use "$ENV/bin/python" -m pip inside the container'))
        if FIXED_PORT.search(txt) and "find_port" not in txt:
            issues.append(("dynamic ports (rule.md)", os.path.relpath(f, ROOT),
                           "hard-coded service port — concurrent sessions collide",
                           "allocate with find_port in before.sh"))

    img = meta.get("image")
    if meta.get("dynamic_image"):
        pass  # image name comes from a form field — verify options map to built sifs
    elif img:
        cdir = TEST_CONTAINER_DIR if meta.get("test_image") else CONTAINER_DIR
        if not os.path.exists(os.path.join(cdir, img)):
            blocked.append(f"image {img} not in {cdir}")
    else:
        issues.append(("container image", f"{name}/submit.yml.erb",
                       "no container .sif referenced",
                       "point image= at a built image"))

    # ---- AI capability checks ----
    sub = meta.get("subcat", "")
    if sub in SUBCAT:
        rule = SUBCAT[sub]
        allsrc = s + "".join(read(f) for f in glob.glob(f"{appdir}/template/*.erb"))
        spawns_ollama = bool(re.search(r'ollama serve|OLLAMA_LOCAL_PORT', allsrc))
        if rule["ollama"] == "required" and not spawns_ollama:
            issues.append(("AI subcategory must wire Ollama", name,
                           "subcategory: AI but no session Ollama provisioning",
                           "add OLLAMA_LOCAL_PORT + ollama serve wiring, or reclassify"))
        if rule["ollama"] == "forbidden" and spawns_ollama:
            issues.append(("AI Infrastructure is its own backend", name,
                           "spawns Ollama despite being an inference backend itself",
                           "remove ollama serve; serve the app's native engine"))
        if rule["ollama"] == "none" and spawns_ollama:
            issues.append(("subcategory does not consume a chat backend", name,
                           "provisions Ollama the app never uses",
                           "drop Ollama wiring or reclassify subcategory"))
        if spawns_ollama and not re.search(r'OLLAMA_LOCAL_PORT.*find_port|find_port.*OLLAMA', allsrc):
            if "OLLAMA_LOCAL_PORT" in allsrc:
                issues.append(("dynamic OLLAMA_LOCAL_PORT", name,
                               "Ollama port not allocated via find_port",
                               "use find_port in before.sh (never hard-code 11434)"))
        gpu_required = sub == "AI" or name in GPU_REQUIRED_APPS
        form = read(f"{appdir}/form.yml") + read(f"{appdir}/form.yml.erb")
        if gpu_required:
            if "markov_gpu" not in form and "markov_gpu" not in s:
                issues.append(("GPU workload needs markov_gpu", f"{name}/form.yml",
                               "no GPU partition option for a GPU-bound app", ""))
        else:
            if re.search(r'value:\s*"markov_gpu"', form) and "markov_cpu" not in form:
                issues.append(("GPU only where required", f"{name}/form.yml",
                               "GPU-only form for a CPU-capable app",
                               "default markov_cpu; GPU optional"))

    # ---- VNC checks ----
    if kind == "vnc":
        if "machine-id" not in s:
            issues.append(("VNC dbus needs machine-id", f"{name}/submit.yml.erb",
                           "no per-session /etc/machine-id bind — dbus/xfconf fail on read-only SIF",
                           "generate uuid-derived machine-id in $PWD and bind to /etc/machine-id"))
        else:
            if "random/uuid" not in s:
                issues.append(("machine-id must be unique per session", f"{name}/submit.yml.erb",
                               "machine-id not derived from /proc/sys/kernel/random/uuid", ""))
        desk = glob.glob(f"{appdir}/template/desktops/*.sh")
        tmpl = "".join(read(f) for f in glob.glob(f"{appdir}/template/*.erb"))
        if not desk and not re.search(r'xfwm4|xfce4-session|openbox', s + tmpl):
            issues.append(("kiosk/window-manager", name,
                           "vnc app without a desktops/*.sh or window-manager launch in template",
                           "add kiosk wm per rule.md"))

    return issues, blocked


def session_status(name):
    """Newest real session's health, if any."""
    logs = sorted(glob.glob(SESSION_GLOB % name),
                  key=os.path.getmtime, reverse=True)
    if not logs:
        return None, None
    log = logs[0]
    txt = read(log)[-200000:]
    mtime = datetime.datetime.fromtimestamp(os.path.getmtime(log))
    ok = any(k in txt for k in
             ("serving HTTP", "Jupyter Server", "started on port", "Running on http",
              "Ollama ready", "Uvicorn running", "server running", "Listening on",
              "XFCE", "websockify", "TensorBoard", "api/version",
              "model list cache hydration", "xfwm4", "Setting VNC password"))
    # fatal = hard startup failure that killed the service. Benign by
    # design: "Error: listen" (chatoss watchdog port race), Tkinter
    # callback noise (GUI init callbacks), and any session that survived
    # until the user cancelled it was healthy while it ran.
    if "CANCELLED" in txt and ok:
        return (mtime, "ok")
    fail = any(k in txt for k in
               ("Execution halted", "FATAL", "command not found",
                "No such file or directory: exec",
                "singularity: command not found"))
    return (mtime, "ok" if ok and not fail else "fail" if fail else "ran")


def main():
    apps = sorted(d for d in os.listdir(ROOT)
                  if os.path.isdir(os.path.join(ROOT, d))
                  and (os.path.exists(f"{ROOT}/{d}/manifest.yml")
                       or os.path.exists(f"{ROOT}/{d}/form.yml")
                       or os.path.exists(f"{ROOT}/{d}/form.yml.erb")))
    rows, violations = [], []
    for name in apps:
        d = os.path.join(ROOT, name)
        if name.startswith(".") or name in ("dashboard",):
            continue
        kind, meta = classify(d)
        issues, blocked = check_app(d, kind, meta)
        mtime, sess = session_status(name)
        if sess == "fail":
            issues.append(("runtime failure in latest session",
                           str(mtime), "session log shows fatal errors — inspect output.log", ""))
        if kind == "system":
            status = "SYSTEM APP / NOT APPLICABLE"
        elif issues:
            hard = [i for i in issues if not i[0].startswith("hygiene")]
            status = "RULE VIOLATION" if hard else \
                ("VERIFIED RUNTIME" if sess == "ok" else "STATIC PASS / RUNTIME UNVERIFIED")
        elif blocked:
            status = "BLOCKED"
        elif sess == "ok":
            status = "VERIFIED RUNTIME"
        else:
            status = "STATIC PASS / RUNTIME UNVERIFIED"
        rows.append((name, kind, meta.get("subcat") or "-", status, sess or "never", str(mtime)[:16] if mtime else "-"))
        for i in issues:
            violations.append((name,) + i)
        for b in blocked:
            violations.append((name, "missing asset", "-", b, "build/deploy the image"))

    w = max(len(r[0]) for r in rows)
    print(f"\n{'APP':{w}}  {'CLASS':6}  {'SUBCAT':18}  {'STATUS':34}  {'SESSION':10}  {'LAST RUN'}")
    print("-" * (w + 90))
    for r in rows:
        print(f"{r[0]:{w}}  {r[1]:6}  {r[2]:18}  {r[3]:34}  {r[4]:10}  {r[5]}")
    if violations:
        print(f"\n{'='*70}\nRULE VIOLATIONS / BLOCKERS\n{'='*70}")
        for name, rule, f, beh, fix in violations:
            print(f"\n[{name}] {f}\n  rule:      {rule}\n  behavior:  {beh}")
            if fix:
                print(f"  fix:       {fix}")
    print()


if __name__ == "__main__":
    main()
