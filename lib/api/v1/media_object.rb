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

API_MEDIA_OBJECT_JSON_OPTS = {
  only: %w[media_id created_at media_type].freeze,
}.freeze

module Api::V1::MediaObject
  def media_attachment_api_json(attachment, current_user, session, exclude = [])
    media = attachment.media_object_by_media_id
    api_json(media, current_user, session, API_MEDIA_OBJECT_JSON_OPTS).tap do |json|
      json["id"] = attachment.id
      json["title"] = attachment.display_name
      json["display_name"] = attachment.display_name
      json["filename"] = attachment.filename
      json["media_entry_id"] = attachment.media_entry_id
      json["content_type"] = attachment.content_type
      json["date"] = attachment.created_at
      json["href"] = media_attachment_iframe_path(attachment.id)
      json["attachment_id"] = attachment.id
      json["can_add_captions"] = attachment.grants_right?(current_user, session, :update)
      json["media_sources"] = media.media_sources(attachment) unless exclude.include?("sources")
      json["embedded_iframe_url"] = media_attachment_iframe_url(attachment.id)
      unless exclude.include?("tracks")
        json["media_tracks"] = attachment.media_tracks_include_originals.map do |track|
          api_json(track, current_user, session, only: %w[kind created_at updated_at id locale workflow_state inherited]).tap do |data|
            data[:url] = show_media_attachment_tracks_url(attachment.id, track.id)
          end
        end
      end
    end
  end
end
