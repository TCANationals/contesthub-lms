/*
 * Copyright (C) 2011 - present Instructure, Inc.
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

import React from 'react'
import {legacyRender} from '@canvas/react'

import {Spinner} from '@instructure/ui-spinner'
import ready from '@instructure/ready'

import {useScope as createI18nScope} from '@canvas/i18n'
import {GenericErrorPage} from '@canvas/generic-error-page'
import {reportError, canvasErrorPageTranslations} from '@canvas/error-page-utils'
import errorShipUrl from '@canvas/images/ErrorShip.svg'
import {executeQuery} from '@canvas/graphql'
import speedGrader from './jquery/speed_grader'
import SGUploader from './sg_uploader'
import getRCSProps from '@canvas/rce/getRCSProps'

const I18n = createI18nScope('speed_grader')

ready(() => {
  function speedGraderProps() {
    const params = new URLSearchParams(window.location.search)
    const sgUploader = new SGUploader()

    return {
      executeQuery,
      platform: 'canvas',
      mutationFns: {
        postSubmissionCommentMedia: sgUploader?.doUploadByFile,
      },
      context: {
        userId: window.ENV.current_user_id,
        assignmentId: params.get('assignment_id'),
        studentId: params.get('student_id'),
        hrefs: {
          heroIcon: `/courses/${window.ENV.course_id}/gradebook`,
        },
        // @ts-expect-error
        emojisDenyList: window.ENV.EMOJI_DENY_LIST ? window.ENV.EMOJI_DENY_LIST.split(',') : [],
        // @ts-expect-error
        fixedWarnings: window.ENV.fixed_warnings || [],
        lang: ENV.LOCALE || ENV.BIGEASY_LOCALE || window.navigator.language,
        currentUserIsAdmin: ENV.current_user_is_admin ?? false,
        canDeleteAttachments: window.ENV.can_delete_attachments,
        themeOverrides: window.CANVAS_ACTIVE_BRAND_VARIABLES ?? null,
        useDyslexicFont: window.ENV.use_dyslexic_font ?? false,
        useHighContrast: window.ENV.use_high_contrast ?? false,
        disableKeyboardShortcuts: window.ENV.disable_keyboard_shortcuts ?? false,
        commentLibrarySuggestionsEnabled: window.ENV.comment_library_suggestions_enabled ?? false,
        lateSubmissionInterval: window.ENV.late_policy?.late_submission_interval || 'day',
        permissions: {
          canManageGrades: window.ENV.MANAGE_GRADES ?? false,
          // @ts-expect-error
          canViewAllGrades: window.ENV.VIEW_ALL_GRADES ?? false,
        },
        // @ts-expect-error
        gradebookGroupFilterId: window.ENV.gradebook_group_filter_id ?? null,
        // @ts-expect-error
        gradebookSectionFilters: window.ENV.gradebook_section_filter_id ?? null,
        // @ts-expect-error
        showInactiveEnrollments: window.ENV.show_inactive_enrollments ?? false,
        // @ts-expect-error
        showConcludedEnrollments: window.ENV.show_concluded_enrollments ?? false,
        userTimeZone:
          window.ENV.TIMEZONE ||
          Intl.DateTimeFormat().resolvedOptions().timeZone ||
          window.ENV.CONTEXT_TIMEZONE ||
          'UTC',
        // @ts-expect-error
        masquerade: window.ENV.masquerade ?? null,
        rceTrayProps: getRCSProps(),
      },
      features: {
        // @ts-expect-error
        a2StudentEnabled: window.ENV.A2_STUDENT_ENABLED ?? false,
        extendedSubmissionState: window.ENV.FEATURES.extended_submission_state ?? false,
        emojisEnabled: !!window.ENV.EMOJIS_ENABLED,
        // @ts-expect-error
        enhancedRubricsEnabled: window.ENV.ENHANCED_RUBRICS_ENABLED ?? false,
        // @ts-expect-error
        commentLibraryEnabled: window.ENV.COMMENT_LIBRARY_FEATURE_ENABLED ?? false,
        consolidatedMediaPlayerEnabled: true,
        // @ts-expect-error
        restrictQuantitativeDataEnabled: window.ENV.RESTRICT_QUANTITATIVE_DATA_ENABLED ?? false,
        // @ts-expect-error
        gradeByStudentEnabled: window.ENV.GRADE_BY_STUDENT_ENABLED ?? false,
        // @ts-expect-error
        stickersEnabled: window.ENV.STICKERS_ENABLED_FOR_ASSIGNMENT ?? false,
        filterSpeedGraderByStudentGroupEnabled:
          // @ts-expect-error
          window.ENV.FILTER_SPEEDGRADER_BY_STUDENT_GROUP_ENABLED ?? false,
        // @ts-expect-error
        multiselectFiltersEnabled: window.ENV.MULTISELECT_FILTERS_ENABLED ?? false,
        // @ts-expect-error
        commentBankPerAssignmentEnabled: window.ENV.COMMENT_BANK_PER_ASSIGNMENT_ENABLED ?? false,
      },
    }
  }

  const classicContainer = document.querySelector('#classic_speedgrader_container')

  if (classicContainer instanceof HTMLElement) {
    // touch punch simulates mouse events for touch devices

    require('./touch_punch.js')

    const mountPoint = document.getElementById('speed_grader_loading')

    legacyRender(
      <div
        style={{
          position: 'fixed',
          left: 0,
          top: 0,
          right: 0,
          bottom: 0,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
        }}
      >
        <Spinner renderTitle={I18n.t('Loading')} margin="large auto 0 auto" />
      </div>,
      mountPoint,
    )
    speedGrader.setup()
    return
  }

  speedGrader.setupForSG2()

  const mountPoint = document.querySelector('#react-router-portals')

  // The feature must be enabled AND we must be handed the speedgrader platform URL
  // @ts-expect-error
  if (!window.ENV.PLATFORM_SERVICE_SPEEDGRADER_ENABLED || !window.REMOTES?.speedgrader) {
    legacyRender(
      <GenericErrorPage
        imageUrl={errorShipUrl}
        onReportError={reportError}
        translations={canvasErrorPageTranslations}
        errorMessage={[
          // @ts-expect-error
          !window.ENV.PLATFORM_SERVICE_SPEEDGRADER_ENABLED &&
            I18n.t('SpeedGrader Platform is not enabled'),
          !window.REMOTES?.speedgrader && 'window.REMOTES?.speedgrader is missing',
        ]
          .filter(Boolean)
          .join('; ')}
        errorSubject={I18n.t('SpeedGrader loading error')}
        errorCategory={I18n.t('SpeedGrader Error Page')}
      />,
      mountPoint,
    )
    return
  }

  // @ts-expect-error
  import('speedgrader/appInjector')
    .then(module => {
      const props = speedGraderProps()
      module.render(mountPoint, props)
    })
    .catch(error => {
      console.error('Failed to load SpeedGrader', error)

      legacyRender(
        <GenericErrorPage
          imageUrl={errorShipUrl}
          onReportError={reportError}
          translations={canvasErrorPageTranslations}
          errorMessage={error.message}
          errorSubject={I18n.t('SpeedGrader loading error')}
          errorCategory={I18n.t('SpeedGrader Error Page')}
        />,
        mountPoint,
      )
    })
})
