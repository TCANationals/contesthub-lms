# Build the test environment separately; never derive production from it.
ARG RUBY_BASE=contesthub-ruby-base:local
FROM ${RUBY_BASE}
USER root
WORKDIR /usr/src/app
SHELL ["/bin/bash", "-eo", "pipefail", "-c"]
COPY --chown=docker:docker . .
COPY --chown=docker:docker build/test/*.yml config/
USER docker
ENV RAILS_ENV=test TEST_CACHE_CLASSES=1 DISABLE_SPRING=1 BUNDLE_FROZEN=true
RUN BUNDLE_JOBS=4 sh script/contesthub/ruby_install
CMD ["bash", "-ec", "bundle exec rake db:migrate && bundle exec rspec spec/integration/contesthub_contract_spec.rb spec/initializers/periodic_jobs_spec.rb spec/controllers/private_documents_controller_spec.rb spec/controllers/login/saml_controller_spec.rb spec/models/content_migration/archive_conflicts_spec.rb spec/models/content_migration/native_quiz_spec.rb spec/lib/cc/cartridge_integrity_spec.rb spec/lib/private_document_renderer_spec.rb spec/lib/score_statistics_generator_spec.rb spec/views/gradebooks/speed_grader.html.erb_spec.rb spec/views/users/user_dashboard.html.erb_spec.rb spec/views/wiki_pages/show.html.erb_spec.rb"]
