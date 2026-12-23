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

class MediaObject < ApplicationRecord
  include Workflow
  include SearchTermHelper

  belongs_to :user
  belongs_to :context,
             polymorphic:
                 [:course,
                  :group,
                  :account,
                  :assignment,
                  :assessment_question,
                  { context_user: "User" }],
             exhaustive: false
  belongs_to :attachment
  belongs_to :root_account, class_name: "Account"

  validates :media_id, :workflow_state, presence: true
  has_many :media_tracks, ->(media_object) { where(attachment_id: [nil, media_object.attachment_id]).order(:locale) }, dependent: :destroy, inverse_of: :media_object
  has_many :attachments_by_media_id, class_name: "Attachment", primary_key: :media_id, foreign_key: :media_entry_id, inverse_of: :media_object_by_media_id
  def self.find_by(**kwargs)
    if kwargs.key?(:media_id) && !Rails.env.production?
      raise "Do not look up MediaObjects by media_id - use the scope by_media_id instead to support migrated content."
    end

    super
  end

  def context_root_account(user = nil)
    # Granular Permissions
    #
    # The primary use case for this method is for accurately checking
    # feature flag enablement, given a user and the calling context.
    # We want to prefer finding the root_account through the context
    # of the authorizing resource or fallback to the user's active
    # pseudonym's residing account.
    return context.account if context.is_a?(User)

    # return nil and don't raise if receiver doesn't respond to :root_account
    context.try(:root_account) || user&.account
  end

  set_policy do
    given { |user, session| attachment&.grants_right?(user, session, :update) }
    can :add_captions and can :delete_captions
  end

  def media_sources(file = attachment)
    return [] unless file&.previewable_media? && !file.deleted?

    path = Rails.application.routes.url_helpers.media_attachment_redirect_path(file.id)
    [{ url: path, src: path, content_type: file.content_type, fileExt: File.extname(file.filename).delete_prefix("."),
       isOriginal: "1", size: file.size }]
  end

  def name
    title
  end

  def guaranteed_title
    user_entered_title.presence || title.presence || I18n.t("Untitled")
  end

  alias_method :destroy_permanently!, :destroy
  def destroy
    self.workflow_state = "deleted"
    attachment&.destroy
    save!
  end

  def deleted?
    workflow_state == "deleted"
  end

  def self.normalize_content_type(content_type)
    return content_type if content_type.blank? || content_type.include?("/")

    "#{content_type}/*"
  end

  scope :active, -> { where("media_objects.workflow_state<>'deleted'") }

  scope :by_media_id, ->(media_id) { where(media_id:).or(where(old_media_id: media_id).where.not(old_media_id: nil)) }

  scope :by_media_type, ->(media_type) { where(media_type:) }

  workflow do
    state :active
    state :deleted
  end
end
