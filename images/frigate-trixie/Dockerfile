# Frigate on Debian 13: an EXPERIMENT, see README.md. Frigate itself built from source (base.sh) on Debian 13 with
# Python 3.13 and numpy 2, from the Debian 13 work of Frigate's maintainers (upstream PR 23961, closed untested), then
# the same changes as images/frigate on top:
#  1. Debian packages upgraded (all of them Debian 13's: no Debian 12 packages left).
#  2. tempio, go2rtc and yq rebuilt: even their latest releases use a Go standard library and golang.org/x modules
#     with known vulnerabilities. Sources pinned to the commit of the release (for tempio and go2rtc, the one Frigate
#     ships); only golang.org/x is raised (checked by go.sum and the checksum database).
#  3. One FFmpeg for Frigate and opencv: the shared build of a newer release from BtbN/FFmpeg-Builds (the project
#     Frigate's builds come from), pinned by sha256, in Frigate's folder /usr/lib/ffmpeg/8.0 (Frigate refers to it by
#     path). Label org.hardenlab.ffmpeg names the version, checked by test.sh.
#  4. opencv built here against that FFmpeg and numpy 2, in place of the opencv-python-headless and
#     opencv-contrib-python wheels (which bundle an old FFmpeg 5.1): 4.14.0 with contrib, only the modules Frigate uses
#     (test.sh checks every cv2 name in Frigate's code), plus the upstream fix that builds it with FFmpeg 9.
#  5. Python packages with security fixes, within what Frigate accepts (pip check runs in the build); transformers
#     4.57.6 plus a backported fix (patches/), as in images/frigate; safetensors 0.9.0rc1, the first release built
#     with PyO3 0.29 (0.8.0 carries PyO3 0.28.3 and its out-of-bounds read; transformers needs safetensors installed,
#     Frigate doesn't use it): back to the final 0.9.0 when it is out.
#  6. Removed, unused by Frigate at run time: virtualenv; PyAV and faster-whisper (audio transcription does NOT work);
#     TensorFlow with keras and h5py (only for training custom classification models, which does NOT work: it bundled
#     curl, SQLite and Brotli with known vulnerabilities; classification with trained models runs on LiteRT, kept);
#     what TensorFlow and faster-whisper left behind, imported by nothing else: grpcio (it bundles zlib 1.3.2,
#     CVE-2026-85091), absl-py, Markdown, Werkzeug, CTranslate2; FFmpeg 5.0 and 7.0; curl and wget with the libraries only they used (their unfixed vulnerabilities were most of
#     the image's). Frigate's scripts used curl for local health checks and, in the Home Assistant add-on, to ask the
#     Supervisor for the WebRTC address: http-get (Python's urllib) does it, and the health check is redefined.
#  7. Debian 13 libraries with high vulnerabilities that Debian doesn't fix in its stable release, rebuilt for Debian 13
#     from the source packages of Debian unstable (the versions headed for Debian 14) that fix them: Expat, SQLite,
#     libpcap, libX11, libXrender, Kerberos, acl, ncurses. Same library ABI (no program rebuilt); sources from
#     snapshot.debian.org at a fixed date, packages built without their test suites.
#  8. Native libraries that Python wheels bundle, whose fixes would wait for a new wheel: Pillow built here against
#     Debian's libjpeg, zlib, libwebp and FreeType (Debian fixes them; the wheel carried Brotli and HarfBuzz copies)
#     with only the formats Frigate uses (no TIFF, AVIF, JPEG 2000, colour management, complex text layout, XCB);
#     lxml (ONVIF, through zeep) built here with the latest libxml2 and libxslt linked in, from checked sources and
#     without network; sherpa-onnx loads Debian's libasound instead of the copy in its wheel. pip and wheel are
#     removed at the end (unused at run time; pip carried an old setuptools of its own).
# Not in this image (base.sh, patches/frigate/): MemryX (no Python 3.13 modules); memray (developer profiling, it
# bundled OpenSSL 1.0.2k); Mesa (AMD VA-API and Vulkan decoding); Debian's Python (built from source: 3.13.18).
ARG VERSION
ARG BASE_IMAGE
ARG GO_IMAGE=golang:1.27-alpine
ARG DEBIAN_IMAGE=debian:13-slim
ARG FFMPEG_RELEASE=autobuild-2026-12-19-13-21
ARG FFMPEG_VERSION=n9.1-55-g7b14643730
ARG FFMPEG_VARIANT=linux64-gpl-shared-9.1
ARG FFMPEG_SHA256=31c2cc52c199bd7c033bd4066e9122d6b521bb6a2328eb9e95de66e0a68b39e7
ARG OPENCV_VERSION=4.14.0
ARG OPENCV_SHA256=ee8fb9b30eb60850431b4656447080e3737b56e45719c92b67f245950609f86e
ARG OPENCV_CONTRIB_SHA256=4f17abd1bc7f88e19c3380c8de7cbf2d863aced5b5ee8d8934cc7902b67d42c9
# the numpy of the Frigate built by base.sh: opencv is compiled against its headers
ARG NUMPY_VERSION=2.2.6
# Debian unstable at this date, for the source packages of BACKPORTS (source=version)
ARG PILLOW_VERSION=13.0.0
ARG PILLOW_SHA256=cdcd1ba258178f7356d74170c9a81ba4eab6a5d55748bc402a5a2a6fe6be3510
ARG LXML_VERSION=6.2.1
ARG LXML_SHA256=6cb01e7459e7a99d0e446ef323ec4e2c50549407d606756d1ed5f3e0dc82b8c6
ARG SID_SNAPSHOT=20261208T000000Z
ARG BACKPORTS="expat=2.11.0-2 sqlite3=3.54.1-2 libpcap=1.11.1-1 libx11=2:1.8.14-1 libxrender=1:0.9.13-1 krb5=1.22.3-1 acl=2.4.0-1 ncurses=6.6+20260608-2"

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
# yq 4.54.3: Frigate's scripts read its configuration with it
RUN git clone --quiet https://github.com/mikefarah/yq && cd yq \
 && git checkout --quiet f2944b823f84906a127dbd29e4c2a3e60c4e550e \
 && go get golang.org/x/net@latest golang.org/x/text@latest && go mod tidy \
 && CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o /out/yq . \
 && /out/yq --version | grep -qF "v4.54.3"

