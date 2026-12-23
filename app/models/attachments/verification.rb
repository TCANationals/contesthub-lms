# frozen_string_literal: true

#
# Copyright (C) 2015 - present Instructure, Inc.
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

class Attachments::Verification
  # Attachment verifiers are tokens that can be added to attachment URLs that give
  # the holder of the URL the ability to read an attachment without having an
  # authenticated session. Verifiers capture in them the user id of the current user,
  # the context where the user is viewing the content, and an expiration date.

  attr_reader :attachment

  def initialize(attachment)
    @attachment = attachment
  end

  # Creates a signed verifier for the attachment and specified user. This verifier
  # can be used in attachment URLs to create a signed URL for access in
  # non-authenticated scenarios (such as via the API, mobile, etc).
  #
  # @param user (User) - The user granted access to the attachment
  # @param opts[context] (String) - The context where the verifier is created. This is optional
  #   and normally the asset_string of an AR object.
  # @param opts[expires] (Time) - When the verifier should expire. Omit for no expiration
  #
  # Returns the verifier as a string.
  def verifier_for_user(user, opts = {})
    body = {
      id: attachment.global_id,
      ctx: opts[:context]
    }

    if user
      body[:user_id] = user.global_id
    end
    CanvasSecurity.create_jwt(body, opts[:expires])
  end

  # Decodes a verifier and asserts its validity (but does not check permissions!). You
  # probably want to use `valid_verifier_for_permission?`.
  #
  # @param verifier (String) - The verifier
  #
  # Returns nil if the verifier could not be decoded for whatever reason, and returns
  # a Hash of the body contents if it can.
  def decode_verifier(verifier)
    begin
      body = CanvasSecurity.decode_jwt(verifier)
      if body[:id] != attachment.global_id
        InstStatsd::Statsd.distributed_increment("attachments.token_verifier_id_mismatch")
        Rails.logger.warn("Attachment verifier token id mismatch. token id: #{body[:id]}, attachment id: #{attachment.global_id}")
        return nil
      end

      InstStatsd::Statsd.distributed_increment("attachments.token_verifier_success")
    rescue CanvasSecurity::TokenExpired
      InstStatsd::Statsd.distributed_increment("attachments.token_verifier_expired")
      Rails.logger.warn("Attachment verifier token expired")
      return nil
    rescue CanvasSecurity::InvalidToken
      InstStatsd::Statsd.distributed_increment("attachments.token_verifier_invalid")
      Rails.logger.warn("Attachment verifier token invalid")
      return nil
    end

    body
  end

  # Decodes a verifier and checks the user of the verifier has permission to access
  # the attachment.
  #
  # @param verifier (String) - The verifier
  # @param permission (Symbol) - Either :read or :download
  #
  # Returns a boolean
  def valid_verifier_for_permission?(verifier, permission, root_account, session = {}, request: nil, files_domain: false)
    return false unless verifier.is_a?(String)

    # Support for legacy verifiers.
    # if we have a uuid-sized verifier that doesn't match, see whether it matches a related attachment
    # (meaning another copy of the same file, to deal with a question bank migration issue in which
    # the source file's verifier remains in the URL)
    if !root_account.feature_enabled?(:disable_file_verifier_access) && (ActiveSupport::SecurityUtils.secure_compare(verifier, attachment.uuid) ||
             (verifier.length == attachment.uuid.length && attachment.related_attachments.where(uuid: verifier).exists?))
      monitor_uuid_verifier_usage(request) if request
      monitor_cross_domain_access(request, files_domain) if request
      return true
    end

    body = decode_verifier(verifier)
    if body.nil?
      return false
    end

    # Never interpret a retired delegated permission as a public download.
    return false if body[:pm]
    return true unless body[:user_id]

    attachment.grants_right?(User.find(body[:user_id]), session, permission)
  end

  # TODO: Remove this method once disable_file_verifier_access flag is enabled everywhere
  def monitor_cross_domain_access(request, files_domain)
    return unless Account.site_admin.feature_enabled? :log_cross_domain_file_access
    return unless request&.referer.present?
    return if files_domain

    begin
      referrer_uri = URI.parse(request.referer)
      referrer_host = referrer_uri.host
      request_host = request.host

      return if referrer_host == request_host

      # Only monitor if the referrer is from a different Canvas account
      referrer_account = LoadAccount.from_host(referrer_host)
      return unless referrer_account

      request_account = LoadAccount.from_host(request_host)
      return unless request_account

      return if referrer_account.id == request_account.id

      InstStatsd::Statsd.event(
        "File accessed from different Canvas domain",
        "Referrer host: #{referrer_host}, Request host: #{request_host}",
        type: "cross_domain_file_access",
        alert_type: :warning
      )
    rescue URI::InvalidURIError
      Rails.logger.debug("Invalid referrer URI")
    end
  end

  # TODO: Remove this method once disable_file_verifier_access flag is enabled everywhere
  def monitor_uuid_verifier_usage(request)
    return unless Account.site_admin.feature_enabled? :log_uuid_verifier_usage

    referrer = request&.referer

    begin
      referrer_host = URI.parse(referrer).host if referrer.present?

      InstStatsd::Statsd.event(
        "File accessed with UUID verifier",
        "Referrer host: #{referrer_host}, Request host: #{request&.host}",
        type: "uuid_verifier_usage",
        alert_type: :info
      )
    rescue URI::InvalidURIError
      Rails.logger.debug("Invalid referrer URI")
    end
  end
end
