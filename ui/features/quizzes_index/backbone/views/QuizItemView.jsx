//
// Copyright (C) 2013 - present Instructure, Inc.
//
// This file is part of Canvas.
//
// Canvas is free software: you can redistribute it and/or modify it under
// the terms of the GNU Affero General Public License as published by the Free
// Software Foundation, version 3 of the License.
//
// Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
// WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
// A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
// details.
//
// You should have received a copy of the GNU Affero General Public License along
// with this program. If not, see <http://www.gnu.org/licenses/>.

import {useScope as createI18nScope} from '@canvas/i18n'

import DateAvailable from '@canvas/assignments/react/DateAvailable'
import DateDue from '@canvas/assignments/react/DateDue'
import Backbone from '@canvas/backbone'
import PublishIconView from '@canvas/publish-icon-view'
import $ from 'jquery'
import {extend} from 'es-toolkit/compat'
import template from '../../jst/QuizItemView.handlebars'
import '@canvas/jquery/jquery.disableWhileLoading'
import ItemAssignToManager from '@canvas/context-modules/differentiated-modules/react/Item/ItemAssignToManager'
import DirectShareCourseTray from '@canvas/direct-sharing/react/components/DirectShareCourseTray'
import Quiz from '@canvas/quizzes/backbone/models/Quiz'
import {assignLocation} from '@canvas/util/globalUtils'
import React from 'react'
import ReactDOM from 'react-dom'
import {render, rerender} from '@canvas/react'

const I18n = createI18nScope('quizzes.index')

export default class ItemView extends Backbone.View {
  static initClass() {
    this.prototype.template = template

    this.prototype.tagName = 'li'
    this.prototype.className = 'quiz'

    this.child('publishIconView', '[data-view=publish-icon]')

    this.prototype.events = {
      click: 'clickRow',
      'click .delete-item': 'onDelete',
      'click .quiz-copy-to': 'copyQuizTo',
      'click .duplicate_assignment': 'onDuplicate',
      'click .duplicate-failed-retry': 'onDuplicateFailedRetry',
      'click .duplicate-failed-cancel': 'onDuplicateOrImportFailedCancel',
      'click .import-failed-cancel': 'onDuplicateOrImportFailedCancel',
      'click .assign-to-link': 'onAssign',
    }

    this.prototype.messages = {
      confirm: I18n.t('confirms.delete_quiz', 'Are you sure you want to delete this quiz?'),
      multipleDates: I18n.t('multiple_due_dates', 'Multiple Dates'),
      deleteSuccessful: I18n.t('flash.removed', 'Quiz successfully deleted.'),
      deleteFail: I18n.t('flash.fail', 'Quiz deletion failed.'),
    }

    this.prototype.els = {
      '.al-trigger': '$settingsButton',
    }
  }

  initialize(_options) {
    this.initializeChildViews()
    this.observeModel()
    this.model.pollUntilFinishedLoading(3000)
    return super.initialize(...arguments)
  }

  initializeChildViews() {
    this.publishIconView = false

    if (this.canManage()) {
      this.publishIconView = new PublishIconView({
        model: this.model,
        title: this.model.get('title'),
      })
    }
  }

  cleanupDateDueColumn() {
    if (this._dateDueRoot) {
      this._dateDueRoot.unmount()
      this._dateDueRoot = null
    }
  }

  renderDateDueColumn() {
    const mountPoint = this.$el.find('[data-view=date-due]')[0]

    if (!mountPoint) return

    const model = this.model.get('assignment') || this.model
    const data = this.model.toView()

    const component = (
      <DateDue
        multipleDueDates={data.multipleDueDates}
        allDates={model.allDates()}
        singleSectionDueDate={data.singleSectionDueDate}
        linkHref={model.htmlUrl()}
      />
    )
    if (this._dateDueRoot) {
      rerender(this._dateDueRoot, component)
    } else {
      this._dateDueRoot = render(component, mountPoint)
    }
  }

