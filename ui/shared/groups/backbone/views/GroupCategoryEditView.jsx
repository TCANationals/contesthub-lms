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

import React from 'react'
import {legacyRender} from '@canvas/react'
import numberHelper from '@canvas/i18n/numberHelper'
import {extend} from '@canvas/backbone/utils'
import {extend as lodashExtend} from 'es-toolkit/compat'
import {useScope as createI18nScope} from '@canvas/i18n'
import DialogFormView from '@canvas/forms/backbone/views/DialogFormView'
import wrapperTemplate from '@canvas/forms/jst/EmptyDialogFormWrapper.handlebars'
import template from '../../jst/groupCategoryEdit.handlebars'
import GroupLimitInput from '../../react/GroupLimitInput'
import GroupSetNameInput from '../../react/GroupSetNameInput'

const I18n = createI18nScope('groups')

extend(GroupCategoryEditView, DialogFormView)

function GroupCategoryEditView() {
  this.shouldShowEmptyNameError = false
  return GroupCategoryEditView.__super__.constructor.apply(this, arguments)
}

GroupCategoryEditView.prototype.template = template

GroupCategoryEditView.prototype.wrapperTemplate = wrapperTemplate

GroupCategoryEditView.prototype.className = 'form-dialog group-category-edit'

GroupCategoryEditView.prototype.defaults = {
  width: 500,
  height: 330,
  title: I18n.t('edit_group_set', 'Edit Group Set'),
  fixDialogButtons: false,
}

GroupCategoryEditView.prototype.events = lodashExtend({}, DialogFormView.prototype.events, {
  'click .dialog_closer': 'close',
})

GroupCategoryEditView.prototype.afterRender = function () {
  const groupSetNameInputContainer = document.getElementById(
    `group_set_${this.model.id}_name_input_container`,
  )
  if (groupSetNameInputContainer) {
    const getShouldShowEmptyNameError = () => this.shouldShowEmptyNameError
    const setShouldShowEmptyNameError = shouldShow => {
      this.shouldShowEmptyNameError = shouldShow
    }
    legacyRender(
      <GroupSetNameInput
        id={this.model.id}
        initialValue={groupSetNameInputContainer.dataset.value}
        getShouldShowEmptyNameError={getShouldShowEmptyNameError}
        setShouldShowEmptyNameError={setShouldShowEmptyNameError}
      />,
      groupSetNameInputContainer,
    )
  }
  const groupLimitContainer = document.getElementById(
    `group_limit_input_container_${this.model.id}`,
  )
  if (groupLimitContainer) {
    legacyRender(
      <GroupLimitInput id={this.model.id} initialValue={groupLimitContainer.dataset.value} />,
      groupLimitContainer,
    )
  }
}

GroupCategoryEditView.prototype.openAgain = function () {
  GroupCategoryEditView.__super__.openAgain.apply(this, arguments)
  // reset the form contents
  return this.render()
}

GroupCategoryEditView.prototype.validateFormData = function (data, _errors) {
  const errors = {}
  if (!data.name) {
    this.shouldShowEmptyNameError = true
    errors.name = [
      {
        message: I18n.t('group_set_name_required', 'Name is required'),
      },
    ]
  } else {
    if (data.name.length > 255) {
      errors.name = [
        {
          message: I18n.t('group_set_name_length', 'Name must be 255 characters or less'),
        },
      ]
    }
  }

  if (data.group_limit != null && data.group_limit !== '') {
    const groupLimitValue = Number(data.group_limit)
    if (Number.isNaN(groupLimitValue) || !Number.isInteger(groupLimitValue)) {
      errors.group_limit = [
        {
          message: I18n.t('group_limit_number', 'Value must be a whole number'),
        },
      ]
    } else if (numberHelper.parse(groupLimitValue) < 2) {
      errors.group_limit = [
        {
          message: I18n.t('group_limit_min', 'Value must be greater than or equal to 2'),
        },
      ]
    }
  }

  return errors
}

GroupCategoryEditView.prototype.showErrors = function (errors) {
  if (errors.name) {
    document.getElementById(`category_${this.model.id}_name`)?.focus()
  }
}

GroupCategoryEditView.prototype.toJSON = function () {
  return this.model.present()
}

export default GroupCategoryEditView