# opencv on Debian 13, as the base: the same Python (Debian's 3.13) and numpy as at run time. Static opencv libraries
# inside one cv2 module, linked to the FFmpeg libraries above (RPATH, not RUNPATH: it also covers the libraries
# FFmpeg's own libraries load) and to Debian's libjpeg, libpng and libwebp.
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
      build-essential cmake ninja-build pkg-config patch python3.13-dev python3-pip \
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
      -DPYTHON3_EXECUTABLE=/usr/bin/python3.13 \
      -DPYTHON3_NUMPY_INCLUDE_DIRS="$(python3.13 -c 'import numpy; print(numpy.get_include())')" \
      -DOPENCV_SKIP_PYTHON_LOADER=ON -DOPENCV_PYTHON3_INSTALL_PATH=/opt/opencv/python \
      -DCMAKE_INSTALL_RPATH=/usr/lib/ffmpeg/8.0/lib \
      -DCMAKE_MODULE_LINKER_FLAGS=-Wl,--disable-new-dtags -DCMAKE_SHARED_LINKER_FLAGS=-Wl,--disable-new-dtags \
 && cmake --build build && cmake --install build \
 && python3.13 -c "import sys; sys.path.insert(0, '/opt/opencv/python'); import cv2; \
print(cv2.__version__); print(cv2.getBuildInformation().split('Media I/O:')[1].split('Parallel')[0])" \
 && ldd /opt/opencv/python/cv2*.so | grep -v /usr/lib/ffmpeg/

