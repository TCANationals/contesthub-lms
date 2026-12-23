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
require_relative "../helpers/accounts_auth_providers_common"

describe "account authentication" do
  include_context "in-process server selenium tests"
  include AuthenticationProvidersCommon

  before do
    course_with_admin_logged_in
  end

  describe "sso settings" do
    it "saves", priority: "1" do
      add_sso_config
      expect(f("#sso_settings_login_handle_name")).to have_value "login"
      expect(f("#sso_settings_change_password_url")).to have_value "http://test.example.com"
      expect(f("#sso_settings_auth_discovery_url")).to have_value "http://test.example.com"
    end

    it "updates", priority: "1" do
      add_sso_config
      f("#sso_settings_login_handle_name").clear
      f("#sso_settings_change_password_url").clear
      f("#sso_settings_auth_discovery_url").clear
      f("#edit_sso_settings button[type='submit']").click
      expect(f("#sso_settings_login_handle_name")).not_to have_value "login"
      expect(f("#sso_settings_change_password_url")).not_to have_value "http://test.example.com"
      expect(f("#sso_settings_auth_discovery_url")).not_to have_value "http://test.example.com"
    end
  end

  describe "identity provider" do
    context "saml" do
      let!(:saml_aac) { AuthenticationProvider::SAML }

      it "allows creation of config", priority: "1" do
        add_saml_config
        expect { saml_aac.active.count }.to become 1
        config = saml_aac.active.last.reload
        expect(config.idp_entity_id).to eq "entity.example"
        expect(config.log_in_url).to eq "login.example"
        expect(config.log_out_url).to eq "logout.example"
        expect(config.certificate_fingerprint).to eq "abc123"
        expect(config.login_attribute).to eq "NameID"
        expect(config.identifier_format).to eq "urn:oasis:names:tc:SAML:1.1:nameid-format:unspecified"
        expect(config.requested_authn_context).to be_nil
      end

      it "allows update of config", priority: "1" do
        add_saml_config
        expect { saml_aac.active.count }.to become 1
        suffix = "saml_#{saml_aac.active.last.id}"
        saml_form = f("#edit_#{suffix}")
        f("#idp_entity_id_#{suffix}").clear
        f("#log_in_url_#{suffix}").clear
        f("#log_out_url_#{suffix}").clear
        f("#certificate_fingerprint_#{suffix}").clear
        saml_form.find("button[type='submit']").click
        wait_for_ajax_requests

        expect(saml_aac.active.count).to eq 1
        config = saml_aac.active.last.reload
        expect(config.idp_entity_id).to eq ""
        expect(config.log_in_url).to eq ""
        expect(config.log_out_url).to eq ""
        expect(config.certificate_fingerprint).to eq ""
        expect(config.login_attribute).to eq "NameID"
        expect(config.identifier_format).to eq "urn:oasis:names:tc:SAML:1.1:nameid-format:unspecified"
        expect(config.requested_authn_context).to be_nil
      end

      it "allows deletion of config", priority: "1" do
        skip_if_safari(:alert)
        add_saml_config
        expect { saml_aac.active.count }.to become 1
        f("#delete-aac-#{saml_aac.active.last.id}").click
        accept_alert
        wait_for_ajax_requests

        expect(saml_aac.active.count).to eq 0
        expect(saml_aac.count).to eq 1
      end

      context "debugging" do
        it "starts debug info", priority: "1" do
          enable_cache do
            start_saml_debug
            wait_for_ajaximations

            debug_info = f(".debug_data")
            expect(debug_info.text).to match("Waiting for attempted login")
          end
        end

        it "refreshes debug info", priority: "1" do
          enable_cache do
            start_saml_debug
            wait_for_ajaximations

            aac = Account.default.authentication_providers.active.last
            aac.class.debugging_keys.map(&:keys).flatten.each_with_index do |key, i|
              aac.debug_set(key, "testvalue#{i}")
            end

            refresh = f(".refresh_debugging")
            refresh.click
            wait_for_ajaximations

            debug_info = f(".debug_data")

            aac.class.debugging_keys.map(&:keys).flatten.each_with_index do |_, i|
              expect(debug_info.text).to match("testvalue#{i}")
            end
          end
        end

        it "stops debug info", priority: "1" do
          enable_cache do
            start_saml_debug
            wait_for_ajaximations

            stop = f(".stop_debugging")

            stop.click
            wait_for_ajaximations

            aac = Account.default.authentication_providers.active.last
            expect(aac.debugging?).to be false

            aac.class.debugging_keys.map(&:keys).flatten.each do |key|
              expect(aac.debug_get(key)).to be_nil
            end
          end
        end
      end
    end
  end
end
