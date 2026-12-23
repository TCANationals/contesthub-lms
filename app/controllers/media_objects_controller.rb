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
#

# @API Media Objects
#
class MediaObjectsController < ApplicationController
  include Api::V1::MediaObject
  include AttachmentHelper

  before_action :load_media_object, except: :index
  before_action :check_media_permissions, except: %i[index update_media_object]
  before_action(only: :update_media_object) { check_media_permissions(access_type: :update) }

  # @API List Media Objects
  #
  # Returns media objects created by the user making the request. When
  # using the second version, returns media objects associated with
  # the given course.
  #
  # @argument sort [String, "title"|"created_at"]
  #   Field to sort on. Default is "title"
  #
  #   title:: sorts by file display name.
  #
  #   created_at:: sorts on the object's creation time.
  # @argument order [String, "asc"|"desc"]
  #   Sort direction. Default is "asc"
  #
  # @argument exclude[] [String, "sources"|"tracks"]
  #   Omit sources or tracks from the response.
  #
  # @example_request
  #     curl https://<canvas>/api/v1/media_objects?exclude[]=sources&exclude[]=tracks \
  #          -H 'Authorization: Bearer <token>'
  #
  #     curl https://<canvas>/api/v1/courses/17/media_objects?exclude[]=sources&exclude[]=tracks \
  #          -H 'Authorization: Bearer <token>'
  #
  # @returns [MediaObject]
  def index
    url = if params[:course_id]
            context = Course.find(params[:course_id])
            api_v1_course_media_attachments_url
          elsif params[:group_id]
            context = Group.find(params[:group_id])
            api_v1_group_media_attachments_url
          else
            api_v1_media_attachments_url
          end
    context ||= @current_user
    if context != @current_user && !Folder.root_folders(context).first&.grants_right?(@current_user, :read_contents)
      return render_unauthorized_action
    end

    scope = Attachment.not_deleted.is_media_object.where(context:).preload(:media_object_by_media_id)
    scope = Attachment.search_by_attribute(scope, :display_name, params[:search_term], normalize_unicode: true)
    order = params[:sort] == "created_at" ? :created_at : :display_name
    scope = scope.order(order => (params[:order] == "desc" ? :desc : :asc), :id => :asc)
    render json: Api.paginate(scope, self, url).filter_map { |file|
      next unless file.media_object_by_media_id&.active? && file.media_accessible_to?(@current_user, session)

      media_attachment_api_json(file, @current_user, session, Array(params[:exclude]))
    }
  end

  def show
    response.headers["Cache-Control"] = "private, no-store"
    render json: media_attachment_api_json(@attachment, @current_user, session)
  end

  def update_media_object
    return head :bad_request if params[:user_entered_title].blank?

    title = CanvasTextHelper.truncate_text(params[:user_entered_title], max_length: 255)
    @attachment.update!(display_name: title)
    render json: media_attachment_api_json(@attachment, @current_user, session, %w[sources tracks])
  end

  def media_object_inline
    iframe_media_player
  end

  def media_object_redirect
    @attachment_authorization = { attachment: @attachment, permission: %i[read download] }
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Cache-Control"] = "private, no-store"
    response.headers["Content-Security-Policy"] = "default-src 'none'; media-src 'self'"
    if @attachment.stored_locally?
      serve_local_recording
    else
      render_or_redirect_to_stored_file(attachment: @attachment, inline: true)
      response.headers["Cache-Control"] = "private, no-store"
    end
  end

  def iframe_media_player
    @tracks = @attachment.media_tracks_include_originals
    @can_edit_captions = @attachment.grants_right?(@current_user, session, :update)
    response.headers["Cache-Control"] = "private, no-store"
    response.headers["Content-Security-Policy"] = "default-src 'none'; media-src 'self'; style-src 'unsafe-inline'; form-action 'self'"
    render "context/media_object_inline", layout: false
  end

  private

  # Browsers use single byte ranges to probe metadata and seek without buffering the entire file.
  def serve_local_recording
    path = @attachment.full_filename
    size = File.size(path)
    response.headers["Accept-Ranges"] = "bytes"
    ranges = Rack::Utils.get_byte_ranges(request.headers["Range"], size)
    if ranges&.empty?
      response.headers["Content-Range"] = "bytes */#{size}"
      return head :range_not_satisfiable
    end
    options = { type: @attachment.content_type, disposition: "inline", filename: @attachment.display_name }
    return send_file(path, **options) unless ranges&.one?

    range = ranges.first
    send_file_headers!(options)
    response.headers["Content-Range"] = "bytes #{range.first}-#{range.last}/#{size}"
    response.headers["Content-Length"] = range.size.to_s
    self.status = :partial_content
    self.response_body = Enumerator.new do |stream|
      File.open(path, "rb") do |file|
        file.seek(range.first)
        remaining = range.size
        while remaining.positive? && (chunk = file.read([remaining, 64.kilobytes].min))
          stream << chunk
          remaining -= chunk.bytesize
        end
      end
    end
  end
end
