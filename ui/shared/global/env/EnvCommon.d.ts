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
 * Common ENV variables, from ApplicationController#js_env
 *
 * Optional variables are best-effort marked as such.
 */

type Setting =
  | 'manual_mark_as_read'
  | 'release_notes_badge_disabled'
  | 'collapse_global_nav'
  | 'collapse_course_nav'
  | 'hide_dashcard_color_overlays'
  | 'comment_library_suggestions_enabled'
  | 'elementary_dashboard_disabled'
  | 'suppress_assignments'

type Role = {
  addable_by_user: boolean
  base_role_name: string
  deleteable_by_user: boolean
  id: string
  label: string
  name: string
  plural_label: string
}

export type GroupOutcome = {
  id: string
  title: string
  vendor_guid: string
  url: string
  subgroups_url: string
  outcomes_url: string
  can_edit: boolean
  import_url: string
  context_id: string
  context_type: string
  description: string
}

export interface EnvCommon {
  ASSET_HOST: string
  JOURNEY_URL?: string
  WIKI_PAGE_ID?: string
  WIKI_PAGE_UPDATED_AT?: string
  FILE_ID?: string
  STUDY_ASSIST_TOOLS?: string[]
  active_brand_config_json_url: string
  active_brand_config: {
    variables: Record<string, string>
  }
  badge_counts?: {
    assignments: number
    grades: number
    alerts: number
    submissions: number
    total: number
  }
  confetti_branding_enabled: boolean
  url_to_what_gets_loaded_inside_the_tinymce_editor_css: string
  url_for_high_contrast_tinymce_editor_css: string[]
  csp?: string
  current_user_id: string | null
  current_user_global_id: string
  current_user_uuid: string | null
  COURSE_ROLES: Role[]
  COURSE_USERS_PATH?: string
  current_user_roles: string[]
  current_user_is_student: boolean
  current_user_is_admin: boolean
  user_is_only_student: boolean
  current_user_types: string[]
  files_domain: string
  ACCOUNT_ID: string
  DOMAIN_ROOT_ACCOUNT_ID: string
  DOMAIN_ROOT_ACCOUNT_UUID: string
  ROOT_ACCOUNT_ID: string
  ROOT_OUTCOME_GROUP: GroupOutcome
  k12: false
  help_link_name: string
  help_link_icon: string
  use_high_contrast: boolean
  use_dyslexic_font?: boolean
  auto_show_cc: boolean
  disable_celebrations: boolean
  disable_keyboard_shortcuts: boolean
  comment_library_suggestions_enabled: boolean
  INCOMPLETE_REGISTRATION: boolean
  SETTINGS: Record<Setting, boolean>
  RAILS_ENVIRONMENT: 'development' | 'CD' | 'Beta' | 'Production' | string
  PARSE_LINK_HEADER_THROW_ON_MAXLEN_EXCEEDED?: boolean
  PREFERENCES?: {
    hide_dashcard_color_overlays: boolean
    custom_colors: unknown
  }

  DATA_COLLECTION_ENDPOINT?: string

  /**
   * In milliseconds
   */
  flashAlertTimeout?: number
  KILL_JOY: boolean
  DIRECT_SHARE_ENABLED: boolean
  current_user: {
    id: string
    anonymous_id: string
    display_name: string
    avatar_image_url: string
    html_url: string
    pronouns: null | string
    fake_student: boolean
    avatar_is_fallback: boolean
    email?: string
  }
  page_view_update_url: string
  IS_LARGE_ROSTER: boolean
  context_asset_string: string
  ping_url: string
  TIMEZONE: string
  CONTEXT_TIMEZONE?: string

  LOCALE: string
  LOCALES: string[]
  BIGEASY_LOCALE: string
  MOMENT_LOCALE: string
  rce_auto_save_max_age_ms: number
  K5_USER: boolean
  K5_FONT_ONLY?: boolean
  USE_CLASSIC_FONT: string
  K5_HOMEROOM_COURSE: string
  K5_SUBJECT_COURSE: string
  LOCALE_TRANSLATION_FILE: string
  DEFAULT_DUE_TIME?: string
  TIMEZONES: Array<{name: string; name_with_hour_offset: string}>
  DEFAULT_TIMEZONE_NAME: string
  captcha_site_key: string

  FEATURES: Partial<
    Record<
      | SiteAdminFeatureId
      | RootAccountFeatureId
      | RootAccountServiceId
      | BrandAccountFeatureId
      | OtherFeatureId,
      boolean
    >
  >

  breadcrumbs?: {name: string; url: string}[]
  enhanced_rubrics_enabled?: boolean
}

/**
 * From ApplicationController#JS_ENV_SITE_ADMIN_FEATURES
 */
export type SiteAdminFeatureId =
  | 'a11y_checker_additional_resources'
  | 'a11y_checker_close_issues'
  | 'a11y_checker_ga2_features'
  | 'courses_popout_sisid'
  | 'dashboard_graphql_integration'
  | 'enhanced_course_creation_account_fetching'
  | 'explicit_latex_typesetting'
  | 'feature_flag_ui_sorting'
  | 'files_a11y_rewrite'
  | 'files_a11y_rewrite_toggle'
  | 'files_a11y_folder_duplicates'
  | 'instui_for_import_page'
  | 'instui_header'
  | 'instui_nav'
  | 'multiselect_gradebook_filters'
  | 'permanent_page_links'
  | 'render_both_to_do_lists'
  | 'scheduled_feedback_releases'
  | 'validate_call_to_action'
/**
 * From ApplicationController#JS_ENV_ROOT_ACCOUNT_FEATURES
 */
export type RootAccountFeatureId =
  | 'accessibility_automatic_scanning'
  | 'buttons_and_icons_root_account'
  | 'create_course_subaccount_picker'
  | 'disable_iframe_sandbox_file_show'
  | 'extended_submission_state'
  | 'grading_rubrics_pagination'
  | 'instui_nav'
  | 'login_registration_ui_identity'
  | 'mobile_offline_mode'
  | 'modules_requirements_allow_percentage'
  | 'nav_menu_links'
  | 'non_scoring_rubrics'
  | 'product_tours'
  | 'rce_lite_enabled_speedgrader_comments'
  | 'rce_transform_loaded_content'
  | 'restrict_student_access'
  | 'rubric_criterion_range'
  | 'scheduled_page_publication'
  | 'substitution_variable_display'
  | 'top_navigation_placement'
  | 'course_navigation_and_feature_options_permissions'

/**
 * From ApplicationController#JS_ENV_ROOT_ACCOUNT_SERVICES
 */
export type RootAccountServiceId = 'account_survey_notifications'

/**
 * From ApplicationController#JS_ENV_BRAND_ACCOUNT_FEATURES
 */
export type BrandAccountFeatureId = 'embedded_release_notes'

/**
 * Feature id exported in ApplicationController that aren't mentioned in
 * JS_ENV_SITE_ADMIN_FEATURES or JS_ENV_ROOT_ACCOUNT_FEATURES or JS_ENV_BRAND_ACCOUNT_FEATURES
 */
export type OtherFeatureId =
  | 'canvas_k6_theme'
  | 'new_math_equation_handling'

/**
 * From ApplicationHelper#set_tutorial_js_env
 */
export interface EnvCommonNewUserTutorial {
  NEW_USER_TUTORIALS: {is_enabled: boolean}
}
