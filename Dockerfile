# syntax=docker/dockerfile:1
FROM debian:bookworm-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c AS builder
ENV DEBIAN_FRONTEND=noninteractive

ARG IM_VERSION=7.1.2-38
ARG IM_TARBALL_SHA256=87b7fa4c3190143d77acf1ecf0006f2ac8b492bccbab018f7189ed0cc82e1605

RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        build-essential \
        pkg-config \
        libfreetype6-dev \
        libheif-dev \
        libjbig-dev \
        libjpeg62-turbo-dev \
        libpng-dev \
        libtiff-dev \
        libwebp-dev \
        libx11-dev \
        libxml2-dev \
    && \
    mkdir -p /tmp/imagemagick-src && \
    curl --retry 3 -fsSL "https://github.com/ImageMagick/ImageMagick/archive/refs/tags/${IM_VERSION}.tar.gz" -o /tmp/imagemagick.tar.gz && \
    echo "${IM_TARBALL_SHA256}  /tmp/imagemagick.tar.gz" | sha256sum -c - && \
    tar zx --strip-components 1 -C /tmp/imagemagick-src -f /tmp/imagemagick.tar.gz && \
    cd /tmp/imagemagick-src && \
    ./configure --without-magick-plus-plus --disable-docs --disable-static && \
    make -j"$(nproc)" && \
    make install && \
    ldconfig && \
    rm -rf /tmp/imagemagick-src /tmp/imagemagick.tar.gz && \
    rm -rf /var/lib/apt/lists/*

FROM debian:bookworm-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
        fonts-dejavu \
        fonts-noto \
        libgomp1 \
        libfreetype6 \
        libheif1 \
        libjbig0 \
        libjpeg62-turbo \
        libpng16-16 \
        libtiff6 \
        libwebp7 \
        libwebpdemux2 \
        libwebpmux3 \
        libx11-6 \
        libxml2 \
    && \
    rm -rf /var/lib/apt/lists/*

RUN groupadd --system --gid 10001 imagemagick && \
    useradd --system --uid 10001 --gid imagemagick --create-home --home-dir /home/imagemagick imagemagick && \
    install -d -o imagemagick -g imagemagick /app

COPY --from=builder /usr/local/ /usr/local/
# ImageMagick 7.1.2-36 lists only named policies in magick -list policy.
RUN set -eux; \
    policy_file=/usr/local/etc/ImageMagick-7/policy.xml; \
    tmp_file="$(mktemp)"; \
    awk ' \
        /^[[:space:]]*<\/policymap>[[:space:]]*$/ { \
            closing_tag_count++; \
            print "  <!-- Keep upstream hardening and add container-specific limits for untrusted input. -->"; \
            print "  <policy domain=\"resource\" name=\"memory\" value=\"512MiB\"/>"; \
            print "  <policy domain=\"resource\" name=\"map\" value=\"1GiB\"/>"; \
            print "  <policy domain=\"resource\" name=\"disk\" value=\"2GiB\"/>"; \
            print "  <policy domain=\"resource\" name=\"area\" value=\"128MP\"/>"; \
            print "  <policy domain=\"resource\" name=\"time\" value=\"120\"/>"; \
            print "  <policy domain=\"resource\" name=\"thread\" value=\"4\"/>"; \
            print "  <policy domain=\"path\" rights=\"none\" pattern=\"@*\"/>"; \
            print "  <policy domain=\"delegate\" rights=\"none\" pattern=\"URL\"/>"; \
            print "  <policy domain=\"delegate\" rights=\"none\" pattern=\"HTTP\"/>"; \
            print "  <policy domain=\"delegate\" rights=\"none\" pattern=\"HTTPS\"/>"; \
            print "  <policy domain=\"coder\" rights=\"none\" pattern=\"PDF\"/>"; \
            print "  <policy domain=\"coder\" rights=\"none\" pattern=\"PS\"/>"; \
            print "  <policy domain=\"coder\" rights=\"none\" pattern=\"PS2\"/>"; \
            print "  <policy domain=\"coder\" rights=\"none\" pattern=\"PS3\"/>"; \
            print "  <policy domain=\"coder\" rights=\"none\" pattern=\"EPS\"/>"; \
            print "  <policy domain=\"coder\" rights=\"none\" pattern=\"XPS\" name=\"deny-xps\"/>"; \
        } \
        { print } \
        END { \
            if (closing_tag_count != 1) { \
                printf "Expected exactly one </policymap> tag, found %d.\n", closing_tag_count > "/dev/stderr"; \
                exit 1; \
            } \
        } \
    ' "$policy_file" > "$tmp_file"; \
    validation_directory="$(mktemp -d)"; \
    install -m 0644 "$tmp_file" "$validation_directory/policy.xml"; \
    policy_list="$(LD_LIBRARY_PATH=/usr/local/lib MAGICK_CONFIGURE_PATH="$validation_directory" magick -list policy)"; \
    printf '%s\n' "$policy_list" | grep -Fq 'pattern: XPS'; \
    for required_policy in \
        'domain="resource" name="memory" value="512MiB"' \
        'domain="resource" name="map" value="1GiB"' \
        'domain="resource" name="disk" value="2GiB"' \
        'domain="resource" name="area" value="128MP"' \
        'domain="resource" name="time" value="120"' \
        'domain="resource" name="thread" value="4"' \
        'domain="path" rights="none" pattern="@*"' \
        'domain="delegate" rights="none" pattern="URL"' \
        'domain="delegate" rights="none" pattern="HTTP"' \
        'domain="delegate" rights="none" pattern="HTTPS"' \
        'domain="coder" rights="none" pattern="PDF"' \
        'domain="coder" rights="none" pattern="PS"' \
        'domain="coder" rights="none" pattern="PS2"' \
        'domain="coder" rights="none" pattern="PS3"' \
        'domain="coder" rights="none" pattern="EPS"' \
        'domain="coder" rights="none" pattern="XPS" name="deny-xps"'; \
    do \
        grep -Fq "$required_policy" "$tmp_file" || { \
            printf 'Missing required ImageMagick policy: %s\n' "$required_policy" >&2; \
            exit 1; \
        }; \
    done; \
    install -m 0644 "$tmp_file" "$policy_file"; \
    rm -rf "$validation_directory" "$tmp_file"
RUN ldconfig

ENV HOME=/home/imagemagick
WORKDIR /app
USER imagemagick:imagemagick
