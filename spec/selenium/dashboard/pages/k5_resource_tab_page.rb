# frozen_string_literal: true

#
# Copyright (C) 2021 - present Instructure, Inc.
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

require_relative "../../common"
require_relative "../../helpers/color_common"

module K5ResourceTabPageObject
  include ColorCommon

  #------------------------- Selectors --------------------------
  #

  def email_link_selector(email_address)
    "a[href = 'mailto:#{email_address}']"
  end

  def important_info_content_selector
    ".user_content"
  end

  def important_info_edit_pencil_selector
    "[data-testid='important-info-edit']"
  end

  def important_info_link_selector
    ".syllabus"
  end

  def instructor_bio_selector(inst_bio)
    "//*[@data-automation = 'instructor-bio' and text() = '#{inst_bio}']"
  end

  def instructor_role_selector(inst_role)
    "//*[@data-automation = 'instructor-role' and text() = '#{inst_role}']"
  end

  def staff_selector(staff_name)
    "h3:contains('#{staff_name}')"
  end

  #------------------------- Elements --------------------------

  def email_link(email_address)
    f(email_link_selector(email_address))
  end

  def important_info_link
    f(important_info_link_selector)
  end

  def important_info_content
    f(important_info_content_selector)
  end

  def important_info_content_list
    ff(important_info_content_selector)
  end

  def important_info_edit_pencil
    f(important_info_edit_pencil_selector)
  end

  def instructor_bio(instructor_bio)
    fxpath(instructor_bio_selector(instructor_bio))
  end

  def instructor_role(role_type)
    fxpath(instructor_role_selector(role_type))
  end

  def staff_heading(staff_name)
    fj(staff_selector(staff_name))
  end

  #----------------------- Actions & Methods -------------------------
  #----------------------- Click Items -------------------------------

  def click_important_info_edit_pencil
    important_info_edit_pencil.click
  end

  #----------------------------Element Management---------------------#

  def important_info_text_list
    important_info_content_list.map(&:text)
  end

end
