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
  class FileType < ApplicationObjectType
    include ApplicationHelper

    graphql_name "File"

    implements GraphQL::Types::Relay::Node
    implements Interfaces::ModuleItemInterface
    implements Interfaces::TimestampInterface
    implements Interfaces::LegacyIDInterface

    # In the application_controller we use this logged_in_user to reflect either the
    # masqueraded user or the actual user. For our purposes since we only want the
    # current user, we can overwrite this here since we don't have access to the OG
    # logged_in_user method.
    def logged_in_user
      @current_user || context[:current_user]
    end

    global_id_field :id

    field :content_type, String, null: true

    field :display_name, String, null: true

    field :mime_class, String, null: true

    field :word_count, Integer, null: true

    field :file_state, String, null: true

    field :locked, Boolean

    field :lock_at, Types::DateTimeType, null: true

    field :unlock_at, Types::DateTimeType, null: true

    field :viewed_at, Types::DateTimeType, null: true

    field :size, String, null: true
    def size
      ActiveSupport::NumberHelper.number_to_human_size(object.size)
    end

    field :size_bytes, Integer, null: true
    def size_bytes
      object.size
    end

    field :thumbnail_url, Types::UrlType, null: true
    def thumbnail_url
      return if object.locked_for?(current_user, check_policies: true)

      Loaders::ThumbnailLoader.for.load(object).then do |preloaded_attachment|
        authenticated_thumbnail_url(preloaded_attachment)
      end
    end

    field :usage_rights, UsageRightsType, null: true
    delegate :usage_rights, to: :object

    field :folder, Types::FolderType, null: true
    def folder
      return nil unless object.folder_id

      load_association(:folder)
    end

    field :url, Types::UrlType, null: true, extras: [:parent]
    def url(parent:)
      return if attachment_access_blocked?(parent)

      build_standard_file_url
    end

    field :submission_preview_url, Types::UrlType, null: true, extras: [:parent] do
      argument :submission_id, ID, required: false, prepare: GraphQLHelpers.relay_or_legacy_id_prepare_func("Submission")
    end
    def submission_preview_url(parent:, submission_id: nil)
      if parent.is_a?(Submission) || submission_id.nil?
        return unless submission_id ||= parent&.id
      end

      return if attachment_access_blocked?(parent)

      Loaders::IDLoader.for(Submission).load(submission_id).then do |submission|
        next unless submission.grants_right?(current_user, session, :read)

        # We are checking first to see if the attachment is associated with the given submission id
        # to potentially avoid needing to load submission histories which is expensive.
        if submission.attachment_ids_for_version.include?(object.id)
          object.document_preview_url(submission_id: submission.id, attempt: submission.attempt)
        else
          Loaders::AssociationLoader.for(Submission, :versions).load(submission).then do
            version = submission.submission_history.find { |s| s.attachment_ids_for_version.include?(object.id) }
            object.document_preview_url(submission_id: submission.id, attempt: version.attempt) if version
          end
        end
      end
    end

    private

    # locked_for? checks only attachment-level locks. Mirror
    # AttachmentHelper#access_allowed: a Submission :read grant overrides
    # the lock. (AttachmentHelper#access_allowed can't be called here —
    # it needs controller state.)
    def attachment_access_blocked?(parent)
      return false if parent.is_a?(Submission) && parent.grants_right?(current_user, session, :read)

      object.locked_for?(current_user, check_policies: true)
    end

    def build_standard_file_url
      opts = {
        download: "1",
        download_frd: "1",
        host: context[:request].host_with_port,
        protocol: context[:request].protocol,
        location: (context[:asset_location] if context[:domain_root_account]&.feature_enabled?(:file_association_access))
      }

      unless context[:domain_root_account]&.feature_enabled?(:disable_adding_uuid_verifier_in_api)
        opts[:verifier] = object.uuid if context[:in_app]
      end

      GraphQLHelpers::UrlHelpers.file_download_url(object, opts)
    end

  end
end
