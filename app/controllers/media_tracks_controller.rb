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

# Partially an API

# @API Media Objects
# @subtopic Media Tracks
#
# Closed captions added to a video MediaObject
#
# @object MediaTrack
#   {
#     "id": 42,
#     "user_id": 1,
#     "media_object_id": 14,
#     "kind": "subtitles",
#     "locale": "es",
#     "content": "1]\\n00:00:00,000 --> 00:00:01,251\nI'm spanish",
#     "created_at": "Mon, 24 Feb 2020 16:04:02 EST -05:00",
#     "updated_at": "Mon, 24 Feb 2020 16:59:05 EST -05:00",
#     "webvtt_content": "WEBVTT\n\n1]\\n00:00:00.000 --> 00:00:01.251\nI'm spanish"
#   }
#
class MediaTracksController < ApplicationController
  include Api::V1::MediaTrack
  include AttachmentHelper

  before_action :load_media_object
  before_action :check_media_permissions, only: %i[index show]
  before_action only: %i[create destroy update] do
    check_media_permissions(access_type: :update)
  end

  TRACK_SETTABLE_ATTRIBUTES = %i[kind locale content].freeze

  # @API List media tracks for a Media Object or Attachment
  #
  # List the media tracks associated with a media object or attachment
  #
  # @argument include[] [String, "content"|"webvtt_content"|"updated_at"|"created_at"]
  #   By default, index returns id, locale, kind, media_object_id, and user_id for each of the
  #   result MediaTracks. Use include[] to
  #   add additional fields. For example include[]=content
  #
  # @example_request
  #     curl https://<canvas>/api/v1/media_objects/<media_object_id>/media_tracks?include[]=content
  #         -H 'Authorization: Bearer <token>'
  #
  # @example_request
  #     curl https://<canvas>/api/v1/media_attachments/<attachment_id>/media_tracks?include[]=content
  #         -H 'Authorization: Bearer <token>'
  #
  # @returns [MediaTrack]
  def index
    response.headers["Cache-Control"] = "private, no-store"
    render json: @attachment.media_tracks_include_originals.map { |track| media_track_api_json(track, params[:include]) }
  end

  # @{not an}API Create a media track
  #
  # Create a new media track to be used as captions for different languages or deaf users.
  # For more info, {https://developer.mozilla.org/en-US/docs/HTML/HTML_Elements/track read the MDN docs}
  #
  # @argument kind [String, "subtitles"|"captions"|"descriptions"|"chapters"|"metadata"]
  #   Default is 'subtitles'.
  #
  # @argument locale [String]
  #   Language code of the track being uploaded, examples: ["en", "es", "ru"]
  #
  # @argument content [String]
  #   The contents of the track, in SRT or WebVTT format
  #
  # @argument exclude[] [String, "tracks"]
  #   Exclude the given fields in the response.
  #
  # @example_request
  #     curl https://<canvas>/media_objects/<media_object_id>/media_tracks \
  #         -F kind='subtitles' \
  #         -F locale='es' \
  #         -F content='0\n00:00:00,000 --> 00:00:01,000\nInstructor…This is the first sentence\n\n\n1\n00:00:01,000 --> 00:00:04,000\nand a second...' \
  #         -H 'Authorization: Bearer <token>'
  #
  # @example_request
  #     curl https://<canvas>/media_attachments/<attachment_id>/media_tracks \
  #         -F kind='subtitles' \
  #         -F locale='es' \
  #         -F content='0\n00:00:00,000 --> 00:00:01,000\nInstructor…This is the first sentence\n\n\n1\n00:00:01,000 --> 00:00:04,000\nand a second...' \
  #
  # @returns MediaObject | MediaTrack
  def create
    track = find_or_create_track(locale: params[:locale])
    if (file = params[:track_file])
      if file.is_a?(ActionDispatch::Http::UploadedFile) && file.size <= MediaTrack::MAX_CAPTION_BYTES
        content = file.read.force_encoding(Encoding::UTF_8).delete_prefix("\uFEFF")
        if content.valid_encoding? && !content.include?("\0") && content.include?("-->") && track.update(kind: "subtitles", content:)
          return redirect_to media_attachment_iframe_path(@attachment)
        end
      end
      return render plain: I18n.t("Choose a UTF-8 WebVTT or SRT caption file up to 295 KB."), status: :unprocessable_entity
    end
    return render json: track.errors, status: :unprocessable_entity unless track.update(params.permit(*TRACK_SETTABLE_ATTRIBUTES))

    render json: media_track_api_json(track)
  end

  # @{not an}API Get the content of a Media Track
  #
  # returns the actual content of the uploaded media track.
  #
  # @example_request
  #     curl https://<canvas>/media_objects/<media_object_id>/media_tracks/<media_track_id> \
  #          -H 'Authorization: Bearer <token>'
  #
  # @example_request
  #     curl https://<canvas>/media_attachments/<attachment_id>/media_tracks/<id> \
  #          -H 'Authorization: Bearer <token>'
  #
  def show
    track = @attachment.media_tracks_include_originals.find(params[:id])
    response.headers["Cache-Control"] = "private, no-store"
    response.headers["X-Content-Type-Options"] = "nosniff"
    render plain: track.webvtt_content, content_type: "text/vtt"
  end

  # @{not an}API Delete a Media Track
  #
  # Deletes the media track.
  #
  # @example_request
  #     curl -X DELETE https://<canvas>/media_objects/<media_object_id>/media_tracks/<id> \
  #          -H 'Authorization: Bearer <token>'
  # @example_request
  #     curl -X DELETE https://<canvas>/media_attachments/<attachment_id>/media_tracks/<id> \
  #          -H 'Authorization: Bearer <token>'
  #
  # @returns MediaObject | MediaTrack
  def destroy
    track = @attachment.media_tracks.find(params[:id])
    track.destroy!
    render json: media_track_api_json(track)
  end

  # @API Update Media Tracks
  #
  # Replace the media tracks associated with a media object or attachment with
  # the array of tracks provided in the body.
  # Update will
  # delete any existing tracks not listed,
  # leave untouched any tracks with no content field,
  # and update or create tracks with a content field.
  #
  # @argument include[] [String, "content"|"webvtt_content"|"updated_at"|"created_at"]
  #   By default, an update returns id, locale, kind, media_object_id, and user_id for each of the
  #   result MediaTracks. Use include[] to
  #   add additional fields. For example include[]=content
  #
  # @example_request
  #   curl -X PUT https://<canvas>/api/v1/media_objects/<media_object_id>/media_tracks?include[]=content \
  #     -H 'Authorization: Bearer <token>'
  #     -d '[{"locale": "en"}, {"locale": "af","content": "1\r\n00:00:00,000 --> 00:00:01,251\r\nThis is the content\r\n"}]'
  #
  # @example_request
  #   curl -X PUT https://<canvas>/api/v1/media_attachments/<attachment_id>/media_tracks?include[]=content \
  #     -H 'Authorization: Bearer <token>'
  #     -d '[{"locale": "en"}, {"locale": "af","content": "1\r\n00:00:00,000 --> 00:00:01,251\r\nThis is the content\r\n"}]'
  #
  # @returns [MediaTrack]
  def update
    tracks = JSON.parse(request.body.read)
    @attachment.with_lock do
      @attachment.media_tracks.where.not(locale: tracks.pluck("locale")).destroy_all
      tracks.each do |attributes|
        next if attributes["content"].blank?

        track = find_or_create_track(locale: attributes["locale"])
        track.update!(attributes.slice(*TRACK_SETTABLE_ATTRIBUTES.map(&:to_s)))
      end
    end
    index
  rescue ActiveRecord::RecordInvalid => e
    render json: e.record.errors, status: :unprocessable_entity
  end

  private

  def find_or_create_track(locale:)
    @attachment.media_tracks.find_or_initialize_by(locale:) do |track|
      track.user = @current_user
      track.media_object = @media_object
      track.kind = "subtitles"
    end
  end
end
