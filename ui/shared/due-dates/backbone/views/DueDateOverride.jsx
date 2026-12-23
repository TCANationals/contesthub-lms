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

import {extend} from '@canvas/backbone/utils'
import $ from 'jquery'
import Backbone from '@canvas/backbone'
import React from 'react'
import {legacyRender} from '@canvas/react'
import DueDateOverride from '@canvas/assignments/jst/DueDateOverride.handlebars'
import AssignmentOverride from '@canvas/assignments/backbone/models/AssignmentOverride'
import DateValidator from '@canvas/grading/DateValidator'
import ValidatedMixin from '@canvas/forms/backbone/views/ValidatedMixin'
import {useScope as createI18nScope} from '@canvas/i18n'
import StudentGroupStore from '../../react/StudentGroupStore'
import AssignToContent from '../../react/AssignToContent'
import GradingPeriodsAPI from '@canvas/grading/jquery/gradingPeriodsApi'
import '@canvas/jquery/jquery.instructure_forms'
import sanitizeData from '../../../forms/sanitizeData'
import {combinedDates} from '../../util/differentiatedModulesUtil'

const I18n = createI18nScope('DueDateOverrideView')

const indexOf = [].indexOf
const hasProp = {}.hasOwnProperty

extend(DueDateOverrideView, Backbone.View)

function DueDateOverrideView() {
  this.getAllDates = this.getAllDates.bind(this)
  this.getOverrides = this.getOverrides.bind(this)
  this.sectionsWithoutOverrides = this.sectionsWithoutOverrides.bind(this)
  this.overridesContainDefault = this.overridesContainDefault.bind(this)
  this.setOnlyVisibleToOverrides = this.setOnlyVisibleToOverrides.bind(this)
  this.containsSectionsWithoutOverrides = this.containsSectionsWithoutOverrides.bind(this)
  this.containsDiffTagOverrides = this.containsDiffTagOverrides.bind(this)
  this.getDefaultDueDate = this.getDefaultDueDate.bind(this)
  this.setNewOverridesCollection = this.setNewOverridesCollection.bind(this)
  this.resetOverrides = this.resetOverrides.bind(this)
  this.showError = this.showError.bind(this)
  this.validateGroupOverrides = this.validateGroupOverrides.bind(this)
  this.validateTokenInput = this.validateTokenInput.bind(this)
  this.validateDatetimes = this.validateDatetimes.bind(this)
  this.clearExistingDueDateErrors = this.clearExistingDueDateErrors.bind(this)
  this.validateBeforeSave = this.validateBeforeSave.bind(this)
  return DueDateOverrideView.__super__.constructor.apply(this, arguments)
}

DueDateOverrideView.mixin(ValidatedMixin)

DueDateOverrideView.prototype.template = DueDateOverride

// =================
//   ui interaction
// =================
DueDateOverrideView.prototype.render = function () {
  const div = this.$el[0]
  if (!div) {
    return
  }

  const type = this.model.assignment.objectType().toLowerCase()
  if ((type === 'assignment' || type === 'quiz') && !this.commonDates) {
    this.commonDates = AssignmentOverride.defaultDueDate(
      this.model.assignment.pick('due_at', 'unlock_at', 'lock_at'),
    )
  }
  const assignToSection = React.createElement(AssignToContent, {
    onSync: this.setNewOverridesCollection,
    commonDates: this.commonDates?.attributes,
    onCommonDatesChange: ({due_at, unlock_at, lock_at}) => {
      this.commonDates.set({due_at, unlock_at, lock_at})
    },
    defaultSectionId: this.model.defaultDueDateSectionId,
    overrides: this.model.overrides.models.map(model => model.toJSON().assignment_override),
    setOverrides: this.resetOverrides,
    assignmentId: this.model.assignment.get('id'),
    getAssignmentName: () => {
      const element =
        document.getElementById('assignment_name') ?? document.getElementById('quiz_title')
      return (
        element?.value ?? this.model.assignment.get('name') ?? this.model.assignment.get('title')
      )
    },
    isOnlyVisibleToOverrides: this.model.assignment.isOnlyVisibleToOverrides(),
    getPointsPossible: () => {
      const elementValue =
        document.querySelector('#assignment_points_possible')?.value ??
        document.querySelector('#quiz_display_points_possible > .points_possible')?.innerHTML
      return elementValue ?? this.model.assignment.get('points_possible')
    },
    getGroupCategoryId: () => {
      const groupCategory = document.getElementById('assignment_group_category_id')
      if (groupCategory?.value === undefined) {
        return ENV.ASSIGNMENT?.group_category_id
      } else if (document.getElementById('has_group_category')?.checked) {
        if (groupCategory.value === 'blank') {
          return null
        }
        return groupCategory.value
      }
      return null
    },
    // eslint-disable-next-line no-dupe-keys
    isOnlyVisibleToOverrides: this.model.assignment.isOnlyVisibleToOverrides(),
    type,
    importantDates: this.model.assignment.get('important_dates'),
    onTrayOpen: () => {
      const isGroupAssignment = document.getElementById('has_group_category')?.checked
      if (!isGroupAssignment) {
        this.trigger('tray:open')
        return true
      }

      const data = sanitizeData(this.$el.prevObject.toJSON())
      const errors = this.options.groupCategorySelector.validateBeforeSave(data, {})
      const selectors = this.options.groupCategorySelector.fieldSelectors
      if (Object.keys(errors).length > 0) {
        Object.keys(errors).forEach(errorKey => {
          // show the first message associated to the input
          this.showError($(selectors[errorKey]), errors[errorKey][0]?.message)
        })
        // block the tray opening
        return false
      }
      this.trigger('tray:open')
      return true
    },
    onTrayClose: () => this.trigger('tray:close'),
  })

  return legacyRender(assignToSection, div)
}

