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

class UserProfile < ApplicationRecord
  belongs_to :user

  delegate :short_name, :name, :asset_string, :opaque_identifier, to: :user

  validates :title,
            length: {
              maximum: maximum_string_length, too_long: "%{count} characters is the maximum allowed"
            },
            allow_blank: true
  validates :bio,
            length: {
              maximum: maximum_text_length, too_long: "%{count} characters is the maximum allowed"
            },
            allow_blank: true
  validates :pronunciation,
            length: {
              maximum: maximum_string_length, too_long: "%{count} characters is the maximum allowed"
            },
            allow_blank: true

  TAB_PROFILE = 0
  TAB_FILES = 2
  TAB_PROFILE_SETTINGS = 4

  BASE_TABS = [
    {
      id: TAB_FILES,
      label: -> { I18n.t("#tabs.files", "Files") },
      css_class: "files",
      href: :files_path,
      no_args: true
    }.freeze,
    {
      id: TAB_PROFILE_SETTINGS,
      label: -> { I18n.t("#user_profile.tabs.settings", "Settings") },
      css_class: "profile_settings",
      href: :settings_profile_path,
      no_args: true
    }.freeze
  ].freeze

  def tabs_available(user = nil, opts = {})
    @tabs ||=
      begin
        tabs =
          BASE_TABS.map do |tab|
            new_tab = tab.dup
            new_tab[:label] = tab[:label].call
            new_tab
          end
        insert_profile_tab(tabs, user, opts)
        tabs = tabs.slice(0, 2) if user&.fake_student?
        insert_nav_menu_link_tabs(tabs, opts)
        tabs
      end
  end

  private

  def insert_profile_tab(tabs, user, opts)
    if user && opts[:root_account]&.enable_profiles?
      tabs.insert 1,
                  {
                    id: TAB_PROFILE,
                    label: I18n.t("#user_profile.tabs.profile", "Profile"),
                    css_class: "profile",
                    href: :profile_path,
                    no_args: true
                  }
    end
  end

  def insert_nav_menu_link_tabs(tabs, opts)
    root_account = opts[:root_account]
    return unless root_account&.feature_enabled?(:nav_menu_links)

    tabs.concat(NavMenuLinkTabs.user_tabs(root_account))
  end
end
