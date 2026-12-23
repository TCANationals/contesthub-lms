# frozen_string_literal: true

#
# Copyright (C) 2014 - present Instructure, Inc.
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

module Messages
  class NameHelper
    attr_reader :asset, :message_recipient, :notification_name

    def initialize(asset:, message_recipient:, notification_name:)
      @asset = asset
      @message_recipient = message_recipient
      @notification_name = notification_name
    end

    def from_name
      return nil unless asset && named_source?

      CanvasTextHelper.truncate_text(anonymized_user_name, max_length: 50)
    end

    def reply_to_name
      return nil unless asset && named_source?

      I18n.t(:reply_from_name, "%{name} via Canvas Notifications", name: from_name)
    end

    private

    def anonymized_user_name
      return I18n.t("Anonymous User") if author_asset? && !asset.can_read_author?(message_recipient, nil)

      source_user&.short_name

    end

    def source_user
      if author_asset?
        asset.author
      elsif user_asset?
        asset.user
      end
    end

    def named_source?
      author_asset? || user_asset?
    end

    SOURCE_AUTHOR_NOTIFICATIONS = [
      "Submission Comment",
      "Submission Comment For Teacher"
    ].freeze

    SOURCE_USER_NOTIFICATIONS = [
      "Assignment Submitted",
      "Assignment Resubmitted"
    ].freeze
    private_constant :SOURCE_AUTHOR_NOTIFICATIONS, :SOURCE_USER_NOTIFICATIONS

    def author_asset?
      SOURCE_AUTHOR_NOTIFICATIONS.include?(notification_name)
    end
    def user_asset?
      SOURCE_USER_NOTIFICATIONS.include?(notification_name)
    end
  end
end
