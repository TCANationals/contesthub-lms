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

module AssignmentsHelper
  include GradeDisplay

  def multiple_due_dates
    # can use this method as the single source of rendering multiple due dates
    # for now, just text, but eventually, a bubble/dialog/link/etc, rendering
    # the information contained in the varied_due_date parameter
    I18n.t "#assignments.multiple_due_dates", "Multiple Due Dates"
  end

  def due_at(assignment, user)
    if assignment.multiple_due_dates_apply_to?(user)
      overrides = assignment.dates_hash_visible_to(user)
      if overrides.length > 1
        multiple_due_dates
      else
        single_due_at(assignment, user)
      end
    else
      single_due_at(assignment, user)
    end
  end

  def single_due_at(assignment, user)
    assignment = assignment.overridden_for(user)
    due_date = assignment.due_at || assignment.applied_overrides.filter_map(&:due_at).first
    due_date ? datetime_string(due_date) : I18n.t("No Due Date")
  end

  def assignment_publishing_enabled?(assignment, user)
    assignment.grants_right?(user, :update)
  end

  def assignment_submission_button(assignment, user, user_submission, hidden)
    if assignment.expects_submission? && can_do(assignment, user, :submit)
      submit_text = user_submission.try(:has_submission?) ? I18n.t("New Attempt") : I18n.t("Start Assignment")
      late = user_submission.try(:late?) ? "late" : ""
      options = {
        type: "button",
        class: "Button Button--primary submit_assignment_link #{late}",
        disabled: user_submission && user_submission.attempts_left == 0
      }
      options[:style] = "display: none;" if hidden

      content_tag("button", submit_text, options)
    end
  end

  def user_crumb_name
    @user.try_rescue(:short_name)
  end

  def i18n_grade(grade, grading_type = nil)
    return unless grade

    if grading_type == "pass_fail" && %w[complete incomplete].include?(grade)
      return (grade == "complete") ? I18n.t("Complete") : I18n.t("Incomplete")
    end

    begin
      number = Float(grade.sub(/%$/, ""))

      if grading_type.nil?
        grading_type = (/%$/ =~ grade) ? "percent" : "points"
      end
      if grading_type == "points" || grading_type == "percent"
        return I18n.n(round_if_whole(number), percentage: (grading_type == "percent"))
      end
    rescue ArgumentError
      # ignore
    end

    return replace_dash_with_minus(grade) if grading_type == "letter_grade"

    grade
  end

  def show_rubric_section?
    can_do(@assignment, @current_user, :update)
  end
end
