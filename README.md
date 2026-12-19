# hardened-images

Official container images, rebuilt to carry **no high or critical vulnerability that already has a fix**, and
to run **without root**. Built here once, used by every service that needs them.

| Image | Starts from | What changes | High/critical with a fix, official → here (2026-12-05) |
|---|---|---|---|
| `ghcr.io/hardenlab/caddy` | Caddy source, `alpine` | Compiled from source with patched Go dependencies (`images/caddy/raise-modules.txt`) and the latest Go patch release; only the binary, CA certificates and MIME types; uid 1000 | `caddy:2.11-alpine`: 13 → 0 |
| `ghcr.io/hardenlab/postgres` | `postgres:<version>-alpine` | Alpine packages upgraded; `gosu` removed (an old Go binary holding most of the findings); starts as `postgres` (uid 70) | `postgres:18.7-alpine`: 52 → 0 |
| `ghcr.io/hardenlab/redis` | `redis:<version>-alpine` | Alpine packages upgraded; starts as `redis` (uid 999) | `redis:8.12-alpine`: 1 → 0 |
| `ghcr.io/hardenlab/nextcloud` | `nextcloud:<version>-fpm-alpine` | Alpine packages upgraded; FFmpeg 9.1 for video previews (as in Nextcloud All-in-One), built from source with only what previews use instead of Alpine's; starts as `www-data` (uid 82) | `nextcloud:35.0.3-fpm-alpine`: 13 → 0 |
| `ghcr.io/hardenlab/imaginary` | h2non/imaginary at the commit Nextcloud All-in-One pins, `alpine` | Built the way AIO builds it, on an up-to-date Alpine; runs as `nobody`; refuses to start without a key | `nextcloud-releases/aio-imaginary:latest`: 12 → 0 |
| `ghcr.io/hardenlab/beszel` | Beszel's source at the release tag, `scratch` | Hub and web interface built from the same source with the latest Go and the latest golang.org/x modules; otherwise the same image (entrypoint, volume, root user) | `henrygd/beszel:0.21.2`: 6 → 0 (2026-12-17) |
| `ghcr.io/hardenlab/beszel-agent` | Beszel's source at the release tag, `scratch` | Agent built with the latest Go and the latest golang.org/x modules; otherwise the same image (entrypoint, volume, root user) | `henrygd/beszel-agent:0.21.2`: 6 → 0 (2026-12-17) |
| `ghcr.io/hardenlab/frigate` | `ghcr.io/blakeblackshear/frigate:<version>` | Debian packages upgraded; one FFmpeg 9.1 (shared build) instead of Frigate's 8.1.1 and the 5.1 inside opencv's wheels; opencv 4.14 built against it; go2rtc and tempio rebuilt with the latest Go and patched dependencies; Python packages with fixes raised where Frigate still works with them (transformers 4.57.6 plus a backported fix); unused parts removed (FFmpeg 5.0 and 7.0, PyAV, audio transcription) | `frigate:0.18.4`: 293 → 3, all not affected (transformers, documented). Plus 24 (2 critical) scanners don't see in Frigate's FFmpeg 8.1.1 → 0. **Still has critical and high vulnerabilities without a fix** from Frigate's Debian 12 base: see [its limits](images/frigate/VULNERABILITIES.md#limits) |
| `ghcr.io/hardenlab/frigate-trixie` (**experiment**) | Frigate's sources at the release, built here on `debian:13` | Frigate built from source on Debian 13 with Python 3.13 and numpy 2 (the Debian 13 work of Frigate's maintainers, upstream PR 23961, applied to the release), then the same changes as `frigate`; Python 3.13.18 built from source; Expat, SQLite, libpcap, libX11, libXrender, Kerberos, acl and ncurses rebuilt from Debian unstable's fixed versions; curl, wget, Mesa (no AMD GPUs), memray and nginx's libxml2 removed; MemryX left out (no Python 3.13 runtime). **Tested on one Intel N95 setup only**: see below | `frigate:0.18.4`: 293 → 3, the same 3 as `frigate` (transformers, not affected). No Debian 12 packages left; nginx with OpenSSL 3.5 (post-quantum key exchange). Without a fix: 0 critical and 12 high (Debian 13's base system, three Expat ones no release fixes), against 12 critical and 82 high in `frigate`. **Still has high vulnerabilities without a fix**: see [its limits](images/frigate-trixie/VULNERABILITIES.md#limits) |

Counts from [Grype](https://github.com/anchore/grype): high/critical vulnerabilities whose package already has a
fixed version, and known exploited ones at any severity; one per vulnerability and source package (Grype lists
`curl` and `libcurl4` separately, these counts don't), on 2026-12-05. Only frigate and frigate-trixie have residual vulnerabilities today (see below), plus the arm64 builds of caddy, postgres and redis: BusyBox (CVE-2026-38753, 38754, 38755, 124747), until Alpine's aarch64 builders publish the fixes.
Vulnerabilities **without a fix** are not counted there, and several images still have some, critical ones
included: each report lists them with a note on when they matter, and the frigate and nextcloud reports open
with their limits.

**What scanners don't see.** Syft lists what package managers recorded: Debian's or Alpine's packages, pip's
packages, Go modules. Native code that came in some other way is invisible to it, and so to Grype:
- libraries bundled inside Python wheels (Pillow's Brotli and HarfBuzz);
- libraries linked into another library (TensorFlow carries its own curl and SQLite, lxml its own libxml2);
- programs built from git, such as the FFmpeg builds Frigate uses, which say `FFmpeg version n9.1-10-g918444b930`
  instead of the `FFmpeg version 9.1` Syft looks for.

Our scan adds them with [sbom-enrich](https://github.com/Hardenlab/sbom-enrich). It reads every native file of the
image and identifies the code no package record covers:
- from the SBOMs packages ship;
- from the build IDs distributions publish;
- from the libraries' own version functions, asked in a container without network;
- from their names and version strings.

Grype then matches these components like any other package. Each report lists the native files nothing identifies.
The label `org.hardenlab.ffmpeg` still names an image's FFmpeg version; the image's tests check the binary against
it. If you scan an image yourself with Syft and Grype alone, expect fewer findings than in these reports. The counts
for the official images come from the same scan.

What is left in each image, at every severity and with notes on where it comes from and when it matters:
[caddy](images/caddy/VULNERABILITIES.md), [postgres](images/postgres/VULNERABILITIES.md),
[redis](images/redis/VULNERABILITIES.md), [nextcloud](images/nextcloud/VULNERABILITIES.md),
[imaginary](images/imaginary/VULNERABILITIES.md), [frigate](images/frigate/VULNERABILITIES.md),
[frigate-trixie](images/frigate-trixie/VULNERABILITIES.md), [beszel](images/beszel/VULNERABILITIES.md),
[beszel-agent](images/beszel-agent/VULNERABILITIES.md). Most of what is left has no fix anywhere yet (FFmpeg, SQLite and
other Alpine packages, at the latest Alpine release) and is listed with a note on when it matters.

## Tags

- `<upstream version>-<YYYYMMDD>`, e.g. `postgres:18.7-20261205`: one build, never overwritten (a second build on
  the same day gets `-2`). **Pin this one.**
- `<upstream version>`, e.g. `postgres:18.7`: moves to the latest build of that version.
- `<upstream version>-<YYYYMMDD>-<arch>`, e.g. `postgres:18.7-20261210-arm64`: one architecture of that build. The
  two tags above point to all of them, and Docker picks the right one: use these only to pin a single architecture.

Architectures: caddy, postgres and redis for amd64 and arm64 (since their 2026-12-07 builds); the others for amd64 only.
Each architecture is built, scanned and tested natively on its own runner, and a tag is published only when every
architecture passed (`scripts/platforms.toml`).

Each image names the official one it replaces in the standard label `org.opencontainers.image.base.name`, so a
version checker can tell when a newer upstream release is out.

## Using them

They are drop-in replacements, except that **nothing runs as root** (frigate, frigate-trixie, beszel and
beszel-agent apart, see below):

- **postgres:** an existing data directory must belong to uid 70 (it already does if the official image created
  it). The usual `POSTGRES_*` variables and `/docker-entrypoint-initdb.d` work as before.
- **redis:** `/data` belongs to uid 999 as in the official image; the entrypoint no longer needs to fix ownership.
- **caddy:** to listen on 80/443 without root, give the container
  `sysctls: {net.ipv4.ip_unprivileged_port_start: 80}` (its own network namespace only). Volumes for `/data` and
  `/config` must belong to uid 1000: when switching from the official image, run once
  `chown -R 1000:1000` on them (the local CA and certificates are kept).
- **nextcloud** (tags are the Nextcloud version; the variant is always php-fpm on Alpine): php-fpm and the
  entrypoint run as `www-data` (uid 82). The `/var/www/html` volume already belongs to uid 82 if the official image
  created it, except the lock file of the official entrypoint: when switching, run once
  `chown 82:82 /var/www/html/nextcloud-init-sync.lock` in the volume. Run `occ` and `cron.php` with
  `docker exec -u www-data`. No PHP settings are added: mount your `.ini` into `/usr/local/etc/php/conf.d/` and pool
  settings into `/usr/local/etc/php-fpm.d/`. A major upgrade is still one major version at a time. FFmpeg (in
  `/usr/local/bin`, found by Nextcloud) is built here for video previews: local files only, the common containers
  and video codecs, HDR tone-mapped; enable the `OC\Preview\Movie` provider to use it. Other uses of FFmpeg (or a
  video in a format left out) are not covered: the formats are in [its report](images/nextcloud/VULNERABILITIES.md#limits).
- **imaginary** (tags are the commit, a 12-character prefix: h2non/imaginary publishes no releases, this follows
  the commit Nextcloud AIO pins): set `IMAGINARY_SECRET`, the same key as in Nextcloud's `preview_imaginary_key`;
  without it the container doesn't start. Listens on 9000, as `nobody`, with AIO's limits.
- **beszel, beszel-agent:** the official images rebuilt between Beszel's releases, so that the Go standard library
  and the golang.org/x modules are current; the program, its options and its files are Beszel's own. They run as
  root, as the official ones do (the agent reads the Docker socket; an existing hub volume keeps working). Tags are
  Beszel's version.
- **frigate:** the official image with fewer vulnerabilities; same configuration, volumes and devices. It still
  runs as root, as the official one does (its s6 supervisor and the hardware access need it). FFmpeg is 9.1, from
  the same builds Frigate uses (BtbN/FFmpeg-Builds), in Frigate's folder `/usr/lib/ffmpeg/8.0`: tested with VAAPI and
  QSV on Intel, recording, live view and exports. opencv is 4.14 (Frigate pins 4.11), built here against that FFmpeg
  with the modules Frigate uses: anything else that imports `cv2` in the container may miss a module. Removed: FFmpeg 5.0 and 7.0 (`ffmpeg.path` can't select another
  bundled version) and audio transcription (faster-whisper and PyAV); everything else works as in the official
  image. Its `/etc/os-release`
  says Debian 13 while the packages are Debian 12's, so the label `org.hardenlab.grype-distro=debian:12` tells
  scanners the right distribution (`scripts/scan.sh` applies it; with Grype alone, scan an SBOM whose distribution
  you set). **It is not free of serious vulnerabilities**: Frigate's Debian 12 packages keep critical and high
  ones that Debian doesn't fix, and moving to Debian 13 would need numpy 2 and other drivers, which Frigate 0.18
  doesn't support and which can't be tested here for every GPU and accelerator. Fewer vulnerabilities, not none:
  the limits, the residuals and when each one matters are in [its report](images/frigate/VULNERABILITIES.md).
- **frigate-trixie: an experiment.** Not an official Frigate image, not supported by Frigate's developers, and it
  may be removed (when Frigate moves to Debian 13 itself, or if it doesn't hold up). Frigate is built here from
  source on Debian 13, Python 3.13 and numpy 2, with the Debian 13 work of Frigate's maintainers
  ([PR 23961](https://github.com/blakeblackshear/frigate/pull/23961), closed before it was tested) applied to the
  release (`images/frigate-trixie/base.sh` and `patches/frigate/`); then the same changes as `frigate`. Same
  configuration, volumes and devices as the official image. **Tested on one setup only**: an Intel N95
  (Alder Lake-N) iGPU with VAAPI/QSV decoding, the OpenVINO detector on the GPU, go2rtc restreaming, recording and
  exports, plus Frigate's own unit tests (same results as the official image) and an equivalence test against
  the official image (`images/frigate-trixie/equivalence.sh`): on the same video, the decoded frames, the motion
  boxes and the OpenVINO and CPU (TFLite) detections come out identical, at the same speed. The video is
  [Intel's `person-bicycle-car-detection.mp4`](https://github.com/intel-iot-devkit/sample-videos) (Intel
  Corporation, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)), downloaded by the test, not in this
  repository. Untested: Coral, Hailo, Nvidia,
  AMD/ROCm, Raspberry Pi, ARM, Intel NPU, semantic search, face and license plate recognition, generative AI,
  classification training. Not in the image: MemryX (its runtime has no Python 3.13 build) and audio
  transcription; no AMD GPU support (Mesa is removed: no VA-API on AMD, no `preset-vulkan`) and no memray
  profiling. What it gives over `frigate`: every package from Debian 13, under full security support (Debian
  12 is on LTS only since June 2026), and OpenSSL 3.5, so port 8971 offers a hybrid post-quantum key exchange.
  Where Debian 13 leaves fixes out, it goes further: Python 3.13.18 built from source, and eight libraries rebuilt
  from Debian unstable's fixed source packages (the versions headed for Debian 14, same library ABI), listed in the
  report as false positives with the version that fixes each finding.
  curl and wget are removed: nothing in Frigate needs them at run time except its health checks (Docker's and
  go2rtc's) and, in the Home Assistant add-on, one request to the Supervisor; `http-get`, a few lines of Python's
  urllib, does those, and the image's `HEALTHCHECK` is redefined with it. Anything else that calls `curl` inside
  the container won't find it. It is **not free of serious vulnerabilities** either: high ones without a fix remain
  in Debian 13's base system (glibc, util-linux, the C++ runtime, Perl) and in Expat, each with a note in the report.
  If you try it, keep a copy of `frigate.db` and the `frigate` tag you ran before, to go back.

## Residual vulnerabilities

Every build is scanned: [Syft](https://github.com/anchore/syft) lists the packages of the image,
[sbom-enrich](https://github.com/Hardenlab/sbom-enrich) adds the native code Syft can't see,
[Grype](https://github.com/anchore/grype) matches them (versions in `scripts/tools.env`). A finding is **reported**
if it is a known exploited vulnerability ([CISA KEV](https://www.cisa.gov/known-exploited-vulnerabilities-catalog))
of any severity, or a high/critical one whose package already has a fix.

Every reported finding must be **fixed** in the image or **documented** as a residual, otherwise the build fails.
A residual is a finding this repository can't fix yet: no upstream fix, a fix announced but not released, or a
fixed release the application can't use yet (e.g. it needs a dependency the application doesn't support). It
does not stop the image from being published, because the previous build would carry it too; whether it matters
depends on how the image is used, and that decision belongs to whoever runs it. So each residual says, in
`images/<name>/residuals.toml`:

- why it is still there, and when to review it;
- **when it matters**: e.g. *"only if the application passes untrusted input to libexample's X parser"*;
- **how to check** whether your workload is in that case. If it isn't, the finding doesn't apply to you.

Several findings of the same package version with the same explanation can share one entry
(`vulnerabilities = [...]`); the OpenVEX document still has one statement each.

Status `not_affected` (with an [OpenVEX justification](https://github.com/openvex/spec/blob/main/OPENVEX-SPEC.md))
is only for findings that don't apply to anyone, e.g. code reachable only in a mode the image can't run in.
Accepting a risk is never done here.

**False positives** are declared there too (`[[false_positive]]`), at any severity, reported or not: findings that
don't apply to the package at all because the scanner or its data got it wrong, e.g. an advisory recorded without a
version range and so matched against every release, or a package mistaken for another one with the same name. Each
says what was matched and why it isn't the affected component, and the OpenVEX document declares it `not_affected`.
Real vulnerabilities without a fix are never declared this way, even when they look unreachable: they stay in the
report with a note.

Each published image carries its residuals and false positives as a signed [OpenVEX](https://openvex.dev)
document (with no statements when there are none); Grype applies it with `--vex vex.json`. To re-check a published image the same way, with today's vulnerability data:

```sh
gh attestation verify oci://ghcr.io/hardenlab/redis@sha256:<digest> --owner hardenlab \
  --predicate-type https://openvex.dev/ns/v0.2.0 --format json --jq '.[0].verificationResult.statement.predicate' > vex.json
scripts/scan.sh ghcr.io/hardenlab/redis@sha256:<digest> vex.json
```

A finding reported today but not in the VEX was published after the build: it is news, and calls for a rebuild or
a new residual. To get the same results in your own scans, use the same criterion and scanner versions.

## Verifying an image

Every published image has a signed build provenance: it was built by this repository's workflow, from a given
commit.

```sh
gh attestation verify oci://ghcr.io/hardenlab/postgres:18.7-20261205 --owner hardenlab
```

Pin images by digest as well (`postgres:18.7-20261205@sha256:...`), after verifying that digest: then what runs is
exactly what was verified.

## How images are built

Every image is a folder in `images/`:

```
images/<name>/
  Dockerfile   takes the build argument VERSION (the upstream version)
  versions        the upstream versions to publish, one per line (postgres: 18.7 and 19.0)
  residuals.toml  documented residual vulnerabilities and false positives (usually none)
  test.sh         smoke test: test.sh <image reference> (starts, right uid, answers)
  notes.toml      notes on the findings that are not reported (origin, outlook), for the report
  VULNERABILITIES.md  generated by scripts/report.sh: every finding of the published images, with notes
```

**Adding an image** is adding a folder; **a new upstream version** is a line in its `versions` file.

- `scripts/build.sh <name> <version>` builds one version, scans it (`scripts/scan.sh`: fails on a reported finding
  that is neither fixed nor documented) and runs its `test.sh`. The workflow runs the same script on a native runner
  for each architecture in `scripts/platforms.toml`, pushes and attests each one (provenance and OpenVEX), then joins
  them under the tags and attests the index too.
- After a publication, `scripts/report.sh <name>` rewrites the image's `VULNERABILITIES.md` from the published
  images (and the official ones they replace); commit it. The report and `notes.toml` never trigger a build.
- The workflow runs **only** when something in `images/` changes on `main`, and builds only what changed (the
  versions added to a `versions` file, or every version of an image whose files changed); or by hand (Actions →
  build → Run workflow). Never on a schedule: a rebuild is a decision, taken when a vulnerability report or a new
  upstream version calls for it.
- Caddy's Go dependencies: `images/caddy/update-dependencies.sh [vX.Y.Z]` regenerates `go.mod`/`go.sum` (Caddy's
  choices plus the modules in `images/caddy/raise-modules.txt`).
