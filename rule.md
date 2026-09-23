# Open OnDemand Application Standard

This document defines the mandatory architecture, runtime, packaging, security, storage, startup, and testing rules for all Open OnDemand interactive applications in this repository.

These rules apply to all new applications and to existing applications when they are migrated or repaired.

---

# 1. Core Principle

Every Open OnDemand interactive application must be designed as an **immutable application appliance**.

```text
BUILD TIME
    |
    +-- application
    +-- application runtime
    +-- dependencies
    +-- web server if required
    +-- shell tools
    +-- health checks
    |
    v
APP.sif
immutable
    |
    v
RUN TIME
    |
    +-- $TMPDIR
    |     ephemeral session state
    |
    +-- /scratch
          mutable user data only
```

The runtime rule is:

```text
SIF = application + runtime + dependencies

/scratch = user-created or user-expandable data

$TMPDIR = session-only state
```

Interactive sessions must never perform software installation.

---

# 2. One Application = One SIF

Every Batch Connect application must have its own dedicated SIF.

Examples:

```text
mlflow.sif
galaxy.sif
ray.sif
vllm.sif
qgis.sif
relion.sif
shinymethyl.sif
idep.sif
shinygo.sif
start.sif
openwebui.sif
chatoss.sif
jupyter.sif
tensorboard.sif
codeserver.sif
```

Shared base images may be used during build time.

Shared runtime images must not be used for unrelated applications.

For example, do not make several applications directly depend on:

```text
datasci.sif
rshiny.sif
imaging.sif
```

as their final production runtime.

They may be retained only as build bases if useful.

---

# 3. Standard Container Source Layout

Application container definitions should use:

```text
containers/apps/<app>/
├── app.def
├── build.sh
├── smoke-test.sh
└── README.md
```

The corresponding OOD application should use:

```text
<app>/
├── form.yml
├── manifest.yml
├── info.html.erb
├── submit.yml.erb
├── view.html.erb
└── template/
    ├── before.sh.erb
    └── script.sh.erb
```

Additional files may be added when technically required.

---

# 4. Everything Required to Run the App Must Be Baked

The SIF must contain all application runtime requirements.

Depending on the application this may include:

```text
application binaries
application source
Python
Python virtual environment
Python packages
R
R packages
Node.js
Node modules
Java
Qt
GTK
Mesa
X11 libraries
fonts
Apache
OpenSSL
curl
bash
bash-completion
health-check utilities
application configuration templates
loading-page assets
startup scripts
proxy helpers
```

Do not download or install them during an OOD session.

---

# 5. Runtime Installation Is Forbidden

The following must not occur during normal interactive startup:

```bash
pip install
python -m venv
micromamba create
conda create
conda install
mamba install
Rscript install.packages(...)
BiocManager::install(...)
npm install
npm ci
dnf install
yum install
apt install
git clone
curl installer | bash
```

These operations belong in the image build process.

If an application requires one of these during normal startup, the application is not production-ready.

---

# 6. Application Environments Belong Inside the SIF

Python, R, Conda, Mamba, Node, or application-specific environments must be immutable parts of the SIF.

Preferred patterns:

```text
/opt/app/
/opt/app/bin/
/opt/app/venv/
/opt/app/python/
/opt/app/R/
/opt/app/R/library/
/opt/app/node/
/opt/app/extensions/
```

Application-specific examples:

```text
/opt/mlflow/venv
/opt/galaxy/venv
/opt/vllm/venv
/opt/ray/venv
/opt/qgis/env
/opt/relion/env
```

Do not create runtime environments under:

```text
$HOME
/scratch
```

during an interactive session.

---

# 7. Scratch Is for Mutable User State Only

The standard persistent user path is:

```text
/scratch/markov3/users/${USER}/apps/<app>/
```

Only data that changes or grows during user activity belongs there.

Examples:

```text
data/
output/
projects/
workspace/
uploads/
artifacts/
database/
history/
models/
user-plugins/
user-extensions/
checkpoints/
```

Example:

```text
/scratch/markov3/users/${USER}/apps/mlflow/artifacts
/scratch/markov3/users/${USER}/apps/galaxy/data
/scratch/markov3/users/${USER}/apps/qgis/projects
/scratch/markov3/users/${USER}/apps/vllm/models
```

Do not store the application runtime itself on scratch.

---

# 8. User Home Must Stay Clean

Large or expandable application state should not be physically stored in `$HOME`.

Avoid:

```text
$HOME/.conda
$HOME/.cache/<large-app>
$HOME/.local/lib/python*
$HOME/R/
$HOME/.local/share/<large-runtime>
```

If an application requires a historical path under `$HOME`, use a symlink to the real scratch location only when necessary.

Example:

```text
$HOME/.local/share/ondemand/mlflow
    ->
/scratch/markov3/users/$USER/apps/mlflow
```

The real data must remain on scratch.

---

# 9. `$TMPDIR` Is for Ephemeral Session State

Session-only operating state belongs under `$TMPDIR`.

Examples:

```text
PID files
Unix sockets
D-Bus sockets
XDG_RUNTIME_DIR
temporary logs
temporary Apache configuration
temporary Apache PID
temporary self-signed certificate
temporary TLS private key
temporary machine-id
readiness markers
session-generated configuration
```

Recommended:

```text
$TMPDIR/markov3-ood/<app>/
├── apache/
├── tls/
├── run/
├── logs/
└── r
```
