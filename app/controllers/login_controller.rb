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
#

class LoginController < ApplicationController
  include Login::Shared

  before_action :forbid_on_files_domain, except: :clear_file_session
  before_action :run_login_hooks, only: :new
  before_action :fix_ms_office_redirects, only: :new
  skip_before_action :require_reacceptance_of_terms
  skip_before_action :require_user, only: %i[clear_file_session logout_landing new]

  def new
    if @current_user &&
       !params[:force_login] &&
       !params[:confirm] &&
       !params[:expected_user_id] &&
       !session[:used_remember_me_token]
      redirect_to dashboard_url
      return
    end

    if params[:needs_cookies] == "1"
      @needs_cookies = true
      return render "shared/unauthorized", layout: "application", status: :unauthorized
    end

    session[:expected_user_id] = params[:expected_user_id].to_i if params[:expected_user_id]
    session[:confirm] = params[:confirm] if params[:confirm]
    session[:enrollment] = params[:enrollment] if params[:enrollment]

    if @current_pseudonym
      params[:login_hint] ||= @current_pseudonym.unique_id
    end
    params[:login_hint] ||= params.dig(:pseudonym_session, :unique_id)

    # deprecated redirect; link directly to /login/canvas
    params[:authentication_provider] = "canvas" if params["canvas_login"]
    # deprecated redirect; they should already know the correct type
    params[:authentication_provider] ||= params[:id]

    redirect_to_discovery_url
    return if performed?

    if flash[:delegated_message]
      # we had an error from an SSO - we need to show it
      @headers = false
      @show_left_side = false

      return render
    end

    if params[:authentication_provider]
      auth_type = @domain_root_account
                  .authentication_providers
                  .active
                  .find(params[:authentication_provider])
                  .auth_type
      params[:id] = params[:authentication_provider] if params[:authentication_provider] != auth_type
    end

    redirect_to_specific_provider(auth_type)
  end

  # DELETE /logout
  def destroy
    redirect = logout_current_user_for_idp
    return if performed?

    redirect_to redirect || login_url
  end

  # GET /logout
  def logout_landing
    # logged in; ask them to log out
    return render :logout_confirm if @current_user

    # not logged in at all; send them to login
    redirect_to login_url unless flash[:logged_out]
    # just barely logged out. render a landing page asking them to log in again.
    # render :logout_landing
  end

  def clear_file_session
    session.delete("file_access_user_id")
    session.delete("file_access_expiration")
    session[:permissions_key] = SecureRandom.uuid

    render plain: "ok"
  end

  private

  def redirect_to_discovery_url
    if @domain_root_account.auth_discovery_url(request) && !params[:authentication_provider]
      auth_discovery_url = @domain_root_account.auth_discovery_url(request)
      if flash[:delegated_message]
        auth_discovery_url << (URI.parse(auth_discovery_url).query ? "&" : "?")
        auth_discovery_url << "message=#{URI::DEFAULT_PARSER.escape(flash[:delegated_message])}"
      end
      redirect_to auth_discovery_url, @domain_root_account.auth_discovery_url_options(request)
      increment_statsd(:discovery_redirect)
    end
  end

  def redirect_to_specific_provider(auth_type)
    auth_type ||= inferred_auth_type
    auth_type ||= "canvas"

    redirect_to url_for({ controller: "login/#{auth_type}", action: :new }
      .merge(params.permit(:id, :login_hint).to_unsafe_h))
  end

  def inferred_auth_type
    @domain_root_account.authentication_providers.active.first&.auth_type
  end

  def auth_type; end
end
