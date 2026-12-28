# Provision once for both builds. The release records the resulting image ID.
# Take only the official Ruby prefix, not the older OS or its native libraries.
FROM ruby:4.0-slim-bookworm@sha256:dc55d62d20a2260a19b16a2a74d12ee2adff854401b132ed3e4d44b15f0d1662 AS ruby
FROM ubuntu:26.04@sha256:a8417def3fc37c2d8cf513fe69ef871d415a45a27847779fae461c5047710edd
COPY --from=ruby /usr/local/ /usr/local/
RUN --mount=type=bind,from=ruby,source=/etc/ssl/certs/ca-certificates.crt,target=/tmp/bootstrap.crt \
    set -eu; \
    sed -i 's,http://,https://,g' /etc/apt/sources.list.d/ubuntu.sources; \
    apt-get -o Acquire::https::CaInfo=/tmp/bootstrap.crt update; \
    DEBIAN_FRONTEND=noninteractive apt-get -o Acquire::https::CaInfo=/tmp/bootstrap.crt install -y --no-install-recommends \
      ca-certificates=20261130ubuntu0.26.04.1 curl=8.18.0-1ubuntu2.9 \
      login=1:4.16.0-2+really2.41.3-3ubuntu2.4 passwd=1:4.17.4-2ubuntu3.2 \
      bubblewrap=0.11.1-1ubuntu0.3 unzip=6.0-29ubuntu1 file=1:5.46-5build2 \
      tzdata=2026f-0ubuntu0.26.04.1 postgresql-client-18=18.7-0ubuntu0.26.04.1 libpq-dev=18.7-0ubuntu0.26.04.1 \
      build-essential=12.12ubuntu2.26.04.2 git=1:2.53.0-1ubuntu1.2 pkg-config=2.5.1-4 \
      libidn-dev=1.43-2ubuntu0.26.04.1 libyaml-dev=0.2.5-2build3 libffi-dev=3.5.2-4 \
      libssl-dev=3.5.5-1ubuntu3.8 zlib1g-dev=1:1.3.dfsg+really1.3.1-1ubuntu3.2 \
      libxmlsec1-dev=1.3.9-1 libxmlsec1-openssl1=1.3.9-1 shared-mime-info=2.4-5build3 \
      imagemagick=8:7.1.2.18+dfsg1-1 \
      libreoffice-writer=4:26.2.7.3-0ubuntu0.26.04.1 libreoffice-calc=4:26.2.7.3-0ubuntu0.26.04.1 \
      libreoffice-draw=4:26.2.7.3-0ubuntu0.26.04.1 libreoffice-impress=4:26.2.7.3-0ubuntu0.26.04.1 \
      fonts-liberation=1:2.1.5-3build1 poppler-utils=26.01.0-2ubuntu0.3; \
    ldconfig; \
    ruby -ropenssl -ryaml -rfiddle -rzlib -rbundler -e 'puts RUBY_DESCRIPTION'; \
    bwrap --version; \
    dpkg-query -W > /usr/local/share/contesthub-system-packages.tsv; \
    rm -rf /var/lib/apt/lists/*; \
    groupadd --gid 9999 docker; \
    useradd --uid 9999 --gid docker --create-home --shell /bin/bash docker; \
    install -d -o docker -g docker /usr/src/app /home/docker/.bundle
ENV HOME=/home/docker LANG=C.UTF-8 GEM_HOME=/home/docker/.gem/ruby/3.4.0 \
    BUNDLE_APP_CONFIG=/home/docker/.bundle \
    PATH=/home/docker/.gem/ruby/3.4.0/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
USER docker