# Debian unstable's source packages of BACKPORTS, built on Debian 13 (so they depend on Debian 13's libraries)
# Pillow and lxml from their PyPI sources (checked by sha256). lxml's static build would download zlib, libiconv,
# libxml2 and libxslt: they are given here, checked (GNOME's published sha256, zlib's signature by Mark Adler), and
# the build runs without network so nothing else can come in.
FROM ${BASE_IMAGE} AS pywheels
ARG PILLOW_VERSION
ARG PILLOW_SHA256
ARG LXML_VERSION
ARG LXML_SHA256
ADD --checksum=sha256:${PILLOW_SHA256} \
    https://files.pythonhosted.org/packages/source/p/pillow/pillow-${PILLOW_VERSION}.tar.gz /src/
ADD --checksum=sha256:${LXML_SHA256} \
    https://files.pythonhosted.org/packages/source/l/lxml/lxml-${LXML_VERSION}.tar.gz /src/
ADD --checksum=sha256:98087fd181d9070724f3fbc65c7377db03038eb92bd882374daff44940138821 \
    https://download.gnome.org/sources/libxml2/2.15/libxml2-2.15.4.tar.xz /src/libs/
ADD --checksum=sha256:9acfe68419c4d06a45c550321b3212762d92f41465062ca4ea19e632ee5d216e \
    https://download.gnome.org/sources/libxslt/1.1/libxslt-1.1.45.tar.xz /src/libs/
ADD --checksum=sha256:02dd159783677a749c04adbdd02b55b8a2bcc7e054f51b76b549199a916ad584 \
    https://github.com/madler/zlib/releases/download/v1.4/zlib-1.4.tar.gz /src/libs/
