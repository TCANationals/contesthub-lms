# frozen_string_literal: true

#
# Copyright (C) 2012 - present Instructure, Inc.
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

# includes Enrollment json helpers
module Api::V1::UserProfile
  include Api::V1::User

  def user_profile_json(profile, current_user, session, includes = [], context = @context)
    includes ||= []

    user = profile.user

    json = user_json(user, current_user, session, ["avatar_url"], context, nil, ["pseudonym"])
    # don't unintentionally include stuff added to user_json
    json.slice! :id,
                :name,
                :short_name,
                :sortable_name,
                :sis_user_id,
                :sis_login_id,
                :login_id,
                :avatar_url,
                :integration_id,
                :pronouns

    json[:title] = profile.title
    json[:bio] = profile.bio
    json[:pronunciation] = profile.pronunciation
    json[:primary_email] = user.email if user.grants_right?(current_user, :read_email_addresses)
    can_read_login = user.grants_right?(current_user, :view_user_logins)
    can_read_sis = user.grants_any_right?(current_user, :read_sis, :manage_sis)
    if can_read_login || can_read_sis
      pseudo = SisPseudonym.for(user, @domain_root_account, type: :implicit, require_sis: false, current_user:)
      json[:login_id] = pseudo&.unique_id if can_read_login
      if can_read_sis
        json[:sis_user_id] = pseudo&.sis_user_id
        json[:integration_id] = pseudo&.integration_id
      end
    end
    zone = user.time_zone || @domain_root_account.try(:default_time_zone) || Time.zone
    json[:time_zone] = zone.tzinfo.name
    json[:locale] = user.locale
    json[:effective_locale] = I18n.locale if user == current_user

    if user == current_user
      json[:k5_user] = k5_user?
      json[:use_classic_font_in_k5] = use_classic_font?
    end

    if includes.include? "uuid"
      json[:uuid] = user.uuid
    end

    json
  end
end
