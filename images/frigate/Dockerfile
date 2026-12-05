# Frigate: the official image with the fixable vulnerabilities removed. Same Frigate: only packages and side tools
# change.
#  1. Debian packages upgraded.
#  2. tempio and go2rtc rebuilt: even their latest releases use a Go standard library and golang.org/x modules with
#     known vulnerabilities. Sources pinned to the commit of the release Frigate ships; only golang.org/x is raised
#     (checked by go.sum and the checksum database). yq from its official release, checked by sha256.
#  3. One FFmpeg for Frigate and opencv. Frigate's own build (/usr/lib/ffmpeg/8.0: reads the cameras, records,
#     exports) is a static 8.1.1 that scanners don't see (Syft doesn't recognise a static FFmpeg), and opencv's pip
#     wheels bundle their own old FFmpeg (5.1 in the 4.11 Frigate pins); both have known high/critical
#     vulnerabilities. Replaced by the shared build of a newer release from BtbN/FFmpeg-Builds, the project Frigate's
#     builds come from (Frigate's are a fork that changes only the publishing workflow), pinned by sha256: ffmpeg and
#     ffprobe in /usr/lib/ffmpeg/8.0/bin, their libraries in /usr/lib/ffmpeg/8.0/lib. The folder keeps its name:
#     Frigate refers to it by path. Label org.hardenlab.ffmpeg names the version, checked by test.sh. BtbN keeps
#     dated builds for a limited time: when this one is gone, move to a newer one.
#  4. opencv built here against that FFmpeg, in place of the opencv-python-headless and opencv-contrib-python wheels:
#     4.14.0 with contrib, only the modules Frigate uses (test.sh checks every cv2 name in Frigate's code), plus the
#     upstream fix that builds it with FFmpeg 9 (patches/). Image formats from Debian's libraries, kept up to date by
#     apt, instead of the copies bundled in the wheels. Built against Frigate's numpy 1.26.
#  5. Python packages with security fixes, within what Frigate accepts (pip check runs in the build). transformers
#     4.57.6 (the latest 4.x: 5.x needs PyTorch for the tokenizers Frigate loads), plus the upstream fix of
#     GHSA-xrqw-3rrv-vx5w (transformers 5.10, commit eaaaf84) backported in patches/.
#  6. Removed, unused by Frigate at run time: virtualenv; PyAV and faster-whisper, needed only by audio transcription
#     (so audio transcription does NOT work with this image); FFmpeg 5.0 and 7.0 (Frigate uses 8.0 unless told
#     otherwise; they are meant for other hardware).
# A new Frigate version: check the commits of tempio and go2rtc it ships, the Python constraints below, and the
# opencv version it pins.
ARG VERSION
ARG GO_IMAGE=golang:1.27-alpine
ARG DEBIAN_IMAGE=debian:12-slim
ARG FFMPEG_RELEASE=autobuild-2026-12-05-12-43
ARG FFMPEG_VERSION=n9.1-10-g918444b930
ARG FFMPEG_VARIANT=linux64-gpl-shared-9.1
ARG FFMPEG_SHA256=b3370c79913be0c8669a32976f65d50a657a3e57c9ee7f6c21bb44fc9aba89ef
ARG OPENCV_VERSION=4.14.0
ARG OPENCV_SHA256=ee8fb9b30eb60850431b4656447080e3737b56e45719c92b67f245950609f86e
ARG OPENCV_CONTRIB_SHA256=4f17abd1bc7f88e19c3380c8de7cbf2d863aced5b5ee8d8934cc7902b67d42c9
# Frigate 0.18's numpy: opencv is compiled against its headers
ARG NUMPY_VERSION=1.26.4

FROM ${GO_IMAGE} AS ffmpeg
ARG FFMPEG_RELEASE
ARG FFMPEG_VERSION
ARG FFMPEG_VARIANT
ARG FFMPEG_SHA256
ADD --checksum=sha256:${FFMPEG_SHA256} \
    https://github.com/BtbN/FFmpeg-Builds/releases/download/${FFMPEG_RELEASE}/ffmpeg-${FFMPEG_VERSION}-${FFMPEG_VARIANT}.tar.xz \
    /ffmpeg.tar.xz
