/*
 * Copyright (C) 2024 - present Instructure, Inc.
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
import CreateEditAssignmentModal from '@canvas/assignments/react/CreateEditAssignmentModal'
import Assignment from '@canvas/assignments/backbone/models/Assignment'
import {encodeQueryString} from '@instructure/query-string-encoding'
import axios from '@canvas/axios'
import {useScope as createI18nScope} from '@canvas/i18n'
import {showFlashAlert} from '@canvas/alerts'

const I18n = createI18nScope('CreateEditAssignmentModalAdapter')

const CreateAssignmentViewAdapter = ({assignment, assignmentGroup, closeHandler}) => {

  // Different Assignment Types
  const ONLINE_QUIZ = 'online_quiz'

  const moreOptionsHandler = (data, isNewAssignment = false) => {
    const assignmentModel = assignment || generateNewAssignment(assignmentGroup)

    const mappedData = {
      name: data.name,
      due_at: data.dueAt,
      points_possible: data.points,
    }

    // Redirect to appropriate "edit" page
    if (data.type === ONLINE_QUIZ) {
      isNewAssignment ? launchQuizNew(mappedData) : launchQuizEdit(assignmentModel, mappedData)
    } else launchAssignmentEdit(assignmentModel, assignmentGroup, mappedData, isNewAssignment)
  }

  const saveHandler = async (data, isNewAssignment = false) => {
    const assignmentModel = assignment || generateNewAssignment(assignmentGroup)

    let mappedData = {
      name: data.name,
      due_at: data.dueAt !== '' ? data.dueAt : null,
      points_possible: data.points,
    }

    if (data.publish) {
      mappedData = {
        published: true,
        ...mappedData,
      }
    }

    // If this is a new assignment, we need to add the appropriate submission type
    if (isNewAssignment) {
      mappedData.submission_types = getSubmissionType(data)
    }

    // Save the assignment model (Should fire backend call)
    try {
      const saveOpts = {wait: true}
      await assignmentModel.save(mappedData, saveOpts)
      if (ENV.PERMISSIONS.by_assignment_id) {
        ENV.PERMISSIONS.by_assignment_id[assignmentModel.get('id')] = {
          update: ENV.PERMISSIONS.manage_assignments_edit,
          delete: ENV.PERMISSIONS.manage_assignments_delete,
          manage_assign_to:
            assignmentModel.get('permissions')?.manage_assign_to ??
            ENV.PERMISSIONS.manage_assignments_edit,
        }
      }
      assignmentGroup?.get('assignments').add(assignmentModel)
    } catch (_e) {
      showFlashAlert({
        message: I18n.t('Unable to save assignment'),
        type: 'error',
      })
    }
  }

  const adaptAssignment = () => ({
    type: assignment.assignmentType(),
    submissionTypes: assignment.submissionTypes(),
    name: assignment.name(),
    dueAt: assignment.dueAt(),
    lockAt: assignment.lockAt(),
    unlockAt: assignment.unlockAt(),
    allDates: assignment.allDates(),
    points: assignment.pointsPossible(),
    isPublished: assignment.published(),
    multipleDueDates: assignment.multipleDueDates(),
    differentiatedAssignment: assignment.nonBaseDates(),
    frozenFields: getFrozenFields(assignment),
  })

  return (
    <>
      <CreateEditAssignmentModal
        assignment={assignment ? adaptAssignment(assignment) : undefined}
        onCloseHandler={closeHandler}
        onSaveHandler={saveHandler}
        onMoreOptionsHandler={moreOptionsHandler}
        timezone={ENV.TIMEZONE}
        validDueAtRange={ENV.VALID_DATE_RANGE}
        defaultDueTime={ENV.DEFAULT_DUE_TIME}
        courseHasGradingPeriods={!!ENV.HAS_GRADING_PERIODS}
        activeGradingPeriods={ENV.active_grading_periods}
      />
    </>
  )
}

// helper methods
const newAssignmentUrl = () => {
  return ENV.URLS.new_assignment_url
}

const newQuizUrl = () => {
  return ENV.URLS.new_quiz_url
}

const courseUrl = () => {
  return ENV.current_context.url
}

const redirectTo = url => {
  window.location.href = url
}

const launchQuizNew = async data => {
  const response = await axios.post(newQuizUrl(), data)
  redirectTo(response.data.url)
}

const launchQuizEdit = (assignment, data) => {
  const url = assignment.htmlEditUrl()
  redirectTo(url + '?' + encodeQueryString(data))
}

const generateNewAssignment = assignmentGroup => {
  const assignment = new Assignment()
  if (assignmentGroup) {
    assignment.assignmentGroupId(assignmentGroup.id)
  }
  return assignment
}

const launchAssignmentEdit = (assignment, assignmentGroup, data, isNewAssignment) => {
  let url

  if (assignmentGroup) {
    data.assignment_group_id = assignmentGroup.id
  }

  if (isNewAssignment) {
    url = newAssignmentUrl()
  } else {
    url = assignment.htmlEditUrl()
  }
  redirectTo(url + '?' + encodeQueryString(data))
}

const getSubmissionType = formData => {
  if (['online_quiz', 'not_graded'].includes(formData.type)) {
    return [formData.type]
  } else {
    return ['online_text_entry']
  }
}

const addFrozenField = (frozenFields, field) => {
  if (!frozenFields.includes(field)) {
    frozenFields.push(field)
  }
}

const getFrozenFields = assignment => {
  const assignmentJSON = assignment.toView()
  const fields = []

  // Assignment name
  if (assignmentJSON.frozenAttributes.includes('title')) {
    addFrozenField(fields, 'name')
  }

  // Due Date
  if (assignmentJSON.nonBaseDates || assignmentJSON.isOnlyVisibleToOverrides) {
    addFrozenField(fields, 'due_at')
  }

  // Points
  if (assignmentJSON.frozenAttributes.includes('points_possible')) {
    addFrozenField(fields, 'points')
  }

  return fields
}

export default CreateAssignmentViewAdapter
