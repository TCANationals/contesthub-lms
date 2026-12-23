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

describe UserProfile do
  describe "tabs available" do
    let(:account) { Account.default }

    it "shows the profile tab when profiles are enabled" do
      student_in_course(active_all: true)
      tabs = @student.profile
                     .tabs_available(@user, root_account: account)
      expect(tabs.pluck(:id)).not_to include UserProfile::TAB_PROFILE

      account.update_attribute :settings, enable_profiles: true
      tabs = @student.reload.profile
                     .tabs_available(@user, root_account: account)
      expect(tabs.pluck(:id)).to include UserProfile::TAB_PROFILE
    end

    it "is i18n'd" do
      student_in_course(active_all: true)
      I18n.with_locale(:es) do
        tabs = @student.profile.tabs_available(@user, root_account: account)
        expect(tabs.detect { |t| t[:id] == UserProfile::TAB_FILES }[:label]).not_to eq "Files"
      end
    end

    describe "nav_menu_links" do
      before :once do
        user_factory(active_all: true)
      end

      context "when nav_menu_links feature is enabled" do
        before { account.enable_feature!(:nav_menu_links) }

        it "includes user_nav links in tabs" do
          link = NavMenuLink.create!(context: account, user_nav: true, label: "My Link", url: "https://example.com")
          tabs = @user.profile.tabs_available(@user, root_account: account)
          expect(tabs.pluck(:id)).to include("nav_menu_link_#{link.id}")
        end

        it "does not include links without user_nav" do
          NavMenuLink.create!(context: account, account_nav: true, label: "Account Only", url: "https://example.com")
          tabs = @user.profile.tabs_available(@user, root_account: account)
          tab_ids = tabs.pluck(:id).select { |id| id.to_s.start_with?("nav_menu_link_") }
          expect(tab_ids).to be_empty
        end
      end

      context "when nav_menu_links feature is disabled" do
        before { account.disable_feature!(:nav_menu_links) }

        it "does not include nav_menu_link tabs" do
          NavMenuLink.create!(context: account, user_nav: true, label: "My Link", url: "https://example.com")
          tabs = @user.profile.tabs_available(@user, root_account: account)
          tab_ids = tabs.pluck(:id).select { |id| id.to_s.start_with?("nav_menu_link_") }
          expect(tab_ids).to be_empty
        end
      end
    end
  end
end
