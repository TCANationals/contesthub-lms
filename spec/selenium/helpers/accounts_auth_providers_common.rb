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

require_relative "../common"

module AuthenticationProvidersCommon
  def add_auth_type(auth_type)
    click_option("#add-authentication-provider select", auth_type)
    # ui/features/authentication_providers/jquery/index.js waits 100ms to focus
    # the first input; this can cause selenium to get focus-jacked and
    # put something in the wrong one :'(
    sleep 0.1
  end

  def add_sso_config
    get "/accounts/#{Account.default.id}/authentication_providers"
    sso_url = "http://test.example.com"
    set_value(f("#sso_settings_login_handle_name"), "login")
    set_value(f("#sso_settings_change_password_url"), sso_url)
    set_value(f("#sso_settings_auth_discovery_url"), sso_url)
    f("button[type='submit']").click
    wait_for_ajaximations
    Account.default.reload
  end

  def add_saml_config
    get "/accounts/#{Account.default.id}/authentication_providers"
    add_auth_type("SAML")
    set_value(f("#idp_entity_id_saml"), "entity.example")
    set_value(f("#log_in_url_saml"), "login.example")
    set_value(f("#log_out_url_saml"), "logout.example")
    set_value(f("#certificate_fingerprint_saml"), "abc123")
    f("#new_saml button[type='submit']").click
  end

  def start_saml_debug
    Account.default.authentication_providers.create!(auth_type: "saml")
    get "/accounts/#{Account.default.id}/authentication_providers"
    start = f(".start_debugging")
    start.click
  end
end