# /out: what the image gets (the two programs and the libraries); /dev-files: headers and pkg-config files, for opencv
RUN apk add --no-cache tar xz && mkdir -p /x /out/bin /out/lib /dev-files \
 && tar -xJf /ffmpeg.tar.xz -C /x --strip-components 1 \
 && cp -a /x/bin/ffmpeg /x/bin/ffprobe /out/bin/ && cp -a /x/lib/*.so* /out/lib/ \
 && cp -a /x/include /dev-files/ && cp -a /x/lib/pkgconfig /dev-files/ \
 && sed -i 's#^prefix=.*#prefix=/usr/lib/ffmpeg/8.0#; s#^includedir=.*#includedir=/usr/lib/ffmpeg/8.0/include#' \
      /dev-files/pkgconfig/*.pc \
 && test -s /out/bin/ffmpeg && test -s /out/lib/libavcodec.so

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

# opencv on Debian 12, as Frigate's base: the same Python (Debian's 3.11) and numpy as at run time. (Frigate's own
# image can't be used to build: it carries Debian 13's glibc, which Debian 12's development packages refuse.) Static
# opencv libraries inside one cv2 module, linked to the FFmpeg libraries above (RPATH, not RUNPATH: it also covers
# the libraries FFmpeg's own libraries load, as in BtbN's ffmpeg program) and to Debian's libjpeg,
# libpng and libwebp (JPEG and WebP are what Frigate writes, PNG for snapshots).
FROM ${DEBIAN_IMAGE} AS opencv
ARG OPENCV_VERSION
ARG OPENCV_SHA256
ARG OPENCV_CONTRIB_SHA256
ARG NUMPY_VERSION
COPY --from=ffmpeg /out/lib/ /usr/lib/ffmpeg/8.0/lib/
COPY --from=ffmpeg /dev-files/include/ /usr/lib/ffmpeg/8.0/include/
COPY --from=ffmpeg /dev-files/pkgconfig/ /usr/lib/ffmpeg/8.0/lib/pkgconfig/
ADD --checksum=sha256:${OPENCV_SHA256} \
    https://github.com/opencv/opencv/archive/refs/tags/${OPENCV_VERSION}.tar.gz /src/opencv.tar.gz
ADD --checksum=sha256:${OPENCV_CONTRIB_SHA256} \
    https://github.com/opencv/opencv_contrib/archive/refs/tags/${OPENCV_VERSION}.tar.gz /src/opencv_contrib.tar.gz
COPY patches/opencv-${OPENCV_VERSION}-ffmpeg-9.patch /src/
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      build-essential cmake ninja-build pkg-config patch python3.11-dev python3-pip \
      libjpeg62-turbo-dev libpng-dev libwebp-dev zlib1g-dev \
 && pip install --break-system-packages --no-cache-dir "numpy==${NUMPY_VERSION}" \
 && cd /src && mkdir opencv opencv_contrib \
 && tar -xzf opencv.tar.gz -C opencv --strip-components 1 \
 && tar -xzf opencv_contrib.tar.gz -C opencv_contrib --strip-components 1 \
 && patch -p1 -d opencv < opencv-${OPENCV_VERSION}-ffmpeg-9.patch \
 && PKG_CONFIG_PATH=/usr/lib/ffmpeg/8.0/lib/pkgconfig cmake -G Ninja -S opencv -B build \
      -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/opt/opencv \
      -DOPENCV_EXTRA_MODULES_PATH=/src/opencv_contrib/modules \
      -DBUILD_LIST=core,imgproc,imgcodecs,videoio,dnn,objdetect,face,python3 \
      -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTS=OFF -DBUILD_PERF_TESTS=OFF -DBUILD_EXAMPLES=OFF -DBUILD_DOCS=OFF \
      -DBUILD_opencv_apps=OFF -DBUILD_JAVA=OFF -DOPENCV_GENERATE_PKGCONFIG=OFF \
      -DWITH_FFMPEG=ON -DOPENCV_FFMPEG_USE_FIND_PACKAGE=OFF \
      -DWITH_GSTREAMER=OFF -DWITH_V4L=OFF -DWITH_1394=OFF -DWITH_GTK=OFF -DWITH_QT=OFF -DWITH_OBSENSOR=OFF \
      -DWITH_JPEG=ON -DBUILD_JPEG=OFF -DWITH_PNG=ON -DBUILD_PNG=OFF -DWITH_TIFF=OFF \
      -DWITH_WEBP=ON -DBUILD_WEBP=OFF -DBUILD_ZLIB=OFF \
      -DWITH_OPENJPEG=OFF -DWITH_JASPER=OFF -DWITH_OPENEXR=OFF -DWITH_AVIF=OFF -DWITH_IMGCODEC_HDR=OFF \
      -DPYTHON3_EXECUTABLE=/usr/bin/python3.11 \
      -DPYTHON3_NUMPY_INCLUDE_DIRS="$(python3.11 -c 'import numpy; print(numpy.get_include())')" \
      -DOPENCV_SKIP_PYTHON_LOADER=ON -DOPENCV_PYTHON3_INSTALL_PATH=/opt/opencv/python \
      -DCMAKE_INSTALL_RPATH=/usr/lib/ffmpeg/8.0/lib \
      -DCMAKE_MODULE_LINKER_FLAGS=-Wl,--disable-new-dtags -DCMAKE_SHARED_LINKER_FLAGS=-Wl,--disable-new-dtags \
 && cmake --build build && cmake --install build \
 && python3.11 -c "import sys; sys.path.insert(0, '/opt/opencv/python'); import cv2; \
print(cv2.__version__); print(cv2.getBuildInformation().split('Media I/O:')[1].split('Parallel')[0])" \
 && ldd /opt/opencv/python/cv2*.so | grep -v /usr/lib/ffmpeg/

FROM ghcr.io/blakeblackshear/frigate:${VERSION}
ARG VERSION
ARG FFMPEG_VERSION
ARG OPENCV_VERSION
# Debian's image libraries for the opencv built above (the wheels carried their own copies)
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get -y -o Dpkg::Options::=--force-confold upgrade \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      libjpeg62-turbo libwebp7 libwebpmux3 libwebpdemux2 \
 && apt-get clean && rm -rf /var/lib/apt/lists/*
COPY --from=go /out/tempio /usr/local/tempio/bin/tempio
COPY --from=go /out/go2rtc /usr/local/go2rtc/bin/go2rtc
COPY --from=ffmpeg /out/bin/ /usr/lib/ffmpeg/8.0/bin/
COPY --from=ffmpeg /out/lib/ /usr/lib/ffmpeg/8.0/lib/
COPY --from=opencv /opt/opencv/python/ /tmp/opencv/
COPY patches/ /tmp/patches/
ADD --checksum=sha256:129534601871538efe0ba4c5e62a34fb1d5f469bcb975c4fddeb467d82974973 \
    https://github.com/mikefarah/yq/releases/download/v4.54.3/yq_linux_amd64 /usr/local/bin/yq
# starlette >= 1.3.1 (a known exploited vulnerability) needs fastapi 0.134; onnx 1.21 (malicious models: 5 high);
# transformers pinned exactly, as the patch is for that version. PIP_BREAK_SYSTEM_PACKAGES as in Frigate's own build.
# opencv: the wheels out, the module built above in (with a dist-info, so pip and SBOMs see opencv and its version).
RUN chmod 755 /usr/local/bin/yq \
 && export PIP_BREAK_SYSTEM_PACKAGES=1 \
 && pip install --no-cache-dir --upgrade \
      "fastapi>=0.134,<0.135" "starlette>=1.3.1,<2" "aiohttp>=3.14.4,<4" "cryptography>=50,<52" "joserfc>=1.7.5,<2" \
      "python-multipart>=0.0.30,<0.1" "onnx>=1.21,<1.22" "transformers==4.57.6" \
 && apt-get update && apt-get install -y --no-install-recommends patch \
 && patch -p1 -d /usr/local/lib/python3.11/dist-packages < /tmp/patches/transformers-4.57.6-chat-template-path.patch \
 && apt-get purge -y patch && apt-get clean && rm -rf /var/lib/apt/lists/* /tmp/patches \
 && pip uninstall -y virtualenv av faster-whisper opencv-python-headless opencv-contrib-python \
 && site=/usr/local/lib/python3.11/dist-packages && rm -rf "$site/cv2" \
 && cp /tmp/opencv/cv2*.so "$site/" && rm -rf /tmp/opencv \
 && mkdir "$site/opencv-${OPENCV_VERSION}.dist-info" \
 && printf 'Metadata-Version: 2.1\nName: opencv\nVersion: %s\nSummary: OpenCV with contrib, built by hardened-images against FFmpeg %s\nLicense: Apache-2.0\n' \
      "${OPENCV_VERSION}" "${FFMPEG_VERSION}" > "$site/opencv-${OPENCV_VERSION}.dist-info/METADATA" \
 && echo hardened-images > "$site/opencv-${OPENCV_VERSION}.dist-info/INSTALLER" \
 && (cd "$site" && ls cv2*.so opencv-${OPENCV_VERSION}.dist-info/* | sed 's/$/,,/' > opencv-${OPENCV_VERSION}.dist-info/RECORD) \
 && pip check \
 && rm -rf /usr/lib/ffmpeg/5.0 /usr/lib/ffmpeg/7.0 \
 && test -x /usr/local/tempio/bin/tempio \
 && go2rtc -version && yq --version && /usr/lib/ffmpeg/8.0/bin/ffmpeg -version > /tmp/v && head -1 /tmp/v && grep -qF "version ${FFMPEG_VERSION}-" /tmp/v \
 && /usr/lib/ffmpeg/8.0/bin/ffprobe -version > /tmp/v && grep -qF "version ${FFMPEG_VERSION}-" /tmp/v && rm /tmp/v \
 && python3 -c "import cv2; assert cv2.__version__ == '${OPENCV_VERSION}', cv2.__version__; cv2.face.createFacemarkLBF(); print('opencv', cv2.__version__)" \
 && python3 -c "import fastapi, onnx, starlette; print('fastapi', fastapi.__version__, 'starlette', starlette.__version__, 'onnx', onnx.__version__)" \
 && cd /opt/frigate && python3 -c "import frigate.app, frigate.__main__; print('frigate import ok')"
ENV INCLUDED_FFMPEG_VERSIONS=8.0
# The image's /etc/os-release says Debian 13 (base-files from trixie, brought in for the Intel drivers), but its apt
# sources and packages are Debian 12: scanners must match the packages against Debian 12 (scripts/scan.sh reads it).
LABEL org.opencontainers.image.base.name="ghcr.io/blakeblackshear/frigate:${VERSION}" \
      org.opencontainers.image.title="frigate" \
      org.opencontainers.image.description="Official Frigate image, upgraded packages, newer FFmpeg shared with an opencv built against it, rebuilt Go tools, patched Python packages" \
      org.hardenlab.grype-distro="debian:12" \
      org.hardenlab.ffmpeg="${FFMPEG_VERSION}"
