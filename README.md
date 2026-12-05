# hardened-images

Official container images, rebuilt to carry **no high or critical vulnerability that already has a fix**, and
to run **without root**. Built here once, used by every service that needs them.

| Image | Starts from | What changes | High/critical with a fix, official → here (2026-12-05) |
|---|---|---|---|
| `ghcr.io/hardenlab/caddy` | Caddy source, `alpine` | Compiled from source with patched Go dependencies (`images/caddy/raise-modules.txt`) and the latest Go patch release; only the binary, CA certificates and MIME types; uid 1000 | `caddy:2.11-alpine`: 13 (1 critical) → 0 |
| `ghcr.io/hardenlab/postgres` | `postgres:<version>-alpine` | Alpine packages upgraded; `gosu` removed (an old Go binary holding most of the findings); starts as `postgres` (uid 70) | `postgres:18.7-alpine`: 52 (3 critical) → 0 |
| `ghcr.io/hardenlab/redis` | `redis:<version>-alpine` | Alpine packages upgraded; starts as `redis` (uid 999) | `redis:8.12-alpine`: 10 → 0 |

Counts from [Grype](https://github.com/anchore/grype): high/critical vulnerabilities whose package already has a
fixed version.

## Tags

- `<upstream version>-<YYYYMMDD>`, e.g. `postgres:18.7-20261205`: one build, never overwritten (a second build on
  the same day gets `-2`). **Pin this one.**
- `<upstream version>`, e.g. `postgres:18.7`: moves to the latest build of that version.

Each image names the official one it replaces in the standard label `org.opencontainers.image.base.name`, so a
version checker can tell when a newer upstream release is out.

## Using them

They are drop-in replacements, except that **nothing runs as root**:

- **postgres:** an existing data directory must belong to uid 70 (it already does if the official image created
  it). The usual `POSTGRES_*` variables and `/docker-entrypoint-initdb.d` work as before.
- **redis:** `/data` belongs to uid 999 as in the official image; the entrypoint no longer needs to fix ownership.
- **caddy:** to listen on 80/443 without root, give the container
  `sysctls: {net.ipv4.ip_unprivileged_port_start: 80}` (its own network namespace only). Volumes for `/data` and
  `/config` must belong to uid 1000: when switching from the official image, run once
  `chown -R 1000:1000` on them (the local CA and certificates are kept).

## Verifying an image

Every published image has a signed build provenance: it was built by this repository's workflow, from a given
commit.

```sh
gh attestation verify oci://ghcr.io/hardenlab/postgres:18.7-20261205 --owner hardenlab
```

## How images are built

Every image is a folder in `images/`:

```
images/<name>/
  Dockerfile   takes the build argument VERSION (the upstream version)
  versions     the upstream versions to publish, one per line (postgres: 18.7 and 19.0)
  test.sh      smoke test: test.sh <image reference> (starts, right uid, answers)
```

**Adding an image** is adding a folder; **a new upstream version** is a line in its `versions` file.

- `scripts/build.sh <name> <version>` builds one version, scans it with Grype (fails on high/critical with a fix,
  exceptions in `grype.yaml`) and runs its `test.sh`. The workflow runs the same script, then pushes and attests.
- The workflow runs **only** when something in `images/` changes on `main`, and builds only what changed (the
  versions added to a `versions` file, or every version of an image whose files changed); or by hand (Actions →
  build → Run workflow). Never on a schedule: a rebuild is a decision, taken when a vulnerability report or a new
  upstream version calls for it.
- Caddy's Go dependencies: `images/caddy/update-dependencies.sh [vX.Y.Z]` regenerates `go.mod`/`go.sum` (Caddy's
  choices plus the modules in `images/caddy/raise-modules.txt`).
