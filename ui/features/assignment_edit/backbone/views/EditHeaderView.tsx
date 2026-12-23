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
import {render} from '@canvas/react'
import {Pill} from '@instructure/ui-pill'
import {IconPublishSolid, IconUnpublishedLine} from '@instructure/ui-icons'
import {extend} from '@canvas/backbone/utils'
import {useScope as createI18nScope} from '@canvas/i18n'
import {assignLocation} from '@canvas/util/globalUtils'
import Backbone from '@canvas/backbone'
import $ from 'jquery'
import template from '../../jst/EditHeaderView.handlebars'
import '@canvas/jquery/jquery.disableWhileLoading'
import {shimGetterShorthand} from '@canvas/util/legacyCoffeesScriptHelpers'

const I18n = createI18nScope('assignmentsEditHeaderView')

// @ts-expect-error
extend(EditHeaderView, Backbone.View)

function EditHeaderView() {
  // @ts-expect-error
  this.onDelete = this.onDelete.bind(this)
  // @ts-expect-error
  return EditHeaderView.__super__.constructor.apply(this, arguments)
}

// @ts-expect-error
EditHeaderView.optionProperty('userIsAdmin')

EditHeaderView.prototype.template = template

EditHeaderView.prototype.events = {
  'click .delete_assignment_link': 'onDelete',
}

// same getter pattern as used in AssignmentListItemView
EditHeaderView.prototype.messages = shimGetterShorthand(
  {},
  {
    confirm() {
      return I18n.t('Are you sure you want to delete this assignment?')
    },
  },
)

EditHeaderView.prototype.afterRender = function () {
  // EVAL-3711 Remove ICE feature flag
  if (ENV.FEATURES?.instui_nav) {
    render(
      <Pill
        renderIcon={this.model.published() ? <IconPublishSolid /> : <IconUnpublishedLine />}
        color={this.model.published() ? 'success' : 'primary'}
      >
        {this.model.published() ? 'Published' : 'Not Published'}
      </Pill>,
      this.$el.find('.published-assignment-container')[0],
      {sync: true},
    )
  }
}

EditHeaderView.prototype.canDelete = function () {
  return this.userIsAdmin || this.model.canDelete()
}

// @ts-expect-error
EditHeaderView.prototype.onDelete = function (e) {
  e.preventDefault()
  if (this.canDelete()) {
    if (window.confirm(this.messages.confirm)) {
      return this.delete()
    } else {
      // @ts-expect-error
      return window.$('a:first[role="button"].al-trigger.btn').focus()
    }
  }
}

EditHeaderView.prototype.delete = function () {
  let destroyDfd
  // @ts-expect-error
  const disablingDfd = new $.Deferred()
  if ((destroyDfd = this.model.destroy())) {
    destroyDfd.then(this.onDeleteSuccess.bind(this))
    destroyDfd.fail(function () {
      return disablingDfd.reject()
    })
    return $('#content').disableWhileLoading(disablingDfd)
  } else {
    return this.onDeleteSuccess()
  }
}

EditHeaderView.prototype.onDeleteSuccess = function () {
  // @ts-expect-error
  return assignLocation(ENV.ASSIGNMENT_INDEX_URL)
}

EditHeaderView.prototype.renderHeaderTitle = function () {
  return this.model.name() ? I18n.t('Edit Assignment') : I18n.t('Create New Assignment')
}

EditHeaderView.prototype.toJSON = function () {
  const json = this.model.toView()
  json.canDelete = this.canDelete()
  json.renderHeaderTitle = this.renderHeaderTitle()
  json.courseId = ENV.COURSE_ID
  // EVAL-3711 Remove ICE feature flag
  json.instui_nav = ENV.FEATURES.instui_nav
  // @ts-expect-error
  json.showSpeedGraderLink = ENV.SHOW_SPEED_GRADER_LINK
  return json
}

export default EditHeaderView
