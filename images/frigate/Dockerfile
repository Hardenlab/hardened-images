# Frigate: the official image with the fixable vulnerabilities removed. Same Frigate: only packages and side tools
# change.
#  1. Debian packages upgraded.
#  2. tempio and go2rtc rebuilt: even their latest releases use a Go standard library and golang.org/x modules with
#     known vulnerabilities. Sources pinned to the commit of the release Frigate ships; only golang.org/x is raised
#     (checked by go.sum and the checksum database). yq from its official release, checked by sha256.
#  3. FFmpeg: Frigate's own build (/usr/lib/ffmpeg/8.0, the one that reads the cameras, records and exports) is a
#     static 8.1.1 with known high/critical vulnerabilities that scanners don't see (Syft doesn't recognise a static
#     FFmpeg). Replaced by the static build of a newer release from BtbN/FFmpeg-Builds, the project Frigate's builds
#     come from (Frigate's are a fork that changes only the publishing workflow), pinned by sha256. The folder keeps
#     its name: Frigate refers to /usr/lib/ffmpeg/8.0 by path. Label org.hardenlab.ffmpeg names the version, checked
#     by test.sh. BtbN keeps dated builds for a limited time: when this one is gone, move to a newer one.
#  4. Python packages with security fixes, within what Frigate accepts (pip check runs in the build). transformers
#     4.57.6 (the latest 4.x: 5.x needs PyTorch for the tokenizers Frigate loads), plus the upstream fix of
#     GHSA-xrqw-3rrv-vx5w (transformers 5.10, commit eaaaf84) backported in patches/.
#  5. Removed, unused by Frigate at run time: virtualenv; PyAV and faster-whisper, needed only by audio transcription
#     (so audio transcription does NOT work with this image); FFmpeg 5.0 and 7.0 (Frigate uses 8.0 unless told
#     otherwise; they are meant for other hardware).
# A new Frigate version: check the commits of tempio and go2rtc it ships, and the Python constraints below.
ARG VERSION
ARG GO_IMAGE=golang:1.27-alpine
ARG FFMPEG_RELEASE=autobuild-2026-12-05-12-43
ARG FFMPEG_VERSION=n9.1-10-g918444b930
ARG FFMPEG_VARIANT=linux64-gpl-9.1
ARG FFMPEG_SHA256=877a8785ad4c4333dec7dcbbeb3139575f5a1fedcaaed2fbfee6d3b1e5d6a010

FROM ${GO_IMAGE} AS ffmpeg
ARG FFMPEG_RELEASE
ARG FFMPEG_VERSION
ARG FFMPEG_VARIANT
ARG FFMPEG_SHA256
ADD --checksum=sha256:${FFMPEG_SHA256} \
    https://github.com/BtbN/FFmpeg-Builds/releases/download/${FFMPEG_RELEASE}/ffmpeg-${FFMPEG_VERSION}-${FFMPEG_VARIANT}.tar.xz \
    /ffmpeg.tar.xz
RUN apk add --no-cache tar xz && mkdir /out \
 && tar -xJf /ffmpeg.tar.xz -C /out --strip-components 2 --wildcards '*/bin/ffmpeg' '*/bin/ffprobe' \
 && test -s /out/ffmpeg && test -s /out/ffprobe

FROM ${GO_IMAGE} AS go
RUN apk add --no-cache git
WORKDIR /src
# tempio 2026.07.0 (Home Assistant): writes configuration files when the container starts
RUN git clone --quiet https://github.com/home-assistant/tempio && cd tempio \
 && git checkout --quiet 56918dfb7db5fec2161b2c5b37ee42f49176d34b \
 && go get golang.org/x/crypto@latest && go mod tidy \
 && CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o /out/tempio .
