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

module Factories
  def media_object(opts = {})
    context = opts[:context] || @course
    kind = opts.fetch(:media_type, "video").split("/").first
    title = opts.fetch(:title, "media_title")
    file = if context.is_a?(Course) || context.is_a?(User) || context.is_a?(Group)
             Attachment.create!(context:, folder: Folder.media_folder(context), user: opts[:user] || @user,
                                filename: "#{title}.mp4", uploaded_data: StringIO.new("local capture"),
                                content_type: "#{kind}/mp4", display_name: title,
                                media_entry_id: opts[:media_id] || SecureRandom.hex(12))
           end
    MediaObject.create!(attachment: file, context:, media_id: file&.media_entry_id || opts[:media_id] || SecureRandom.hex(12),
                        media_type: kind, title:, user: opts[:user] || @user)
  end

  def media_object_model(opts = {})
    media_object({ title: "my_media_title" }.merge(opts))
  end
end
