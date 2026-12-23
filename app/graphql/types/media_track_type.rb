# frozen_string_literal: true

#
# Copyright (C) 2019 - present Instructure, Inc.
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

module Types
  class MediaTrackType < ApplicationObjectType
    implements Interfaces::LegacyIDInterface

    class WorkflowStateType < Types::BaseEnum
      graphql_name "MediaTrackWorkflowState"
      value "ready"
      value "failed"
      value "processing"
    end

    field :kind, String, null: true

    field :locale, String, null: true

    field :content, String, null: false

    field :workflow_state, WorkflowStateType, null: false

    def self.authorized?(track, context)
      super && track.attachment&.media_accessible_to?(context[:current_user], context[:session])
    end

    field :media_object, Types::MediaObjectType, null: true
    def media_object
      load_association(:media_object)
    end

    field :webvtt_content, String, null: true
  end
end
