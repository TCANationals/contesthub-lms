# Only the dependency installers need network access.
ARG RUBY_BASE=contesthub-ruby-base:local
FROM node:26-bookworm@sha256:46b1474ea201f33d5e7e48161021d9951de265d886ec0e638ebfb430ac3e84be AS source
WORKDIR /source
SHELL ["/bin/bash", "-eo", "pipefail", "-c"]
# Node 26 no longer ships Yarn Classic. Verify the packageManager pin before extraction.
COPY package.json ./
RUN set -eu; \
    pin=$(node -p 'require("./package.json").packageManager.slice("yarn@".length)'); \
    curl -fsSL "https://registry.npmjs.org/yarn/-/yarn-${pin%+*}.tgz" -o /tmp/yarn.tgz; \
    echo "${pin##*sha512.}  /tmp/yarn.tgz" | sha512sum --strict --check; \
    mkdir /opt/yarn; \
    tar -xzf /tmp/yarn.tgz -C /opt/yarn --strip-components=1; \
    ln -s /opt/yarn/bin/yarn /usr/local/bin/yarn; \
    rm /tmp/yarn.tgz
COPY . .

FROM source AS client
RUN sh script/contesthub/js_install
ENV SKIP_SOURCEMAPS=1 RAYON_NUM_THREADS=4
RUN --network=none mkdir -p config/locales/generated && yarn run i18n:extract && \
    yarn run graphql:codegen && yarn run build:packages

FROM ${RUBY_BASE} AS base
WORKDIR /usr/src/app
ENV RAILS_ENV=production CANVAS_RAILS=8.0 DISABLE_SPRING=1 \
    GEM_HOME=/home/docker/contesthub/gems GEM_PATH=/home/docker/contesthub/gems \
    BUNDLE_PATH=/home/docker/contesthub/bundle BUNDLE_APP_CONFIG=/home/docker/.bundle \
    BUNDLE_FROZEN=true BUNDLE_WITHOUT=development:test \
    PATH=/home/docker/contesthub/gems/bin:$PATH

FROM base AS backend
COPY --from=source --chown=docker:docker /source/Gemfile /source/Gemfile.lock /source/Rakefile /source/config.ru /source/LICENSE ./
# Keep package archives in the build stages, not the application image.
COPY --from=source --chown=docker:docker /source/config/canvas_rails_switcher.rb ./config/
COPY --from=source --chown=docker:docker /source/script/contesthub ./script/contesthub
RUN --mount=type=bind,source=vendor/contesthub/ruby,target=/mirror \
    BUNDLE_JOBS=4 sh script/contesthub/ruby_install /mirror && \
    rm -rf vendor/cache "$BUNDLE_PATH"/ruby/*/cache script/contesthub
# Only remove expired JWT samples from generated usage comments. The pinned
# source hash forces review on SDK updates. Leave the image scanner unfiltered.
RUN --network=none set -eu; \
    client="$(bundle info aws-sdk-core --path)/lib/aws-sdk-ssooidc/client.rb"; \
    printf '%s  %s\n' 2fedc9069dbfb5a70943be7fe2e06902363ba59b38fdbdd4b71d158c2c741249 "$client" | sha256sum --strict --check --quiet; \
    sed -i -E '754s/^ *#.*/#/;790s/^ *#.*/#/;802s/^ *#.*/#/;830s/^ *#.*/#/' "$client"
COPY --from=source --chown=docker:docker /source/app ./app
COPY --from=source --chown=docker:docker /source/bin ./bin
COPY --from=source --chown=docker:docker /source/config ./config
COPY --from=source --chown=docker:docker /source/db ./db
COPY --from=source --chown=docker:docker /source/lib ./lib
COPY --from=source --chown=docker:docker /source/public ./public
COPY --from=source --chown=docker:docker /source/script/delayed_job ./script/
COPY --from=client --chown=docker:docker /source/config/locales/generated ./config/locales/generated
RUN --network=none I18N_JS_PRECOMPILED=1 bundle exec rake i18n:generate_js && \
    test -s public/javascripts/translations/en.json

FROM client AS assets
COPY --from=backend /usr/src/app/public/javascripts/translations ./public/javascripts/translations
RUN --network=none yarn run gulp rev && yarn run build:css:compressed && yarn run webpack-production && \
    test -s public/dist/rev-manifest.json

FROM backend AS compiled
COPY --from=assets --chown=docker:docker /source/public/dist ./public/dist
RUN --network=none bundle exec rake css:defaults

FROM base AS runtime
USER root
# Native gems are already compiled. Do not ship the build toolchain or
# Linux development headers as part of the runnable filesystem.
# Ubuntu includes an unmanaged Pebble supervisor; Puma and workers run directly.
RUN --network=none rm -f /usr/bin/pebble && \
    target="$(gcc -dumpmachine | tr _ -)" && \
    DEBIAN_FRONTEND=noninteractive apt-get -o Dir::Etc::SourceParts=- \
    --no-download --no-auto-remove -y purge build-essential linux-libc-dev make \
      gcc gcc-15 "gcc-$target" "gcc-15-$target" g++ g++-15 "g++-$target" "g++-15-$target" && \
    dpkg-query -W > /usr/local/share/contesthub-system-packages.tsv
COPY --from=backend /home/docker/contesthub /home/docker/contesthub
COPY --from=backend /home/docker/.bundle /home/docker/.bundle
COPY --from=compiled /usr/src/app ./
ENV RAILS_SERVE_STATIC_FILES=1 CANVAS_KEY_DIRECTORY=/var/lib/contesthub/keys
ARG REVISION
RUN --network=none echo "$REVISION" | grep -Eq '^[a-f0-9]{40}$' && printf '%s\n' "$REVISION" > VERSION && \
    mkdir -p tmp/files tmp/pids log && chown -R docker:docker tmp log && \
    install -d -m 0700 -o docker -g docker "$CANVAS_KEY_DIRECTORY" && \
    for name in security database domain redis cache_store delayed_jobs file_store amazon_s3 outgoing_mail dynamic_settings; do \
      ln -s "/run/canvas/$name.yml" "config/$name.yml"; \
    done
USER docker
EXPOSE 3000
CMD ["bundle", "exec", "puma", "-C", "config/puma.rb", "-b", "tcp://0.0.0.0:3000"]
