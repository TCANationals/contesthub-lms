/*
 * Copyright (C) 2013 - present Instructure, Inc.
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

import {useScope as createI18nScope} from '@canvas/i18n'
import $ from 'jquery'
import '@canvas/jquery/jquery.ajaxJSON'
import React from 'react'
import {render, rerender} from '@canvas/react'
import axios from '@canvas/axios'
import Assignment from '@canvas/assignments/backbone/models/Assignment'
import PublishButtonView from '@canvas/publish-button-view'
import SpeedgraderLinkView from './backbone/views/SpeedgraderLinkView'
import vddTooltip from '@canvas/due-dates/react/vddTooltip'
import MarkAsDone from '@canvas/util/jquery/markAsDone'
import '@canvas/jquery/jquery.instructure_forms'
import StudentGroupFilter from '@canvas/student-group-filter'
import SpeedGraderLink from '@canvas/speed-grader-link'
import DirectShareCourseTray from '@canvas/direct-sharing/react/components/DirectShareCourseTray'
import {setupSubmitHandler} from '@canvas/assignments/jquery/reuploadSubmissionsHelper'
import ready from '@instructure/ready'
import ItemAssignToManager from '@canvas/context-modules/differentiated-modules/react/Item/ItemAssignToManager'
import {
  RubricAssignmentContainer,
  RubricSelfAssessmentSettingsWrapper,
} from '@canvas/rubrics/react/RubricAssignment'
import {
  mapRubricUnderscoredKeysToCamelCase,
  mapRubricAssociationUnderscoredKeysToCamelCase,
} from '@canvas/rubrics/react/utils'
import sanitizeHtml from 'sanitize-html-with-tinymce'
import {containsHtmlTags, formatMessage} from '@canvas/util/TextHelper'
import type {Root} from 'react-dom/client'

// @ts-expect-error - INST is a Canvas global not in Window types
if (!('INST' in window)) window.INST = {}

const I18n = createI18nScope('assignment')

// Keep track of React roots
const roots = new Map<string, Root>()

function createOrUpdateRoot(elementId: string, component: React.ReactElement) {
  const container = document.getElementById(elementId)
  if (!container) return

  let root = roots.get(elementId)
  if (!root) {
    root = render(component, container)
    roots.set(elementId, root)
  } else {
    rerender(root, component)
  }
}

function unmountRoot(elementId: string) {
  const root = roots.get(elementId)
  if (root) {
    root.unmount()
    roots.delete(elementId)
  }
}

ready(() => {
  const comments = document.getElementsByClassName('comment_content')
  Array.from(comments).forEach(comment => {
    const content = (comment instanceof HTMLElement ? comment.dataset.content : '') || ''
    const formattedComment = containsHtmlTags(content)
      ? sanitizeHtml(content)
      : formatMessage(content)
    comment.innerHTML = formattedComment
  })

})

let studentGroupSelectionRequestTrackers: Array<{selectedStudentGroupId: string}> = []

function onStudentGroupSelected(selectedStudentGroupId: string) {
  if (selectedStudentGroupId !== '0') {
    const tracker = {selectedStudentGroupId}
    studentGroupSelectionRequestTrackers.push(tracker)

    // @ts-expect-error
    ENV.selected_student_group_id = selectedStudentGroupId
    renderStudentGroupFilter()
    renderSpeedGraderLink()

    axios
      .put(`/api/v1/courses/${ENV.COURSE_ID}/gradebook_settings`, {
        gradebook_settings: {
          filter_rows_by: {
            student_group_id: selectedStudentGroupId,
            student_group_ids: [selectedStudentGroupId],
          },
        },
      })
      .finally(() => {
        studentGroupSelectionRequestTrackers = studentGroupSelectionRequestTrackers.filter(
          item => item !== tracker,
        )
        renderSpeedGraderLink()
      })
  }
}

function renderSpeedGraderLink() {
  const disabled =
    // @ts-expect-error
    ENV.SETTINGS.filter_speed_grader_by_student_group &&
    // @ts-expect-error
    (!ENV.selected_student_group_id || studentGroupSelectionRequestTrackers.length > 0)

  createOrUpdateRoot(
    'speed_grader_link_mount_point',
    <SpeedGraderLink
      disabled={disabled}
      // @ts-expect-error
      href={ENV.speed_grader_url}
      disabledTip={I18n.t('Must select a student group first')}
    />,
  )
}

function renderStudentGroupFilter() {
  createOrUpdateRoot(
    'student_group_filter_mount_point',
    <StudentGroupFilter
      // @ts-expect-error
      categories={ENV.group_categories}
      label={I18n.t('Select Group to Grade')}
      onChange={onStudentGroupSelected}
      // @ts-expect-error
      value={ENV.selected_student_group_id}
    />,
  )
}

const promiseToGetModuleSequenceFooter = import('@canvas/module-sequence-footer')
$(() => {
  const $el = $('#assignment_publish_button')
  if ($el.length > 0) {
    // @ts-expect-error TS7 migration
    const model = new Assignment({
      id: $el.attr('data-id'),
      unpublishable: !$el.hasClass('disabled'),
      published: $el.hasClass('published'),
    })
    model.doNotParse()

    // @ts-expect-error
    new SpeedgraderLinkView({model, el: '#assignment-speedgrader-link'}).render()
    // @ts-expect-error TS7 migration
    const pbv = new PublishButtonView({model, el: $el})
    pbv.render()

    pbv.on('publish', () => {
      $('#speed-grader-link-container').removeClass('hidden')
    })
    pbv.on('unpublish', () => {
      $('#speed-grader-link-container').addClass('hidden')
    })
  }

  // Add module sequence footer
  promiseToGetModuleSequenceFooter.then(() => {
    // @ts-expect-error
    $('#sequence_footer').moduleSequenceFooter({
      courseID: ENV.COURSE_ID,
      assetType: 'Assignment',
      assetID: ENV.ASSIGNMENT_ID,
      onFetchSuccess: () => {
        $('.module-sequence-footer-right').prepend($('#mark-as-done-container'))
        $('#mark-as-done-container').css({'margin-right': '4px'})
      },
      location: window.location,
    })
  })

  return vddTooltip()
})

function renderItemAssignToTray(
  open: boolean,
  returnFocusTo: JQuery | null,
  itemProps: Record<string, string | number | undefined>,
) {
  createOrUpdateRoot(
    'assign-to-mount-point',
    // @ts-expect-error - itemProps are dynamically built from DOM data attributes
    <ItemAssignToManager
      open={open}
      onClose={() => {
        unmountRoot('assign-to-mount-point')
      }}
      onDismiss={() => {
        renderItemAssignToTray(false, returnFocusTo, itemProps)
        returnFocusTo?.focus()
      }}
      itemType="assignment"
      iconType="assignment"
      locale={ENV.LOCALE || 'en'}
      timezone={ENV.TIMEZONE || 'UTC'}
      {...itemProps}
    />,
  )
}

$('.assign-to-link').on('click keyclick', function (event) {
  event.preventDefault()
  const returnFocusTo = $(event.target).closest('ul').prev('.al-trigger')

  // Get data from the inner span with translate="no"
  const $button = $(event.target).closest('.assign-to-link')
  const $dataSpan = $button.find('.assign-to-link-resources')

  const courseId = $dataSpan.attr('data-assignment-context-id')
  const itemName = $dataSpan.attr('data-assignment-name')
  const itemContentId = $dataSpan.attr('data-assignment-id')
  const pointsString = $dataSpan.attr('data-assignment-points-possible')
  const pointsPossible = pointsString ? parseFloat(pointsString) : undefined
  renderItemAssignToTray(true, returnFocusTo, {
    courseId,
    itemName,
    itemContentId,
    pointsPossible,
  })
})

$(() =>
  $('#content').on('click', '#mark-as-done-checkbox', function () {
    return MarkAsDone.toggle(this)
  }),
)

function openCopyTo(event: JQuery.ClickEvent | null, open = true) {
  if (event) event.preventDefault()

  createOrUpdateRoot(
    'direct-share-mount-point',
    <DirectShareCourseTray
      open={open}
      sourceCourseId={ENV.COURSE_ID}
      contentSelection={{assignments: [ENV.ASSIGNMENT_ID]}}
      onDismiss={() => {
        unmountRoot('direct-share-mount-point')
        openCopyTo(null, false)
        $('.al-trigger').focus()
      }}
    />,
  )
}

$(() => {
  $('.direct-share-copy-to-menu-item').click(openCopyTo)
})

// -- This is all for the _grade_assignment sidebar partial
$(() => {
  // @ts-expect-error
  if (ENV.speed_grader_url) {
    // @ts-expect-error
    if (ENV.SETTINGS.filter_speed_grader_by_student_group) {
      renderStudentGroupFilter()
    }

    renderSpeedGraderLink()
  }
})

$(() => {
  const $mountPoint = document.getElementById('enhanced-rubric-assignment-edit-mount-point')

  if ($mountPoint) {
    const envRubric = ENV.assigned_rubric
    const envRubricAssociation = ENV.rubric_association
    const assignmentRubric = envRubric
      ? {
          ...mapRubricUnderscoredKeysToCamelCase(envRubric),
          association_count: envRubric.association_count,
        }
      : undefined
    const assignmentRubricAssociation = envRubricAssociation
      ? // @ts-expect-error
        mapRubricAssociationUnderscoredKeysToCamelCase(ENV.rubric_association)
      : undefined

    createOrUpdateRoot(
      'enhanced-rubric-assignment-edit-mount-point',
      <RubricAssignmentContainer
        assignmentId={String(ENV.ASSIGNMENT_ID)}
        assignmentRubric={assignmentRubric}
        assignmentPointsPossible={ENV.ASSIGNMENT_POINTS}
        assignmentRubricAssociation={assignmentRubricAssociation}
        canManageRubrics={ENV.PERMISSIONS?.manage_rubrics ?? false}
        courseId={String(ENV.COURSE_ID)}
        currentUserId={ENV.current_user_id!}
        // @ts-expect-error
        rubricSelfAssessmentFFEnabled={ENV.rubric_self_assessment_ff_enabled}
      />,
    )
  }

  createOrUpdateRoot(
    'enhanced-rubric-self-assessment-edit',
    <RubricSelfAssessmentSettingsWrapper assignmentId={String(ENV.ASSIGNMENT_ID)} />,
  )
})

$(() => {
  $('.upload_submissions_link').click(event => {
    event.preventDefault()
    $('#re_upload_submissions_form').slideToggle()
  })

  $('.download_submissions_link').click(function (event) {
    event.preventDefault()
    // @ts-expect-error
    INST.downloadSubmissions($(this).attr('href'))
    $('.upload_submissions_link').slideDown()
  })

  // @ts-expect-error
  setupSubmitHandler(ENV.USER_ASSET_STRING)
})

ready(() => {
  $('#accessibility_warning').on('focus', function () {
    $('#accessibility_warning').removeClass('screenreader-only')
  })

  $('#accessibility_warning').on('blur', function () {
    $('#accessibility_warning').addClass('screenreader-only')
  })
})