DueDateOverrideView.prototype.gradingPeriods = GradingPeriodsAPI.deserializePeriods(
  ENV.active_grading_periods,
)

DueDateOverrideView.prototype.hasGradingPeriods = !!ENV.HAS_GRADING_PERIODS

DueDateOverrideView.prototype.validateBeforeSave = function (data, errors) {
  if (!data) {
    return errors
  }
  data = {
    ...data,
    assignment_overrides: data.assignment_overrides.map(o => ({...o, rowKey: combinedDates(o)})),
  }
  errors = this.validateDatetimes(data, errors)
  errors = this.validateTokenInput(data, errors)
  errors = this.validateGroupOverrides(data, errors)
  const sectionViewRef = document.getElementById(
    'manage-assign-to-container',
  )?.reactComponentInstance
  const formIsValid = sectionViewRef?.allCardsValidCustom()

  if (!formIsValid) {
    const invalidInput = sectionViewRef?.focusErrors()
    if (invalidInput) {
      errors.invalid_card = {$input: null, showError: this.showError}
    } else {
      delete errors.invalid_card
    }
  }
  return errors
}

DueDateOverrideView.prototype.clearExistingDueDateErrors = function () {
  const ref = ['due_at', 'unlock_at', 'lock_at']
  const results = []
  for (let i = 0, len = ref.length; i < len; i++) {
    const element = ref[i]
    const $dateInput = $('[data-date-type="' + element + '"]')
    results.push($dateInput.removeAttr('data-error-type'))
  }
  return results
}

DueDateOverrideView.prototype.validateDatetimes = function (data, errors) {
  // Need to clear these out each pass in order to ensure proper
  // focus handling for accessibility
  let $dateInput, element, i, len, msg, override, rowErrors
  this.clearExistingDueDateErrors(data)
  const checkedRows = []
  const dateValidator = new DateValidator({
    date_range: {...ENV.VALID_DATE_RANGE},
    hasGradingPeriods: this.hasGradingPeriods,
    gradingPeriods: this.gradingPeriods,
    userIsAdmin: ENV.current_user_is_admin,
  })
  // Don't validate duplicates
  const ref = data.assignment_overrides
  for (i = 0, len = ref.length; i < len; i++) {
    override = ref[i]
    if ((checkedRows || []).includes(override.rowKey)) {
      continue
    }
    rowErrors = dateValidator.validateDatetimes(override)

    Object.keys(rowErrors).forEach(function (key) {
      return (rowErrors[key] = {
        message: rowErrors[key],
      })
    })
    errors = Object.assign(errors, rowErrors)
    for (element in rowErrors) {
      if (!hasProp.call(rowErrors, element)) continue
      msg = rowErrors[element]
      $dateInput = $('[data-date-type="' + element + '"][data-row-key="' + override.rowKey + '"]')
      $dateInput.attr('data-error-type', element)
      msg = Object.assign(msg, {
        element: $dateInput,
        showError: this.showError,
      })
    }
    checkedRows.push(override.rowKey)
  }
  return errors
}

DueDateOverrideView.prototype.validateTokenInput = function (data, errors) {
  let $inputWrapper, $nameInput, i, identifier, len, row, rowKey
  const validRowKeys = (data.assignment_overrides || []).map(function (e) {
    return e.rowKey
  })
  const blankOverrideMsg = I18n.t('You must have a student or section selected')
  const ref = $('.Container__DueDateRow-item')
  for (i = 0, len = ref.length; i < len; i++) {
    row = ref[i]
    rowKey = '' + $(row).attr('data-row-key')
    identifier = 'tokenInputFor' + rowKey
    $inputWrapper = $('[data-row-identifier="' + identifier + '"]')[0]
    $nameInput = $($inputWrapper).find('input')
    $nameInput.removeAttr('data-error-type')
    if ((validRowKeys || []).includes(rowKey)) {
      continue
    }
    errors = Object.assign(errors, {
      blankOverrides: {
        message: blankOverrideMsg,
        element: $nameInput,
        showError: this.showError,
      },
    })
    $nameInput.attr('data-error-type', 'blankOverrides')
  }
  return errors
}

