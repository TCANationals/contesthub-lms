/*
 * Copyright (C) 2023 - present Instructure, Inc.
 *
 * This file is part of Canvas.
 *
 * Canvas is free software: you can redistribute it and/or modify it under
 * the terms of the GNU Affero General Public License as published by the Free
 * Software Foundation, version 3 of the License.
 *
 * Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
 * WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
 * A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
 * details.
 *
 * You should have received a copy of the GNU Affero General Public License along
 * with this program. If not, see <http://www.gnu.org/licenses/>.
 */

/**
 * Assignments environment data.
 *
 * From assignments_controller.rb
 */
export type EnvAssignments = Partial<EnvAssignmentsA2StudentView> &
  Partial<EnvAssignmentsA2TeacherView>

/**
 * A2-related ENV variables.
 *
 * Ideally, the optionality of these would match the ruby, but that's
 * hard to follow, so no guarantee.
 *
 * From AssignmentsController#render_a2_student_view
 */
export interface EnvAssignmentsA2StudentView {
  a2_student_view: boolean
  restrict_quantitative_data: boolean
  grading_scheme: any
  points_based: boolean
  scaling_factor: number

  belongs_to_unpublished_module: boolean
  ASSIGNMENT_ID: string | number
  ASSIGNMENT_POINTS?: number
  CONFETTI_ENABLED: boolean
  CURRENT_USER_CAN_GRADE_SUBMISSION: boolean
  EMOJIS_ENABLED: boolean
  EMOJI_DENY_LIST: any[]
  COURSE_ID: string | number
  MODULE_ITEM_ID?: string | number
  PREREQS: any
  SUBMISSION_ID: string | number
  SECTION_LIST?: EnvSection[]
  HAS_GRADING_PERIODS?: boolean
  active_grading_periods?: any[]
}

export interface EnvAssignmentsA2TeacherView {
  CAN_EDIT_ASSIGNMENTS: boolean
}

export interface EnvSection {
  end_at: string | null
  id: string
  override_course_and_term_dates: boolean | null
  start_at: string | null
}
