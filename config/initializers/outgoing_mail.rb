# frozen_string_literal: true

#
# Copyright (C) 2011 - present Instructure, Inc.
#
# This file is part of Canvas.
#
# Canvas is free software: you can redistribute it and/or modify it under
# the terms of the GNU Affero General Public License as published by the Free
# Software Foundation, version 3 of the License.
#
# Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
# WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
# A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
# details.
#
# You should have received a copy of the GNU Affero General Public License along
# with this program. If not, see <http://www.gnu.org/licenses/>.

# Initialize outgoing email configuration. See config/outgoing_mail.yml.example.


config = {
  domain: "unknowndomain.example.com",
  delivery_method: :smtp
}.merge(ConfigFile.load("outgoing_mail").to_h.symbolize_keys)

[:authentication, :delivery_method].each do |key|
  config[key] = config[key].to_sym if config.key?(key) && !config[key].is_a?(Symbol)
end

Rails.configuration.to_prepare do
  HostUrl.outgoing_email_address = config[:outgoing_address]
  HostUrl.outgoing_email_domain = config[:domain]
  HostUrl.outgoing_email_default_name = config[:default_name]

  IncomingMail::ReplyToAddress.address_pool = config[:reply_to_addresses] ||
                                              Array(HostUrl.outgoing_email_address)
  IncomingMailProcessor::MailboxAccount.default_outgoing_email = HostUrl.outgoing_email_address
  IncomingMailProcessor::MailboxAccount.reply_to_enabled = config[:reply_to_disabled].blank?
end

# Never fall back to localhost, sendmail or a notification service. Unconfigured
# installations (including database setup) can start with delivery disabled.
if Rails.env.test? || config[:delivery_method] == :test
  ActionMailer::Base.delivery_method = :test
elsif config[:delivery_method] == :smtp && config[:address].to_s.match?(/\Aemail-smtp\.[a-z0-9-]+\.amazonaws\.com(?:\.cn)?\z/)
  ActionMailer::Base.delivery_method = :smtp
  settings = config.slice(:address, :domain, :user_name, :password, :authentication)
  port = Integer(config.fetch(:port, 587))
  implicit_tls = [465, 2465].include?(port)
  ActionMailer::Base.smtp_settings = settings.merge(port:, ssl: implicit_tls, enable_starttls: !implicit_tls,
                                                   enable_starttls_auto: false, openssl_verify_mode: "peer")
else
  Rails.logger.warn("Email disabled: outgoing_mail requires an Amazon SES SMTP endpoint")
  ActionMailer::Base.delivery_method = :test
  config[:perform_deliveries] = false
end

ActionMailer::Base.perform_deliveries = config[:perform_deliveries] if config.key?(:perform_deliveries)
