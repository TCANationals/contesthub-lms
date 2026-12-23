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

interface Course {
  readonly id: string
  readonly name: string
  readonly start_at: string
  readonly end_at: string
  readonly created_at: string
  readonly time_zone?: string
  readonly default_view?: 'feed' | 'wiki' | 'modules' | 'assignments' | 'syllabus' | null
  readonly is_student?: boolean
  readonly is_instructor?: boolean
  readonly front_page_title?: string
  readonly pages_url?: string
  readonly course_student_count?: string
  readonly max_variants_per_tag_category?: number
}

export type EnvCourse = EnvCourseCommon & Partial<EnvCourseCommon>

/**
 * Course related ENV
 */
export interface EnvCourseCommon {
  COURSE: Course
  course?: Course

  /**
   * From CoursesController#index
   */
  CREATE_COURSES_PERMISSIONS?: {
    PERMISSION: boolean
    RESTRICT_TO_MCC_ACCOUNT: boolean
  }

  /**
   * From CoursesController#statistics
   */
  RECENT_STUDENTS_URL?: string
}

/**
 * Course settings page related variables
 *
 * From CoursesController#settings
 */
export interface EnvCourseSettings {
  CAN_EDIT_RESTRICT_QUANTITATIVE_DATA: boolean
  COURSE_ID: string
  /**
   * From "/api/v1/courses/#{@context.id}/users"
   */
  USERS_URL: string
  ALL_ROLES: Array<{
    base_role_name: string
    name: string
    label: string
    plural_label: string
    id: string
    custom_roles: unknown[]
    count: number
  }>
  /**
   * From "/courses/#{@context.id}"
   */
  COURSE_ROOT_URL: string

  USER_PARAMS: {
    include: Array<'email' | 'enrollments' | 'locked' | string>
  }
  PERMISSIONS: {
    can_manage_courses: boolean
    manage_students: boolean
    manage_account_settings: boolean
    manage_feature_flags: boolean
    manage: boolean
    edit_course_availability: boolean

    can_allow_course_admin_actions: boolean

    manage_course_content_edit: boolean

    manage_course_details: boolean

    manage_course_navigation: boolean

    manage_course_feature_options: boolean
  }
  /**
   * Example: "/courses/119048"
   */
  CONTEXT_BASE_URL: string

  COURSE_COLOR: false | string
  COURSE_COLORS_ENABLED: boolean
  COURSE_VISIBILITY_OPTION_DESCRIPTIONS: {
    course: string
    institution: string
    public: string
  }
  STUDENTS_ENROLLMENT_DATES: unknown | null
  DEFAULT_TERM_DATES: {
    start_at: unknown | null
    end_at: unknown | null
  }
  COURSE_DATES: {
    start_at: unknown | null
    end_at: unknown | null
  }
  RESTRICT_STUDENT_PAST_VIEW_LOCKED: false
  RESTRICT_STUDENT_FUTURE_VIEW_LOCKED: false
  RESTRICT_QUANTITATIVE_DATA: false
  PREVENT_COURSE_AVAILABILITY_EDITING_BY_TEACHERS: unknown | null

  NEW_USER_TUTORIALS?: {
    is_enabled: boolean
  }
}