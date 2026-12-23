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

describe PluginsController do
  include Rails.application.routes.url_helpers

  describe "#index" do
    it "does not allow non-site-admins" do
      user = user_with_pseudonym(active_all: true)
      user_session(user)
      get :index
      expect(response).to be_unauthorized
    end

    it "allows site-admins" do
      user = user_with_pseudonym(active_all: true)
      Account.site_admin.account_users.create!(user:)
      user_session(user)
      get :index
      expect(response).to be_successful
    end
  end

  describe "#show" do
    it "does not allow non-site-admins" do
      user = user_with_pseudonym(active_all: true)
      user_session(user)
      get :show, params: { id: "graphql_tuning" }
      expect(response).to be_unauthorized
    end

    it "allows site-admins" do
      user = user_with_pseudonym(active_all: true)
      Account.site_admin.account_users.create!(user:)
      user_session(user)
      get :show, params: { id: "graphql_tuning" }
      expect(response).to be_successful
    end
  end

  describe "#update" do
    it "does not allow non-site-admins" do
      user = user_with_pseudonym(active_all: true)
      user_session(user)
      put :update, params: { id: "graphql_tuning", plugin_setting: { disabled: false } }
      expect(response).to be_unauthorized
    end

    it "allows site-admins" do
      user = user_with_pseudonym(active_all: true)
      Account.site_admin.account_users.create!(user:)
      user_session(user)
      put :update, params: { id: "graphql_tuning", plugin_setting: { disabled: false } }
      expect(response).to be_redirect
    end

    it "still enables plugins even with no settings posted" do
      user = account_admin_user(account: Account.site_admin, active_all: true)
      user_session(user)
      expect(PluginSetting.find_by(name: "graphql_tuning")).to be_nil

      put "update", params: { id: "graphql_tuning", account_id: Account.default.id, plugin_setting: { disabled: false } }
      expect(response).to be_redirect
      ps = PluginSetting.find_by!(name: "graphql_tuning")
      expect(ps).to be_enabled
    end

    it "trims posted params" do
      user = account_admin_user(account: Account.site_admin, active_all: true)
      user_session(user)
      ps = PluginSetting.new(name: "graphql_tuning")
      ps.settings = {}.with_indifferent_access
      ps.disabled = false
      ps.save!

      # The 'all' parameter is necessary for this test to pass when the
      # multiple root accounts plugin is installed
      put "update", params: { id: "graphql_tuning", settings: { max_depth: " 20 " }, all: 1 }
      expect(response).to be_redirect
      ps.reload
      expect(ps.settings[:max_depth]).to eq "20"
    end
  end
end