# go2rtc 1.9.15: the 1.9 series, the one Frigate 0.18 ships
RUN git clone --quiet https://github.com/AlexxIT/go2rtc && cd go2rtc \
 && git checkout --quiet 7c05066c90ab6ad1fccb506d5f0408aa31ebe60f \
 && go get golang.org/x/net@latest golang.org/x/crypto@latest && go mod tidy \
 && CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o /out/go2rtc . \
 && /out/go2rtc -version

FROM ghcr.io/blakeblackshear/frigate:${VERSION}
ARG VERSION
ARG FFMPEG_VERSION
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get -y -o Dpkg::Options::=--force-confold upgrade \
 && apt-get clean && rm -rf /var/lib/apt/lists/*
COPY --from=go /out/tempio /usr/local/tempio/bin/tempio
COPY --from=go /out/go2rtc /usr/local/go2rtc/bin/go2rtc
COPY --from=ffmpeg /out/ffmpeg /out/ffprobe /usr/lib/ffmpeg/8.0/bin/
COPY patches/ /tmp/patches/
ADD --checksum=sha256:129534601871538efe0ba4c5e62a34fb1d5f469bcb975c4fddeb467d82974973 \
    https://github.com/mikefarah/yq/releases/download/v4.54.3/yq_linux_amd64 /usr/local/bin/yq
# starlette >= 1.3.1 (a known exploited vulnerability) needs fastapi 0.134; onnx 1.21 (malicious models: 5 high);
# transformers pinned exactly, as the patch is for that version. PIP_BREAK_SYSTEM_PACKAGES as in Frigate's own build.
RUN chmod 755 /usr/local/bin/yq \
 && export PIP_BREAK_SYSTEM_PACKAGES=1 \
 && pip install --no-cache-dir --upgrade \
      "fastapi>=0.134,<0.135" "starlette>=1.3.1,<2" "aiohttp>=3.14.4,<4" "cryptography>=50,<52" "joserfc>=1.7.5,<2" \
      "python-multipart>=0.0.30,<0.1" "onnx>=1.21,<1.22" "transformers==4.57.6" \
 && apt-get update && apt-get install -y --no-install-recommends patch \
 && patch -p1 -d /usr/local/lib/python3.11/dist-packages < /tmp/patches/transformers-4.57.6-chat-template-path.patch \
 && apt-get purge -y patch && apt-get clean && rm -rf /var/lib/apt/lists/* /tmp/patches \
 && pip uninstall -y virtualenv av faster-whisper \
 && pip check \
 && rm -rf /usr/lib/ffmpeg/5.0 /usr/lib/ffmpeg/7.0 \
 && test -x /usr/local/tempio/bin/tempio \
 && go2rtc -version && yq --version && /usr/lib/ffmpeg/8.0/bin/ffmpeg -version > /tmp/v && head -1 /tmp/v && grep -qF "version ${FFMPEG_VERSION}-" /tmp/v \
 && /usr/lib/ffmpeg/8.0/bin/ffprobe -version > /tmp/v && grep -qF "version ${FFMPEG_VERSION}-" /tmp/v && rm /tmp/v \
 && python3 -c "import fastapi, onnx, starlette; print('fastapi', fastapi.__version__, 'starlette', starlette.__version__, 'onnx', onnx.__version__)" \
 && cd /opt/frigate && python3 -c "import frigate.app, frigate.__main__; print('frigate import ok')"
ENV INCLUDED_FFMPEG_VERSIONS=8.0
# The image's /etc/os-release says Debian 13 (base-files from trixie, brought in for the Intel drivers), but its apt
# sources and packages are Debian 12: scanners must match the packages against Debian 12 (scripts/scan.sh reads it).
LABEL org.opencontainers.image.base.name="ghcr.io/blakeblackshear/frigate:${VERSION}" \
      org.opencontainers.image.title="frigate" \
      org.opencontainers.image.description="Official Frigate image, upgraded packages, newer FFmpeg, rebuilt Go tools, patched Python packages" \
      org.hardenlab.grype-distro="debian:12" \
      org.hardenlab.ffmpeg="${FFMPEG_VERSION}"
