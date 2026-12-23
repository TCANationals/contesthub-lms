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

describe "login" do
  context "SAML" do
    before do
      skip("requires SAML extension") unless AuthenticationProvider::SAML.enabled?
    end

    it "redirects to the discovery page when hitting a deep link while unauthenticated" do
      account = account_with_saml(account: Account.default)
      discovery_url = "http://discovery-url.example.com"
      account.auth_discovery_url = discovery_url
      account.save!

      get account_authentication_providers_url(account)
      4.times do
        break if response.location == discovery_url

        follow_redirect!
      end
      expect(response).to redirect_to(discovery_url)
    end
  end

  it "redirects back for jobs controller" do
    user_with_pseudonym(password: "qwertyuiop", active_all: 1)
    Account.site_admin.account_users.create!(user: @user)

    get jobs_url
    expect(response).to redirect_to login_url

    post canvas_login_url, params: { pseudonym_session: { unique_id: @pseudonym.unique_id, password: "qwertyuiop" } }
    expect(response).to redirect_to jobs_url
  end
end