DueDateOverrideView.prototype.validateGroupOverrides = function (data, errors) {
  // if the StudentGroupStore hasn't gotten all of the group data
  // then skip the front end validation as it might result
  // in an annoying false positive
  // note: the backend will still catch this issue
  let $nameInput, i, identifier, len, row, rowKey
  if (!StudentGroupStore.fetchComplete()) {
    return errors
  }
  const validGroups = StudentGroupStore.groupsFilteredForSelectedSet()
  const validGroupIds = (validGroups || []).map(function (e) {
    return e.id
  })
  const groupOverrides = data.assignment_overrides.filter(function (ao) {
    return !!ao.group_id
  })
  const invalidGroupOverrides = groupOverrides.filter(function (ao) {
    const ref = ao.group_id
    return indexOf.call(validGroupIds, ref) < 0
  })
  const invalidGroupOverrideRowKeys = (invalidGroupOverrides || []).map(function (e) {
    return e.rowKey
  })
  const invalidGroupOverrideMessage = I18n.t(
    "You cannot assign to a group outside of the assignment's group set",
  )
  const ref = $('.Container__DueDateRow-item')
  for (i = 0, len = ref.length; i < len; i++) {
    row = ref[i]
    rowKey = '' + $(row).attr('data-row-key')
    if (!(invalidGroupOverrideRowKeys || []).includes(rowKey)) {
      continue
    }
    identifier = 'tokenInputFor' + rowKey
    $nameInput = $('[data-row-identifier="' + identifier + '"]').find('input')
    errors = Object.assign(errors, {
      invalidGroupOverride: {
        message: invalidGroupOverrideMessage,
        element: $nameInput,
        showError: this.showError,
      },
    })
  }
  return errors
}

DueDateOverrideView.prototype.showError = function (element, message) {
  // some forms will already handle this on their own, this exists
  // as a fallback for forms that do not
  if (!element || element.length === 0) {
    return
  }
  return element.errorBox(message).css('z-index', '20').attr('role', 'alert')
}

// ==============================
//     syncing with react data
// ==============================

DueDateOverrideView.prototype.setNewOverridesCollection = function (newOverrides, importantDates) {
  this.resetOverrides(newOverrides)
  this.model.assignment.importantDates(importantDates)
}

DueDateOverrideView.prototype.resetOverrides = function (overrides) {
  if (overrides !== undefined) {
    this.model.overrides.reset(overrides)
    const onlyVisibleToOverrides = !this.model.overrides.containsDefaultDueDate()
    this.model.assignment.isOnlyVisibleToOverrides(onlyVisibleToOverrides)
  }
}

// =================
//    model info
// =================
DueDateOverrideView.prototype.getDefaultDueDate = function () {
  return this.commonDates ?? this.model.getDefaultDueDate()
}

DueDateOverrideView.prototype.containsSectionsWithoutOverrides = function () {
  return this.model.containsSectionsWithoutOverrides()
}

DueDateOverrideView.prototype.containsDiffTagOverrides = function () {
  return this.getOverrides().some(
    override => override.non_collaborative === true && override.group_id !== undefined,
  )
}

DueDateOverrideView.prototype.overridesContainDefault = function () {
  return this.model.overridesContainDefault()
}

DueDateOverrideView.prototype.setOnlyVisibleToOverrides = function () {
  return !(this.model.overridesContainDefault() || this.model.onlyContainsModuleOverrides())
}

DueDateOverrideView.prototype.sectionsWithoutOverrides = function () {
  return this.model.sectionsWithoutOverrides()
}

DueDateOverrideView.prototype.getOverrides = function () {
  const overrides = this.model.overrides.toJSON()
  if (this.commonDates) {
    for (const override of overrides) {
      delete override.due_at
      delete override.unlock_at
      delete override.lock_at
      delete override.due_at_overridden
      delete override.unlock_at_overridden
      delete override.lock_at_overridden
      delete override.all_day
      delete override.all_day_date
    }
  }
  return overrides
}

DueDateOverrideView.prototype.getAllDates = function () {
  return this.commonDates ? [this.commonDates.attributes] : this.model.overrides.datesJSON()
}

export default DueDateOverrideView
