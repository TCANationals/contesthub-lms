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

module DashboardHelper
  def user_dashboard_view
    dashboard_view = @current_user&.dashboard_view
    dashboard_view = "activity" if @current_user&.preferences&.dig(:recent_activity_dashboard) && !@current_user.preferences[:dashboard_view]
    dashboard_view
  end

  def show_cards?
    user_dashboard_view == "cards"
  end

  def show_recent_activity?
    user_dashboard_view == "activity"
  end

  def show_welcome_message?
    @current_user.present? && !@current_user.has_active_enrollment?
  end

  def welcome_message
    if @current_user.has_future_enrollment?
      t("#users.welcome.unpublished_courses_message", <<~TEXT)
        You've enrolled in one or more courses that have not started yet. Once
        those courses are available, you will see information about them here
        and in the navigation on the left side. In the meantime, feel free to sign up for
        more courses or set up your profile.
      TEXT
    else
      t("#users.welcome.no_courses_message", <<~TEXT)
        You don't have any courses, so this page won't be very exciting for now.
        Once you've created or signed up for courses, you'll start to see
        activity from all of your classes.
      TEXT
    end
  end

  def activity_category_links(category, items)
    max_contexts = 4
    contexts = items.map { |i| [i.context.name, i.context.linked_to] }.uniq
    contexts_count = contexts.count

    # use the "and x more..." phrasing if > max_contexts contexts
    if contexts_count > max_contexts
      contexts = contexts.take(max_contexts)
      contexts << [I18n.t("helpers.dashboard_helper.x_more", "%{x} more...", x: contexts_count - max_contexts), nil]
    end

    contexts.map do |name, url|
      url.present? ? tag.a(name, href: url, aria: { label: "#{accessibility_category_label(category)} for #{name}" }) : h(name)
    end.to_sentence.html_safe # rubocop:disable Rails/OutputSafety
  end

  def accessibility_category_label(category)
    case category
    when "Assignment"
      I18n.t("helpers.dashboard_helper.assignment_label", "Visit Course Assignments")
    else
      raise "Unknown activity category"
    end
  end

  def category_details_label(category)
    case category
    when "Assignment"
      I18n.t("helpers.dashboard_helper.assignment_details", "Assignment Details")
    else
      raise "Unknown activity category"
    end
  end

  def activity_category_title(category, items)
    case category
    when "Assignment"
      I18n.t("helpers.dashboard_helper.x_new_in_assignments",
             { one: "*1* Assignment Notification", other: "*%{count}* Assignment Notifications" },
             { count: items.size, wrapper: '<b class="count">\1</b>' })
    else
      raise "Unknown activity category"
    end
  end

  def map_courses_for_menu(courses, opts = {})
    Course.preload_menu_data_for(courses, @current_user, preload_favorites: true)
    mapped = courses.map do |course|
      presenter = CourseForMenuPresenter.new(course, @current_user, @domain_root_account, session, opts)
      presenter.to_h
    end

    mapped.sort_by { |h| h[:position] || ::CanvasSort::Last }
  end
end
