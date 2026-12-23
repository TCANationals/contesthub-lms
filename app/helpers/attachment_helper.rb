# frozen_string_literal: true

#
# Copyright (C) 2012 - present Instructure, Inc.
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
#

module AttachmentHelper
  # returns a string of html attributes suitable for use with $.loadDocPreview
  def doc_preview_attributes(attachment, attrs = {})
    attrs[:document_preview_url] = attachment.document_preview_url(**attrs.slice(:submission_id, :attempt))
    attrs[:attachment_name] = attachment.display_name
    attrs[:attachment_id] = attachment.id
    attrs[:mimetype] = attachment.mimetype
    context_name = url_helper_context_from_object(attachment.context)
    url_helper = "#{context_name}_file_inline_view_path"
    if respond_to?(url_helper)
      attrs[:attachment_view_inline_ping_url] = send(url_helper, attachment.context, attachment.id)
    end
    if attachment.pending_upload? || attachment.processing?
      attrs[:attachment_preview_processing] = true
    end
    attrs.map do |attr, val|
      %(data-#{attr}="#{ERB::Util.html_escape(val)}")
    end.join(" ").html_safe # rubocop:disable Rails/OutputSafety
  end

  def media_preview_attributes(attachment)
    "data-attachment_id=#{attachment.id}"
  end

  def sf_verifier_match?(attachment, access_type)
    return false unless @access_verifier

    access_permission = (@access_verifier[:permission] == "download") ? %w[download read] : Array(@access_verifier[:permission])
    @sf_verifier_match ||= @access_verifier && access_permission.include?(access_type.to_s) && @access_verifier[:attachment_id] == attachment.global_id.to_s
  end

  def doc_preview_json(attachment, locked_for_user: false)
    return {} if locked_for_user

    { document_preview_url: attachment.document_preview_url }
  end

  def load_media_object
    if request.path_parameters[:attachment_id]
      @attachment = Attachment.not_deleted.find(request.path_parameters[:attachment_id])
      @media_object = @attachment.media_object_by_media_id
    else
      id = request.path_parameters[:media_object_id] || request.path_parameters[:id]
      @media_object = MediaObject.active.by_media_id(id).take!
      @attachment = @media_object.attachment
    end
    raise ActiveRecord::RecordNotFound unless @media_object&.active? && @attachment&.previewable_media? && !@attachment.deleted? && !@attachment.pending_upload? && !@attachment.errored?
  end

  def check_media_permissions(access_type: :download)
    allowed = if access_type == :update
                @attachment.grants_right?(@current_user, session, :update)
              else
                @attachment.media_accessible_to?(@current_user, session) ||
                  (params[:location].is_a?(String) && AttachmentAssociation.verify_access(params[:location], @attachment, @current_user, session))
              end
    render_unauthorized_action unless @current_user && allowed
  end

  def access_allowed(attachment:, user:, access_type:, no_error_on_failure: false)
    return true if sf_verifier_match?(attachment, access_type) || access_via_location?(attachment, user, access_type)

    if params[:verifier] && !params[:location]
      verifier_checker = Attachments::Verification.new(attachment)
      return true if verifier_checker.valid_verifier_for_permission?(
        params[:verifier],
        access_type,
        @domain_root_account,
        session,
        request:,
        files_domain: @files_domain
      )
    end

    submissions = attachment.attachment_associations.where(context_type: "Submission").preload(:context)
                            .filter_map(&:context)
    return true if submissions.any? { |submission| submission.grants_right?(user, session, access_type) }

    no_error_on_failure ? attachment.grants_right?(user, session, access_type) : authorized_action(attachment, user, access_type)
  end

  def access_via_location?(attachment, user, access_type)
    location = params[:location]
    if location && [:read, :download].include?(access_type)
      if location.start_with?("avatar_")
        avatar_user = User.find_by(id: location.split("_").last)
        return avatar_user&.allow_avatar_access?(attachment) || false
      else
        return AttachmentAssociation.verify_access(location, attachment, user, session)
      end
    end

    false
  end

  def render_or_redirect_to_stored_file(attachment:, verifier: nil, inline: false, options: {})
    can_proxy = inline && attachment.can_be_proxied?
    must_proxy = inline && csp_enforced? && attachment.mime_class == "html"
    direct = attachment.stored_locally? || can_proxy || must_proxy

    # up here to preempt files domain redirect
    if attachment.instfs_hosted? && file_location_mode? && !direct
      url = if inline
              authenticated_inline_url(attachment, options:)
            else
              authenticated_download_url(attachment, options:)
            end
      render_file_location(url)
      return
    end

    set_cache_header(attachment, direct)
    if safer_domain_available?
      redirect_to safe_domain_file_url(attachment,
                                       host_and_shard: @safer_domain_host,
                                       verifier:,
                                       download: !inline,
                                       authorization: @attachment_authorization,
                                       query_params: options.slice(:location))
    elsif attachment.stored_locally?
      @headers = false if @files_domain
      send_file(attachment.full_filename, type: attachment.content_type_with_encoding, disposition: (inline ? "inline" : "attachment"), filename: attachment.display_name)
    elsif can_proxy
      body = attachment.open.read
      add_csp_for_file if attachment.mime_class == "html"
      send_file_headers!(length: body.length, filename: attachment.filename, disposition: "inline", type: attachment.content_type_with_encoding)
      render body:
    elsif must_proxy
      render 400, text: I18n.t("It's not allowed to redirect to HTML files that can't be proxied while Content-Security-Policy is being enforced")
    elsif inline
      redirect_to authenticated_inline_url(attachment, options:)
    else
      redirect_to authenticated_download_url(attachment, options:)
    end
  end

  # checks if for the current root account there's a 'files' domain
  # defined and tried to use that.  This way any files that we stream through
  # a canvas URL are at least on a separate subdomain and the javascript
  # won't be able to access or update data with AJAX requests.
  def safer_domain_available?
    if !@files_domain && request.host_with_port != HostUrl.file_host(@domain_root_account, request.host_with_port)
      @safer_domain_host = HostUrl.file_host_with_shard(@domain_root_account, request.host_with_port)
    end
    !!@safer_domain_host
  end

  def set_cache_header(attachment, direct)
    # TODO: [RECNVS-73]
    # instfs JWTs cannot be shared across users, so we cannot cache them across
    # users. while most browsers will only service one user and caching
    # independent of user would not be detrimental, we cannot guarantee that.
    # so we can't let the browser cache the instfs redirect. we should still
    # investigate opportunities to reuse JWTs when the same user requests the
    # same file within a reasonable window of time, so that the URL redirected
    # too can still take advantage of browser caching.
    unless (attachment.instfs_hosted? && !direct) || attachment.content_type&.start_with?("text") || attachment.extension == ".html" || attachment.extension == ".htm"
      cancel_cache_buster
      # set cache to expire whenever the s3 url does (or one day if local or inline proxy), max-age take seconds, and Expires takes a date
      ttl = direct ? 1.day : attachment.url_ttl
      response.headers["Cache-Control"] = "private, max-age=#{ttl.seconds}"
      response.headers["Expires"] = ttl.from_now.httpdate
    end
  end

  def file_index_scope(context_or_folder, current_user, params)
    params[:sort] ||= params[:sort_by]
    params[:include] = Array(params[:include])
    params[:include] << "user" if params[:sort] == "user"

    scope = Attachments::ScopedToUser.new(context_or_folder, current_user).scope
    scope = scope.preload(:user) if params[:include].include?("user") && params[:sort] != "user"
    scope = scope.preload(:usage_rights) if params[:include].include?("usage_rights")

    scope = Attachment.search_by_attribute(scope, :display_name, params[:search_term], normalize_unicode: true) if params[:search_term].present?
    scope = scope.by_content_types(Array(params[:content_types])) if params[:content_types].present?
    scope = scope.by_exclude_content_types(Array(params[:exclude_content_types])) if params[:exclude_content_types].present?
    scope = scope.for_category(params[:category]) if params[:category].present?
    scope
  end
end
