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
module Factories
  def account_model(opts = {})
    @account = Account.create!(valid_account_attributes.merge(opts))
  end

  def stub_rcs_config
    # make sure this is loaded first
    allow(DynamicSettings).to receive(:find).with(any_args).and_call_original
    allow(DynamicSettings).to receive(:find).with("rich-content-service").and_return(
      DynamicSettings::PrefixProxy.new({ "app-host": ENV["RCE_HOST"] || "http://localhost:3001" })
    )

    allow(Rails.application.credentials).to receive(:dig).and_call_original
    allow(Rails.application.credentials).to receive(:dig).with(:canvas_security, :signing_secret).and_return("astringthatisactually32byteslong")
    allow(Rails.application.credentials).to receive(:dig).with(:canvas_security, :encryption_secret).and_return("astringthatisactually32byteslong")
  end

  def account_rcs_model(opts = {})
    @account = Account.create!(valid_account_attributes.merge(opts))
  end

  def valid_account_attributes
    {
      name: "value for name"
    }
  end
  def account_with_saml(opts = {})
    @account = opts[:account]
    @account ||= Account.create!
    config = AuthenticationProvider::SAML.new
    config.idp_entity_id = "saml_entity"
    config.auth_type = "saml"
    config.log_in_url = opts[:saml_log_in_url] if opts[:saml_log_in_url]
    config.log_out_url = opts[:saml_log_out_url] if opts[:saml_log_out_url]
    @account.authentication_providers << config
    @account.authentication_providers.first.move_to_bottom
    @account
  end

  def account_with_role_changes(opts = {})
    account = opts[:account] || Account.default
    opts[:role_changes]&.each_pair do |permission, enabled|
      role = opts[:role] || admin_role
      if (ro = account.role_overrides.where(permission: permission.to_s, role_id: role.id).first)
        ro.update_attribute(:enabled, enabled)
      else
        account.role_overrides.create(permission: permission.to_s, enabled:, role:)
      end
    end
  end
end