ADD --checksum=sha256:3b08f5f4f9b4eb82f151a7040bfd6fe6c6fb922efe4b1659c66ea933276965e8 \
    https://ftp.gnu.org/pub/gnu/libiconv/libiconv-1.18.tar.gz /src/libs/
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends build-essential pkg-config \
      libjpeg62-turbo-dev zlib1g-dev libfreetype-dev libwebp-dev \
 && apt-get clean && rm -rf /var/lib/apt/lists/* \
 && echo "pybind11==3.1.0 --hash=sha256:b8488090f8acffbcb6b5d6a85571a6827a0a2981ffb75e5a0b27b87c4a6b7dd0" > /tmp/build.txt \
 && PIP_BREAK_SYSTEM_PACKAGES=1 pip install --no-cache-dir --no-deps --require-hashes -r /tmp/build.txt  # Pillow's build
RUN --network=none set -eu; export PIP_BREAK_SYSTEM_PACKAGES=1; cd /src; \
    tar -xzf "pillow-${PILLOW_VERSION}.tar.gz"; tar -xzf "lxml-${LXML_VERSION}.tar.gz"; \
    pip wheel --no-deps --no-build-isolation --no-index -w /wheels "./pillow-${PILLOW_VERSION}" \
      -C tiff=disable -C lcms=disable -C jpeg2000=disable -C imagequant=disable -C raqm=disable -C xcb=disable \
      -C avif=disable -C fribidi=disable; \
    mkdir -p "lxml-${LXML_VERSION}/libs" && cp /src/libs/* "lxml-${LXML_VERSION}/libs/"; \
    CFLAGS="-O2 -fPIC" STATIC_DEPS=true LIBXML2_VERSION=2.15.4 LIBXSLT_VERSION=1.1.45 ZLIB_VERSION=1.4 LIBICONV_VERSION=1.18 \
      pip wheel --no-deps --no-build-isolation --no-index -w /wheels "./lxml-${LXML_VERSION}"; \
    ls -l /wheels

FROM ${DEBIAN_IMAGE} AS backports
ARG SID_SNAPSHOT
ARG BACKPORTS
RUN set -eu; \
    apt-get update; \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends build-essential devscripts fakeroot \
      dpkg-dev equivs ca-certificates; \
    echo "deb-src [check-valid-until=no] https://snapshot.debian.org/archive/debian/${SID_SNAPSHOT}/ sid main" \
      > /etc/apt/sources.list.d/sid-src.list; \
    echo "deb http://deb.debian.org/debian trixie-backports main" > /etc/apt/sources.list.d/backports.list; \
    apt-get update; \
    # debhelper 14 (compat level 14, libpcap) from Debian 13's official backports
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends -t trixie-backports debhelper; \
    mkdir -p /src /debs; \
    for sv in ${BACKPORTS}; do \
      src=${sv%%=*}; ver=${sv#*=}; up=${ver#*:}; up=${up%-*}; \
      cd /src; \
      apt-get source --only-source "$src=$ver" >/dev/null; \
      cd "/src/$src-$up"; \
      what=-b; \
      case "$src" in \
        # its Tcl extension for Tcl 9.0, the version Debian 13 has (unstable: 9.1); the library is the same
        sqlite3) sed -i 's/^TCLV_SECONDARY = 9\.1$/TCLV_SECONDARY = 9.0/' debian/rules; \
                 sed -i 's/tcl9\.1-dev/tcl9.0-dev/; s/libtcl9\.1/libtcl9.0/' debian/control ;; \
        # built against Debian 13's xtrans it exports 5 more internal symbols: fail on removed symbols only (level 1)
        libx11) sed -i 's/ -- -c4/ -- -c1/' debian/rules ;; \
        # its architecture-independent packages are documentation and translations, which don't build with nodoc
        krb5) what=-B ;; \
        # two rxvt-unicode terminal descriptions this build doesn't generate (terminal data only, no use in a container)
        ncurses) sed -i '/rxvt-unicode/d' debian/ncurses-base.install ;; \
      esac; \
      DEBIAN_FRONTEND=noninteractive mk-build-deps -i -r -t "apt-get -y --no-install-recommends" debian/control \
        >/tmp/deps-$src.log 2>&1 || { tail -40 /tmp/deps-$src.log; exit 1; }; \
      DEB_BUILD_OPTIONS="nocheck nodoc noautodbgsym" DEB_BUILD_PROFILES="nocheck nodoc noudeb" \
        dpkg-buildpackage "$what" -uc -us -j"$(nproc)" >/tmp/build-$src.log 2>&1 || { tail -40 /tmp/build-$src.log; exit 1; }; \
      mv /src/*.deb /debs/; \
      echo "built $src $ver"; \
    done; \
    ls /debs

FROM ${BASE_IMAGE}
ARG VERSION
ARG FFMPEG_VERSION
ARG OPENCV_VERSION
# Debian's image libraries for the opencv built above (the wheels carried their own copies)
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get -y -o Dpkg::Options::=--force-confold upgrade \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      libjpeg62-turbo libwebp7 libwebpmux3 libwebpdemux2 libasound2t64 \
 && apt-get clean && rm -rf /var/lib/apt/lists/*
# the rebuilt Debian unstable packages, for the ones installed (the source packages build more)
RUN --mount=type=bind,from=backports,source=/debs,target=/debs \
    set -e; debs=""; \
    for d in /debs/*.deb; do \
      pkg=$(dpkg-deb -f "$d" Package); \
      if dpkg-query -W -f '${db:Status-Abbrev}' "$pkg" 2>/dev/null | grep -q '^ii'; then debs="$debs $d"; fi; \
    done; \
    echo "installing:$debs"; \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends $debs; \
    dpkg --audit && apt-get check
# Pillow and lxml built above, in place of the wheels
RUN --mount=type=bind,from=pywheels,source=/wheels,target=/wheels \
    PIP_BREAK_SYSTEM_PACKAGES=1 pip install --no-cache-dir --no-deps --force-reinstall /wheels/*.whl \
 && site=/usr/local/lib/python3.13/dist-packages && test ! -e "$site/pillow.libs" \
 && python3 -c "from PIL import Image, features; import lxml.etree as e; \
assert features.check('jpg') and features.check('webp') and features.check('freetype2') and features.check('zlib'); \
assert e.LIBXML_VERSION == (2, 15, 4) and e.LIBXSLT_VERSION == (1, 1, 45), (e.LIBXML_VERSION, e.LIBXSLT_VERSION); \
print('Pillow', Image.__version__, 'lxml', e.LXML_VERSION, 'libxml2', e.LIBXML_VERSION)"
COPY --from=go /out/tempio /usr/local/tempio/bin/tempio
COPY --from=go /out/go2rtc /usr/local/go2rtc/bin/go2rtc
COPY --from=ffmpeg /out/bin/ /usr/lib/ffmpeg/8.0/bin/
COPY --from=ffmpeg /out/lib/ /usr/lib/ffmpeg/8.0/lib/
COPY --from=opencv /opt/opencv/python/ /tmp/opencv/
COPY patches/transformers-4.57.6-chat-template-path.patch /tmp/patches/
COPY http-get /usr/local/bin/http-get
COPY --from=go /out/yq /usr/local/bin/yq
# starlette >= 1.3.1 (a known exploited vulnerability) needs fastapi 0.134;
# hpack and hyperframe: the h2 that pip installs needs newer ones than Debian 13's python3-hpack and python3-hyperframe;
# transformers pinned exactly, as the patch is for that version. PIP_BREAK_SYSTEM_PACKAGES as in Frigate's own build.
# opencv: the wheels out, the module built above in (with a dist-info, so pip and SBOMs see opencv and its version).
RUN chmod 755 /usr/local/bin/yq \
 && export PIP_BREAK_SYSTEM_PACKAGES=1 \
 && pip install --no-cache-dir --upgrade \
      "fastapi>=0.134,<0.135" "starlette>=1.3.1,<2" "aiohttp>=3.14.4,<4" "cryptography>=50,<52" "joserfc>=1.7.5,<2" \
      "python-multipart>=0.0.30,<0.1" "hpack>=4.1,<5" "hyperframe>=6.1,<7" "transformers==4.57.6" \
      "safetensors==0.9.0rc1" \
 && apt-get update && apt-get install -y --no-install-recommends patch \
 && patch -p1 -d /usr/local/lib/python3.13/dist-packages < /tmp/patches/transformers-4.57.6-chat-template-path.patch \
 && apt-get purge -y patch && apt-get clean && rm -rf /var/lib/apt/lists/* /tmp/patches \
 && pip uninstall -y virtualenv av faster-whisper opencv-python-headless opencv-contrib-python \
      tensorflow-cpu keras tensorboard tensorboard-data-server h5py gast google-pasta opt-einsum termcolor libclang \
      astunparse optree namex grpcio absl-py markdown werkzeug ctranslate2 \
 && ! python3 -c "import tensorflow" 2>/dev/null \
 && for m in grpc absl markdown werkzeug ctranslate2; do ! python3 -c "import $m" 2>/dev/null || exit 1; done \
 && rm -f /usr/local/lib/python3.13/lib-dynload/_test* /usr/local/lib/python3.13/lib-dynload/xx* \
      /usr/local/lib/python3.13/lib-dynload/_ctypes_test* /usr/local/lib/python3.13/lib-dynload/_xxtestfuzz* \
 && site=/usr/local/lib/python3.13/dist-packages && rm -rf "$site/cv2" \
 && cp /tmp/opencv/cv2*.so "$site/" && rm -rf /tmp/opencv \
 && mkdir "$site/opencv-${OPENCV_VERSION}.dist-info" \
 && printf 'Metadata-Version: 2.1\nName: opencv\nVersion: %s\nSummary: OpenCV with contrib, built by hardened-images against FFmpeg %s\nLicense: Apache-2.0\n' \
      "${OPENCV_VERSION}" "${FFMPEG_VERSION}" > "$site/opencv-${OPENCV_VERSION}.dist-info/METADATA" \
 && echo hardened-images > "$site/opencv-${OPENCV_VERSION}.dist-info/INSTALLER" \
 && (cd "$site" && ls cv2*.so opencv-${OPENCV_VERSION}.dist-info/* | sed 's/$/,,/' > opencv-${OPENCV_VERSION}.dist-info/RECORD) \
 && pip check && test ! -e "$site/pillow.libs" \
 && for f in "$site"/sherpa_onnx.libs/libasound-*.so*; do ln -sf "/usr/lib/$(uname -m)-linux-gnu/libasound.so.2" "$f"; done \
 && python3 -c "import sherpa_onnx; print('sherpa-onnx with Debian libasound')" \
 && pip uninstall -y pip wheel && rm -f /usr/local/bin/pip /usr/local/bin/pip3 /usr/local/bin/pip3.* \
 && hash -r && ! python3 -c "import pip" 2>/dev/null && ! command -v pip \
 && if dpkg-query -W -f '${Package} ${Version}\n' | grep -E 'deb12|bpo12'; then echo "Debian 12 packages left" >&2; exit 1; fi \
 && rm -rf /usr/lib/ffmpeg/5.0 /usr/lib/ffmpeg/7.0 \
 && sed -i 's#curl -fsSL \\#http-get \\#' /etc/s6-overlay/s6-rc.d/go2rtc/run \
 && sed -i 's#curl --connect-timeout 10 --fail --silent --show-error --output /dev/null \(http://[^ ]*\) 2>&1#http-get --timeout 10 \1 2>\&1 >/dev/null#' \
      /etc/s6-overlay/s6-rc.d/go2rtc-healthcheck/run \
 && if grep -rnw -e curl -e wget /etc/s6-overlay /usr/local/nginx/conf; then echo "curl or wget still used" >&2; exit 1; fi \
 && apt-get purge -y --autoremove curl wget libcurl4t64 && rm -f /etc/wgetrc \
 && { http-get --timeout 1 http://127.0.0.1:9/ 2>/dev/null; [ $? -eq 1 ]; } \
 && test -x /usr/local/tempio/bin/tempio \
 && go2rtc -version && yq --version && /usr/lib/ffmpeg/8.0/bin/ffmpeg -version > /tmp/v && head -1 /tmp/v && grep -qF "version ${FFMPEG_VERSION}-" /tmp/v \
 && /usr/lib/ffmpeg/8.0/bin/ffprobe -version > /tmp/v && grep -qF "version ${FFMPEG_VERSION}-" /tmp/v && rm /tmp/v \
 && python3 -c "import cv2; assert cv2.__version__ == '${OPENCV_VERSION}', cv2.__version__; cv2.face.createFacemarkLBF(); print('opencv', cv2.__version__)" \
 && python3 -c "import fastapi, numpy, starlette; print('fastapi', fastapi.__version__, 'starlette', starlette.__version__, 'numpy', numpy.__version__)" \
 && cd /opt/frigate && python3 -c "import frigate.app, frigate.__main__; print('frigate import ok')"
ENV INCLUDED_FFMPEG_VERSIONS=8.0
# Frigate's own health check, with http-get in place of curl
HEALTHCHECK --start-period=300s --start-interval=5s --interval=15s --timeout=5s --retries=3 \
  CMD test -f /dev/shm/.frigate-is-stopping && exit 0; http-get http://127.0.0.1:5000/api/version >/dev/null || exit 1
# base.name: the official image this one replaces (test.sh and the report compare with it); that image's apt packages
# are Debian 12 under a Debian 13 /etc/os-release, so the report scans it as Debian 12 (base-grype-distro)
LABEL org.opencontainers.image.base.name="ghcr.io/blakeblackshear/frigate:${VERSION}" \
      org.opencontainers.image.title="frigate-trixie" \
      org.opencontainers.image.description="EXPERIMENT: Frigate built from source on Debian 13 (Python 3.13, numpy 2), newer FFmpeg shared with an opencv built against it, rebuilt Go tools, patched Python packages. Tested on one Intel N95 setup only" \
      org.hardenlab.base-grype-distro="debian:12" \
      org.hardenlab.ffmpeg="${FFMPEG_VERSION}"