  cleanupDateAvailableColumn() {
    if (this._dateAvailableRoot) {
      this._dateAvailableRoot.unmount()
      this._dateAvailableRoot = null
    }
  }

  renderDateAvailableColumn() {
    const mountPoint = this.$el.find('[data-view=date-available]')[0]

    if (!mountPoint) return

    const group = this.model.defaultDates()
    const data = this.model.toView()
    const component = (
      <DateAvailable
        multipleDueDates={data.multipleDueDates}
        allDates={this.model.allDates()}
        defaultDates={group.toJSON()}
        linkHref={this.model.htmlUrl()}
      />
    )

    if (this._dateAvailableRoot) {
      rerender(this._dateAvailableRoot, component)
    } else {
      this._dateAvailableRoot = render(component, mountPoint)
    }
  }

  afterRender() {
    this.cleanupDateAvailableColumn()
    this.cleanupDateDueColumn()
    this.renderDateDueColumn()
    this.renderDateAvailableColumn()
    return this.$el.toggleClass('quiz-loading-overrides', !!this.model.get('loadingOverrides'))
  }

  remove() {
    this.cleanupDateDueColumn()
    this.cleanupDateAvailableColumn()
    return super.remove()
  }

  // make clicks follow through to url for entire row
  clickRow(e) {
    const target = $(e.target)
    if (target.parents('.ig-admin').length > 0 || target.hasClass('ig-title')) return

    const row = target.parents('li')
    const title = row.find('.ig-title')
    if (title.length > 0) return this.redirectTo(title.attr('href'))
  }

  redirectTo(path) {
    assignLocation(path)
    return path
  }

  renderItemAssignToTray(open, returnFocusTo, itemProps) {
    ReactDOM.render(
      <ItemAssignToManager
        open={open}
        onClose={() => {
          ReactDOM.unmountComponentAtNode(document.getElementById('assign-to-mount-point'))
        }}
        onDismiss={() => {
          this.renderItemAssignToTray(false, returnFocusTo, itemProps)
          returnFocusTo.focus()
        }}
        itemType="quiz"
        locale={ENV.LOCALE || 'en'}
        timezone={ENV.TIMEZONE || 'UTC'}
        {...itemProps}
      />,
      document.getElementById('assign-to-mount-point'),
    )
  }

  onAssign(e) {
    e.preventDefault()
    const returnFocusTo = $(e.target).closest('ul').prev('.al-trigger')

    // Get data from the inner span with translate="no"
    const $link = $(e.target).closest('.assign-to-link')
    const $dataSpan = $link.find('.assign-to-link-resources')

    const courseId = $dataSpan.attr('data-quiz-context-id')
    const itemName = $dataSpan.attr('data-quiz-name')
    const itemContentId = $dataSpan.attr('data-quiz-id')
    const pointsPossible = this.model.get('points_possible')
    this.renderItemAssignToTray(true, returnFocusTo, {
      courseId,
      itemName,
      itemContentId,
      pointsPossible,
      iconType: 'quiz',
    })
  }

  canDelete() {
    return this.model.get('permissions')?.delete
  }

  onDelete(e) {
    e.preventDefault()
    if (this.canDelete()) {
      if (window.confirm(this.messages.confirm)) return this.delete()
    }
  }

  // delete quiz item
  delete(opts) {
    this.$el.hide()
    return this.model.destroy({
      success: () => {
        this.$el.remove()
        if (opts.silent !== true) {
          $.flashMessage(this.messages.deleteSuccessful)
        }
      },
      error: () => {
        this.$el.show()
        return $.flashError(this.messages.deleteFail)
      },
    })
  }

  renderCopyToTray(open) {
    const quizId = this.model.get('id')
    const contentSelection = {quizzes: [quizId]}

    ReactDOM.render(
      <DirectShareCourseTray
        open={open}
        sourceCourseId={ENV.COURSE_ID}
        contentSelection={contentSelection}
        onDismiss={() => {
          this.renderCopyToTray(false)
          return setTimeout(() => this.$settingsButton.focus(), 100)
        }}
      />,
      document.getElementById('direct-share-mount-point'),
    )
  }

