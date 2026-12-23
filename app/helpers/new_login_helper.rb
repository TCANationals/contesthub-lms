# frozen_string_literal: true

#
# Copyright (C) 2025 - present Instructure, Inc.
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

module NewLoginHelper
  # returns a hash of login-related data attributes for the new login UI
  # keys with nil values are omitted via `.compact`, and booleans are
  # coerced to strings only when true (to match expected DOM attributes)
  # some values are JSON-encoded for use as typed objects on the frontend
  def new_login_data_attributes
    {
      login_handle_name:,
      login_logo_url:,
      login_logo_text:,
      body_bg_color:,
      body_bg_image:,
      is_preview_mode: preview_mode,
      terms_required:,
      terms_of_use_url: tou_url,
      privacy_policy_url: pp_url,
      require_email:,
      password_policy:,
      forgot_password_url:,
      invalid_login_faq_url:,
      help_link: help_link_info,
      require_aup:,
      discovery_enabled:,
      custom_message_login:
    }.compact
  end

  private

  # “Authentication Settings” customizable “Login Label”
  def login_handle_name
    @domain_root_account.login_handle_name_with_inference.presence
  end

  # “Themes” custom organization logo as defined in the “Current theme”
  def login_logo_url
    logo = brand_variable("ic-brand-Login-logo").presence
    default = BrandableCSS.brand_variable_value("ic-brand-Login-logo")
    (logo && logo != default) ? logo : nil
  end

  # short_name for use as alt text only if a custom logo is present
  def login_logo_text
    login_logo_url.present? ? @domain_root_account.short_name.presence : nil
  end

  # background color for the login page from brand variables
  def body_bg_color
    brand_variable("ic-brand-Login-body-bgd-color").presence
  end

  # background image URL for the login page from brand variables
  def body_bg_image
    brand_variable("ic-brand-Login-body-bgd-image").presence
  end

  # theme editor preview mode boolean
  def preview_mode
    "true" if params[:previewing_from_themeeditor].to_s.downcase == "true"
  end

  # whether the current domain requires users to accept terms on login
  def terms_required
    @domain_root_account.terms_required? && "true"
  end

  # URL for the terms of use, if configured for the current domain
  def tou_url
    terms_of_use_url.presence
  end

  # URL for the privacy policy, if configured for the current domain
  def pp_url
    privacy_policy_url.presence
  end

  # whether email is required for self-registration on the current domain
  def require_email
    @domain_root_account.require_email_for_registration? && "true"
  end

  # password policy rules as a hash, or nil if none are configured
  def password_policy
    data = @domain_root_account.password_policy&.slice(
      :minimum_character_length,
      :require_number_characters,
      :require_symbol_characters
    )&.compact

    data.presence && data.to_json
  end

  # custom forgot password URL (can be overridden using the query string ?canvas_login=1)
  def forgot_password_url
    return nil if params[:canvas_login] == "1"

    @domain_root_account.forgot_password_external_url.presence
  end

  # URL for login help if configured for account (with global fallback)
  def invalid_login_faq_url
    @domain_root_account&.login_help_url.presence ||
      Setting.get("invalid_login_faq_url", nil).presence
  end

  # help link attributes as a hash, or nil if no name is present
  def help_link_info
    return nil unless help_link_name.present?

    {
      text: help_link_name,
      trackCategory: help_link_data[:"track-category"],
      trackLabel: help_link_data[:"track-label"]
    }.to_json
  end

  def require_aup
    (TermsOfService.ensure_terms_for_account(@domain_root_account)&.terms_type == "no_terms") ? nil : "true"
  end

  def discovery_enabled
    @domain_root_account.auth_discovery_url(request).present? ? "true" : nil
  end

  # custom messages as defined in the theme editor for login
  def custom_message_for(var_name)
    return nil unless Account.site_admin.feature_enabled?(:new_login_ui_custom_labels)

    # read explicit values directly to avoid defaults, indirection, CSS processing, or schema coupling
    value = active_brand_config&.get_value(var_name).presence
    value&.gsub(/[\r\n]+/, " ")&.strip
  end

  def custom_message_login
    custom_message_for("ic-brand-Login-custom-message")
  end

end
