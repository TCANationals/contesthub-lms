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

# @API Authentication Providers
#
# @model AuthenticationProvider
#     {
#       "id": "AuthenticationProvider",
#       "description": "",
#       "properties": {
#         "identifier_format": {
#           "description": "Valid for SAML providers.",
#           "example": "urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress",
#           "type": "string"
#         },
#         "auth_type": {
#           "description": "Valid for all providers.",
#           "example": "saml",
#           "type": "string"
#         },
#         "id": {
#           "description": "Valid for all providers.",
#           "example": 1649,
#           "type": "integer"
#         },
#         "log_out_url": {
#           "description": "Valid for SAML providers.",
#           "example": "http://example.com/saml1/slo",
#           "type": "string"
#         },
#         "log_in_url": {
#           "description": "Valid for SAML providers.",
#           "example": "http://example.com/saml1/sli",
#           "type": "string"
#         },
#         "certificate_fingerprint": {
#           "description": "Valid for SAML providers.",
#           "example": "111222",
#           "type": "string"
#         },
#         "requested_authn_context": {
#           "description": "Valid for SAML providers.",
#           "type": "string"
#         },
#         "position": {
#           "description": "Valid for all providers.",
#           "example": 1,
#           "type": "integer"
#         },
#         "idp_entity_id": {
#           "description": "Valid for SAML providers.",
#           "example": "http://example.com/saml1",
#           "type": "string"
#         },
#         "login_attribute": {
#           "description": "Valid for SAML providers.",
#           "example": "nameid",
#           "type": "string"
#         },
#         "sig_alg": {
#           "description": "Valid for SAML providers.",
#           "example": "http://www.w3.org/2001/04/xmldsig-more#rsa-sha256",
#           "type": "string"
#         },
#         "federated_attributes": {
#           "$ref": "FederatedAttributesConfig"
#         },
#         "mfa_required": {
#           "description": "If multi-factor authentication is required when logging in with this authentication provider. The account must not have MFA disabled.",
#           "type": "boolean"
#         }
#       }
#     }
#
# @model SSOSettings
#     {
#       "id": "SSOSettings",
#       "description": "Settings that are applicable across an account's authentication configuration, even if there are multiple individual providers",
#       "properties": {
#        "login_handle_name": {
#           "description": "The label used for unique login identifiers.",
#           "example": "Username",
#           "type": "string"
#         },
#        "change_password_url": {
#           "description": "The url to redirect users to for password resets. Leave blank for default Canvas behavior",
#           "example": "https://example.com/reset_password",
#           "type": "string"
#        },
#        "auth_discovery_url": {
#           "description": "If a discovery url is set, canvas will forward all users to that URL when they need to be authenticated. That page will need to then help the user figure out where they need to go to log in. If no discovery url is configured, the first configuration will be used to attempt to authenticate the user.",
#           "example": "https://example.com/which_account",
#           "type": "string"
#        },
#        "unknown_user_url": {
#           "description": "If an unknown user url is set, Canvas will forward to that url when a service authenticates a user, but that user does not exist in Canvas. The default behavior is to present an error.",
#           "example": "https://example.com/register_for_canvas",
#           "type": "string"
#        },
#        "login_help_url": {
#           "description": "A login help URL shown as a 'Trouble logging in?' link on the login page and in failed login messages. Falls back to the global setting if not set.",
#           "example": "https://example.com/login-help",
#           "type": "string"
#        }
#       }
#     }
#
# @model FederatedAttributesConfig
#     {
#       "id" : "FederatedAttributesConfig",
#       "description": "A mapping of Canvas attribute names to attribute names that a provider may send, in order to update the value of these attributes when a user logs in. The values can be a FederatedAttributeConfig, or a raw string corresponding to the \"attribute\" property of a FederatedAttributeConfig. Responses contain the provider attribute names.",
#       "properties": {
#         "admin_roles": {
#           "description": "A comma separated list of role names to grant to the user. Note that these only apply at the root account level, and not sub-accounts. If the attribute is not marked for provisioning only, the user will also be removed from any other roles they currently hold that are not still specified by the IdP.",
#           "type": "string"
#         },
#         "display_name": {
#           "description": "The full display name of the user",
#           "type": "string"
#         },
#         "email": {
#           "description": "The user's e-mail address",
#           "type": "string"
#         },
#         "given_name": {
#           "description": "The first, or given, name of the user",
#           "type": "string"
#         },
#         "integration_id": {
#           "description": "The secondary unique identifier for SIS purposes",
#           "type": "string"
#         },
#         "locale": {
#           "description": "The user's preferred locale/language",
#           "type": "string"
#         },
#         "name": {
#           "description": "The full name of the user",
#           "type": "string"
#         },
#         "sis_user_id": {
#           "description": "The unique SIS identifier",
#           "type": "string"
#         },
#         "sortable_name": {
#           "description": "The full name of the user for sorting purposes",
#           "type": "string"
#         },
#         "surname": {
#           "description": "The surname, or last name, of the user",
#           "type": "string"
#         },
#         "timezone": {
#           "description": "The user's preferred time zone",
#           "type": "string"
#         }
#       }
#     }
#
# @model FederatedAttributeConfig
#     {
#       "id": "FederatedAttributeConfig",
#       "description": "A single attribute name to be federated when a user logs in",
#       "properties": {
#         "attribute": {
#           "description": "The name of the attribute as it will be sent from the authentication provider",
#           "type": "string",
#           "example": "mail"
#         },
#         "provisioning_only": {
#           "description": "If the attribute should be applied only when provisioning a new user, rather than all logins",
#           "type": "boolean",
#           "default": false,
#           "example": false
#         },
#         "autoconfirm": {
#           "description": "(only for email) If the email address is trusted and should be automatically confirmed",
#           "type": "boolean",
#           "default": false,
#           "example": false
#         }
#       }
#     }
#
class AuthenticationProvidersController < ApplicationController
  before_action :require_context
  before_action :require_root_account_management, except: :show
  include Api::V1::AuthenticationProvider

  # @API List authentication providers
  # Returns a paginated list of authentication providers
  #
  # @example_request
  #
  #   curl 'https://<canvas>/api/v1/accounts/<account_id>/authentication_providers' \
  #        -H 'Authorization: Bearer <token>'
  #
  # @returns [AuthenticationProvider]
  def index
    if api_request?
      render json: aacs_json(@account.authentication_providers.active.select { |ap| ap.visible_to?(@current_user) })
    else
      @presenter = AuthenticationProvidersPresenter.new(@account, @current_user)
      @page_title = t("Authentication Settings")

      add_crumb @page_title
      page_has_instui_topnav
    end
  end

  # @API Get authentication provider
  # Get the specified authentication provider
  #
  # @example_request
  #   curl 'https://<canvas>/api/v1/accounts/<account_id>/authentication_providers/<id>' \
  #        -H 'Authorization: Bearer <token>'
  #
  # @returns AuthenticationProvider
  def show
    aac = load_aac(params[:id])
    return if aac.auth_type != "canvas" && !require_root_account_management

    render json: aac_json(aac)
  rescue ActiveRecord::RecordNotFound
    return unless require_root_account_management

    raise
  end

  # @API Add authentication provider
  #
  # Specify an auth_type of 'canvas', 'saml', or 'saml_idp_discovery'.
  # The provider in position 1 is the default. Set mfa_required to require MFA.
  #
  # For SAML, the additional recognized parameters are:
  #
  # - metadata [Optional]
  #
  #   An XML document to parse as SAML metadata, and automatically populate idp_entity_id,
  #   log_in_url, log_out_url, certificate_fingerprint, and identifier_format
  #
  # - metadata_uri [Optional]
  #
  #   A URI to download the SAML metadata from, and automatically populate idp_entity_id,
  #   log_in_url, log_out_url, certificate_fingerprint, and identifier_format. This URI
  #   will also be saved, and the metadata periodically refreshed, automatically. If
  #   the metadata contains multiple entities, also supply idp_entity_id to distinguish
  #   which one you want (otherwise the only entity in the metadata will be inferred).
  #   If you provide the URI 'urn:mace:incommon' or 'http://ukfederation.org.uk',
  #   the InCommon or UK Access Management Federation metadata aggregate, respectively,
  #   will be used instead, and additional validation checks will happen (including
  #   validating that the metadata has been properly signed with the
  #   appropriate key).
  #
  # - idp_entity_id
  #
  #   The SAML IdP's entity ID
  #
  # - log_in_url
  #
  #   The SAML service's SSO target URL
  #
  # - log_out_url [Optional]
  #
  #   The SAML service's SLO target URL
  #
  # - certificate_fingerprint
  #
  #   The SAML service's certificate fingerprint.
  #
  # - identifier_format
  #
  #   The SAML service's identifier format. Must be one of:
  #
  #   - urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress
  #   - urn:oasis:names:tc:SAML:2.0:nameid-format:entity
  #   - urn:oasis:names:tc:SAML:2.0:nameid-format:kerberos
  #   - urn:oasis:names:tc:SAML:2.0:nameid-format:persistent
  #   - urn:oasis:names:tc:SAML:2.0:nameid-format:transient
  #   - urn:oasis:names:tc:SAML:1.1:nameid-format:unspecified
  #   - urn:oasis:names:tc:SAML:1.1:nameid-format:WindowsDomainQualifiedName
  #   - urn:oasis:names:tc:SAML:1.1:nameid-format:X509SubjectName
  #
  # - requested_authn_context [Optional]
  #
  #   The SAML AuthnContext
  #
  # - sig_alg [Optional]
  #
  #   If set, +AuthnRequest+, +LogoutRequest+, and +LogoutResponse+ messages
  #   are signed with the corresponding algorithm. Supported algorithms are:
  #
  #   - {http://www.w3.org/2000/09/xmldsig#rsa-sha1}
  #   - {http://www.w3.org/2001/04/xmldsig-more#rsa-sha256}
  #
  #   RSA-SHA1 and RSA-SHA256 are acceptable aliases.
  #
  # - federated_attributes [Optional]
  #
  #   See FederatedAttributesConfig. Any value is allowed for the provider attribute names.
  #
  # @example_request
  #   # Create SAML config
  #   curl 'https://<canvas>/api/v1/accounts/<account_id>/authentication_providers' \
  #        -F 'auth_type=saml' \
  #        -F 'idp_entity_id=<idp_entity_id>' \
  #        -F 'log_in_url=<login_url>' \
  #        -F 'log_out_url=<logout_url>' \
  #        -F 'certificate_fingerprint=<fingerprint>' \
  #        -H 'Authorization: Bearer <token>'
  #
  # @returns AuthenticationProvider
  def create
    aac_data = params.fetch(:authentication_provider, params)

    unless AuthenticationProvider.valid_auth_types.include?(aac_data[:auth_type])
      msg =
        "invalid or missing auth_type '#{aac_data[:auth_type]}', must be one of #{
          AuthenticationProvider.valid_auth_types.join(",")
        }"
      return render(status: :bad_request, json: { errors: [{ message: msg }] })
    end

    position = aac_data.delete(:position)
    # this may seem odd, but we need to ensure that account is set before
    # mfa_required might be set, and ruby maintains insertion order in hashes
    data = { account: @account }.merge(filter_data(aac_data))

    account_config = @account.authentication_providers.build(data)

    if account_config.duplicated_in_account?
      respond_to do |format|
        format.html do
          flash[:error] = t(
            "Duplicate provider %{provider}", provider: account_config.auth_type
          )
          redirect_to(account_authentication_providers_path(@account))
        end
        format.json do
          msg = "duplicate provider #{account_config.auth_type}"
          render json: { errors: [{ message: msg }] }, status: :unprocessable_content
        end
      end
      return
    end

    update_deprecated_account_settings_data(aac_data, account_config)

    unless account_config.save
      respond_to do |format|
        format.html do
          flash[:error] = account_config.errors.full_messages
          redirect_to(account_authentication_providers_path(@account))
        end
        format.json { raise ActiveRecord::RecordInvalid, account_config }
      end
      return
    end

    if position.present?
      account_config.insert_at(position.to_i)
    end

    respond_to do |format|
      format.html { redirect_to(account_authentication_providers_path(@account)) }
      format.json { render json: aac_json(account_config) }
    end
  end

  # @API Update authentication provider
  # Update an authentication provider using the same options as the
  # {api:AuthenticationProvidersController#create Add authentication provider} endpoint.
  # You cannot update an existing provider to a new authentication type.
  #
  # @example_request
  #   # update SAML config
  #   curl -X PUT 'https://<canvas>/api/v1/accounts/<account_id>/authentication_providers/<id>' \
  #        -F 'idp_entity_id=<new_idp_entity_id>' \
  #        -F 'log_in_url=<new_url>' \
  #        -H 'Authorization: Bearer <token>'
  #
  # @returns AuthenticationProvider
  def update
    aac_data = params.fetch(:authentication_provider, params)
    aac = load_aac(params[:id])
    aac_data["auth_type"] ||= aac.auth_type
    update_deprecated_account_settings_data(aac_data, aac)
    position = aac_data.delete(:position)

    if aac.auth_type != aac_data[:auth_type]
      render(json: {
               message: t("no_changing_auth_types",
                          "Can not change type of authorization config, " \
                          "please delete and create new config.")
             },
             status: :bad_request)
      return
    end

    data = filter_data(aac_data)
    aac.assign_attributes(data)

    unless aac.save
      respond_to do |format|
        format.html do
          flash[:error] = aac.errors.full_messages
          redirect_to(account_authentication_providers_path(@account))
        end
        format.json { raise ActiveRecord::RecordInvalid, aac }
      end
      return
    end

    if position.present?
      aac.insert_at(position.to_i)
      aac.save!
    end

    respond_to do |format|
      format.html { redirect_to(account_authentication_providers_path(@account)) }
      format.json { render json: aac_json(aac) }
    end
  end

  # @API Delete authentication provider
  # Delete the config
  #
  # @example_request
  #   curl -X DELETE 'https://<canvas>/api/v1/accounts/<account_id>/authentication_providers/<id>' \
  #        -H 'Authorization: Bearer <token>'
  def destroy
    aac = load_aac(params[:id])

    aac.destroy

    respond_to do |format|
      format.html { redirect_to(account_authentication_providers_path(@account)) }
      format.json { render json: aac_json(aac) }
    end
  rescue ActiveRecord::RecordInvalid
    respond_to do |format|
      format.html do
        flash[:error] = aac.errors.full_messages
        redirect_to(account_authentication_providers_path(@account))
      end
      format.json { render json: { errors: aac.errors.full_messages }, status: :unprocessable_content }
    end
  end

  # @API Restore a deleted authentication provider
  #
  # Restore an authentication provider back to active that was previously deleted. Only
  # available to admins who can manage_account_settings for given root account.
  #
  # @example_request
  #   curl -X PUT 'https://<canvas>/api/v1/accounts/<account_id>/authentication_providers/<id>/restore' \
  #        -H 'Authorization: Bearer <token>'
  #
  # @returns AuthenticationProvider
  def restore
    aac = @account.authentication_providers.find params[:id]

    if aac.deleted? && aac.restore
      render json: aac_json(aac)
    else
      render json: { error: "There was an error restoring the authentication provider" }, status: :bad_request
    end
  end

  def sso_settings_json(account)
    settings = {
      login_handle_name: account.login_handle_name,
      change_password_url: account.change_password_url,
      auth_discovery_url: account.auth_discovery_url,
      unknown_user_url: account.unknown_user_url,
      login_help_url: account.login_help_url
    }

    { sso_settings: settings }
  end

  # @API Show account auth settings
  #
  # The way to get the current state of each account level setting
  # that's relevant to Single Sign On configuration
  #
  # You can list the current state of each setting with "update_sso_settings"
  #
  # @example_request
  #   curl -XGET 'https://<canvas>/api/v1/accounts/<account_id>/sso_settings' \
  #        -H 'Authorization: Bearer <token>'
  #
  # @returns SSOSettings
  def show_sso_settings
    render json: sso_settings_json(@account)
  end

  # @API Update account auth settings
  #
  # For various cases of mixed SSO configurations, you may need to set some
  # configuration at the account level to handle the particulars of your
  # setup.
  #
  # This endpoint accepts a PUT request to set several possible account
  # settings. All setting are optional on each request, any that are not
  # provided at all are simply retained as is.  Any that provide the key but
  # a null-ish value (blank string, null, undefined) will be UN-set.
  #
  # You can list the current state of each setting with "show_sso_settings"
  #
  # @example_request
  #   curl -XPUT 'https://<canvas>/api/v1/accounts/<account_id>/sso_settings' \
  #        -F 'sso_settings[auth_discovery_url]=<new_url>' \
  #        -F 'sso_settings[change_password_url]=<new_url>' \
  #        -F 'sso_settings[login_handle_name]=<new_handle>' \
  #        -H 'Authorization: Bearer <token>'
  #
  # @returns SSOSettings
  def update_sso_settings
    permitted_params = %i[
      login_handle_name
      change_password_url
      auth_discovery_url
      unknown_user_url
      login_help_url
    ]

    sets = params.fetch(:sso_settings, {}).permit(*permitted_params)

    begin
      update_account_settings_from_hash(sets)
    rescue ActiveRecord::RecordInvalid => e
      errors = e.record&.errors
      respond_to do |format|
        format.html do
          flash[:error] = errors&.map(&:message)&.join(", ") || e.message
          redirect_to(account_authentication_providers_path(@account))
        end
        format.json do
          render json: errors || { errors: [e.message] }, status: :unprocessable_content
        end
      end
      return
    end

    respond_to do |format|
      format.html { redirect_to(account_authentication_providers_path(@account)) }
      format.json do
        render json: sso_settings_json(@account)
      end
    end
  end

  def destroy_all
    errors = []
    @account.authentication_providers.active.filter { |ap| ap.visible_to?(@current_user) }.each do |ap|
      unless ap.destroy
        errors.concat(ap.errors.full_messages)
      end
    end

    if errors.any?
      flash[:error] = errors
    end

    redirect_to :account_authentication_providers
  end

  def refresh_saml_metadata
    ap = @account.authentication_providers.active.find(params[:authentication_provider_id])

    if ap&.auth_type != "saml"
      respond_to do |format|
        format.html do
          flash[:error] = t("Unsupported authentication type")
          redirect_to(account_authentication_providers_path(@account))
        end
        format.json do
          return render(status: :bad_request, json: { errors: ["Unsupported authentication type"] })
        end
      end
    elsif ap&.metadata_uri.blank?
      respond_to do |format|
        format.html do
          flash[:error] = t("IdP metadata URI cannot be blank")
          redirect_to(account_authentication_providers_path(@account))
        end
        format.json do
          return render(status: :bad_request, json: { errors: ["A valid metadata URI is required"] })
        end
      end
    else
      AuthenticationProvider::SAML::MetadataRefresher.refresh_providers(providers: [ap])
      respond_to do |format|
        format.html do
          flash[:notice] = t("Metadata refresh has been initiated. Please check back")
          redirect_to(account_authentication_providers_path(@account))
        end
        format.json { render json: { status: "ok" } }
      end
    end
  rescue ActiveRecord::RecordNotFound => e
    render json: { message: e.message }, status: :not_found
  end

  def start_debugging
    ap = @account.authentication_providers.active.find(params[:authentication_provider_id])

    return render(status: :bad_request, json: { errors: ["Unsupported authentication type"] }) unless ap.class.supports_debugging?

    ap.start_debugging
    debug_data(ap)
  end

  def debug_data(ap = nil)
    unless ap
      ap = @account.authentication_providers.active.find(params[:authentication_provider_id])
      return render(status: :bad_request, json: { errors: ["Provider is not currently debugging"] }) unless ap.debugging?
    end

    respond_to do |format|
      format.html do
        render partial: "debug_data",
               locals: { provider: ap },
               layout: false
      end
      format.json do
        render json: {
          debugging: ap.debugging?,
          debug_data: render_to_string(partial: "debug_data",
                                       locals: { provider: ap },
                                       formats: [:html],
                                       layout: false)
        }
      end
    end
  end

  def stop_debugging
    ap = @account.authentication_providers.active.find(params[:authentication_provider_id])
    ap.stop_debugging if ap.class.supports_debugging?
    render json: { status: "ok" }
  end

  protected

  def filter_data(data)
    auth_type = data.delete(:auth_type)
    klass = AuthenticationProvider.find_sti_class(auth_type)

    federated_attributes = data[:federated_attributes]
    federated_attributes = {} if federated_attributes == ""
    federated_attributes = federated_attributes.to_unsafe_h if federated_attributes.is_a?(ActionController::Parameters)

    # mfa_option is so we can keep mfa_required a boolean for backwards compatibility but still use a radio input for it
    data = data.permit(klass.recognized_params + [:mfa_option])
    unless @domain_root_account.grants_right?(@current_user, :manage_site_settings)
      data = data.reject { |k, _| klass.site_admin_params.include?(k.to_sym) }
    end

    data[:federated_attributes] = federated_attributes if federated_attributes
    data[:auth_type] = auth_type
    if data[:mfa_option]
      data[:mfa_required] = data[:mfa_option] == "required"
      data[:skip_internal_mfa] = data[:mfa_option] == "bypass"
      data.delete(:mfa_option)
    end

    data
  end

  # These settings were moved to the account settings level,
  # but we can't just change the API with no warning, so this keeps
  # them able to update through the API for an AAC until we get appropriate notifications
  # sent and have given reasonable time to update any integrations.
  #  --2015-05-08
  def update_deprecated_account_settings_data(data, aac)
    data ||= {}
    data = data.slice(*aac.class.deprecated_params)
    update_account_settings_from_hash(data)
  end

  def update_account_settings_from_hash(data)
    return if data.empty?

    data.each do |setting, value|
      @account.public_send(:"#{setting}=", value.presence)
    end
    @account.save!
  end

  def load_aac(aac_id)
    @account.authentication_providers.active.find(aac_id)
  end
end