  copyQuizTo(ev) {
    ev.preventDefault()
    this.renderCopyToTray(true)
  }

  observeModel() {
    this.model.on('change:published', this.updatePublishState, this)
    this.model.on('change:loadingOverrides', this.render, this)
    this.model.on('change:workflow_state', this.render, this)
  }

  updatePublishState() {
    this.$('.speed-grader-link-container')?.toggleClass('hidden', !this.model.get('published'))
    return this.$('.ig-row').toggleClass('ig-published', this.model.get('published'))
  }

  canManage() {
    return ENV.PERMISSIONS.manage
  }

  canCreate() {
    return ENV.PERMISSIONS.create
  }

  canDuplicate() {
    const userIsAdmin = ENV.current_user_is_admin
    const canDuplicate = this.model.get('can_duplicate')
    return (userIsAdmin || this.canCreate()) && canDuplicate
  }

  onDuplicate(e) {
    if (!this.canDuplicate()) return
    e.preventDefault()
    this.model.duplicate(this.addQuizToList.bind(this))
  }

  addQuizToList(response) {
    if (!response) return
    const quiz = new Quiz(response)
    if (ENV.PERMISSIONS.by_assignment_id) {
      ENV.PERMISSIONS.by_assignment_id[quiz.id] =
        ENV.PERMISSIONS.by_assignment_id[quiz.originalAssignmentID()]
    }
    this.model.collection.add(quiz)
    this.focusOnQuiz(response)
  }

  focusOnQuiz(quiz) {
    $(`#assignment_${quiz.id}`).attr('tabindex', -1).focus()
  }

  onDuplicateOrImportFailedCancel(e) {
    e.preventDefault()
    this.delete({silent: true})
  }

  onDuplicateFailedRetry(e) {
    e.preventDefault()
    const button = $(e.target)
    button.prop('disabled', true)
    this.model
      .duplicate_failed(response => {
        this.addQuizToList(response)
        this.delete({silent: true})
      })
      .always(() => {
        button.prop('disabled', false)
      })
  }

  toJSON() {
    const base = extend(this.model.toJSON(), this.options)

    if (this.model.get('multiple_due_dates')) {
      base.selector = this.model.get('id')
      base.link_text = this.messages.multipleDates
      base.link_href = this.model.get('url')
    }

    base.canDuplicate = this.canDuplicate()
    base.isDuplicating = this.model.get('workflow_state') === 'duplicating'
    base.failedToDuplicate = this.model.get('workflow_state') === 'failed_to_duplicate'
    base.isImporting = this.model.get('workflow_state') === 'importing'
    base.failedToImport = this.model.get('workflow_state') === 'fail_to_import'
    base.showAvailability = this.model.multipleDueDates() || !this.model.defaultDates().available()
    base.showDueDate = this.model.multipleDueDates() || this.model.singleSectionDueDate()
    base.name = this.model.name()
    base.courseId = ENV.context_asset_string.split('_')[1]
    base.showSpeedGraderLinkFlag = ENV.FLAGS?.show_additional_speed_grader_link
    base.showSpeedGraderLink = ENV.SHOW_SPEED_GRADER_LINK

    // publishing and unpublishing the underlying model does not rerender this view.
    // this sets initial value, then it keeps up with class toggling behavior on updatePublishState()
    base.initialUnpublishedState = !this.model.get('published')

    base.DIRECT_SHARE_ENABLED = ENV.FLAGS && ENV.FLAGS.DIRECT_SHARE_ENABLED
    base.canOpenManageOptions =
      this.canManage() || this.canDuplicate() || this.canDelete() || base.DIRECT_SHARE_ENABLED
    base.canManageAssignTo = ENV.PERMISSIONS.manage_assign_to
    return base
  }
}
ItemView.initClass()
