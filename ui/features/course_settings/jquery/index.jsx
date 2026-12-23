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
import ReactDOM from 'react-dom'
import {useScope as createI18nScope} from '@canvas/i18n'
import $ from 'jquery'
import {tabIdFromElement} from './course_settings_helper'
import {isMidnight} from '@instructure/moment-utils'
import '@canvas/jquery/jquery.ajaxJSON'
import '@canvas/jquery/jquery.instructure_forms' /* formSubmit, getFormData */
import 'jqueryui/dialog'
import '@canvas/jquery/jquery.instructure_misc_plugins' /* fragmentChange, showIf */
import '@canvas/loading-image'
import '@canvas/rails-flash-notifications'
import '@canvas/util/templateData' /* fillTemplateData, getTemplateData */
import 'jquery-tinypubsub' /* /\.publish/ */
import 'jquery-scroll-to-visible/jquery.scrollTo'
import 'jqueryui/menu'
import 'jqueryui/autocomplete'
import 'jqueryui/sortable'
import 'jqueryui/tabs'

import {GradingSchemesSelector} from '@canvas/grading-scheme'

const I18n = createI18nScope('course_settings')

function checkHomeroomSyncProgress(progress) {
  setTimeout(function () {
    $.ajaxJSON(
      progress.data('url'),
      'GET',
      {},
      data => {
        if (data.workflow_state === 'completed') {
          progress.replaceWith(I18n.t('Last synced: right now'))
        } else {
          checkHomeroomSyncProgress(progress)
        }
      },
      _data => {
        checkHomeroomSyncProgress(progress)
      },
    )
  }, 1000)
}

$(document).ready(function () {
  const $course_form = $('#course_form')
  const $enrollment_dialog = $('#enrollment_dialog')

  $('#nav_form').submit(function () {
    const tabs = []
    $('#nav_enabled_list li').each(function () {
      const tab_id = tabIdFromElement(this)
      if (tab_id !== null) {
        tabs.push({id: tab_id})
      }
    })
    $('#nav_disabled_list li').each(function () {
      const tab_id = tabIdFromElement(this)
      if (tab_id !== null) {
        tabs.push({id: tab_id, hidden: true})
      }
    })

    $('#tabs_json').val(JSON.stringify(tabs))
    return true
  })

  $('.edit_nav_link').click(event => {
    event.preventDefault()
    $('#nav_form').dialog({
      modal: true,
      resizable: false,
      width: 400,
      zIndex: 1000,
    })
  })

  $('#nav_enabled_list, #nav_disabled_list')
    .sortable({
      items: 'li.enabled',
      connectWith: '.connectedSortable',
      axis: 'y',
    })
    .disableSelection()

  $(document).fragmentChange((event, hash) => {
    function handleFragmentType(val) {
      $('#tab-users').click()
      $('.add_users_link:visible').click()
      $("#enroll_users_form select[name='enrollment_type']").val(val)
    }
    if (hash === '#add_students') {
      handleFragmentType('StudentEnrollment')
    } else if (hash === '#add_tas') {
      handleFragmentType('TaEnrollment')
    } else if (hash === '#add_teacher') {
      handleFragmentType('TeacherEnrollment')
    }
  })
  $('#course_account_id_lookup').autocomplete({
    source: $('#course_account_id_url').attr('href'),
    select(event, ui) {
      $('#course_account_id').val(ui.item.id)
    },
  })
  $('.move_course_link').click(event => {
    event.preventDefault()
    $('#move_course_dialog')
      .dialog({
        title: I18n.t('titles.move_course', 'Move Course'),
        width: 500,
        modal: true,
        zIndex: 1000,
      })
      .fixDialogButtons()
  })
  $('#move_course_dialog').on('click', '.cancel_button', () => {
    $('#move_course_dialog').dialog('close')
  })

  const grading_scheme_selector = document.getElementById('grading_scheme_selector')

  function renderGradingSchemeSelector() {
    const courseDefaultSchemeId = ENV.COURSE_DEFAULT_GRADING_SCHEME_ID
    let selectedGradingSchemeId = $('#grading_standard_id').val()
    if (grading_scheme_selector) {
      if (selectedGradingSchemeId === '0' || selectedGradingSchemeId === '') {
        // special value indicating the default grading scheme
        selectedGradingSchemeId = courseDefaultSchemeId || undefined
      }

      ReactDOM.render(
        <GradingSchemesSelector
          canManage={ENV.PERMISSIONS.manage_grading_schemes}
          canSet={ENV.PERMISSIONS.set_grading_scheme}
          contextId={ENV.COURSE_ID}
          contextType="Course"
          initiallySelectedGradingSchemeId={selectedGradingSchemeId}
          onChange={gradingSchemeId => handleSelectedGradingSchemeIdChanged(gradingSchemeId)}
          archivedGradingSchemesEnabled={ENV.ARCHIVED_GRADING_SCHEMES_ENABLED}
          shrinkSearchBar={true}
          courseDefaultSchemeId={courseDefaultSchemeId || ''}
        />,
        grading_scheme_selector,
      )
    }
  }
  function handleSelectedGradingSchemeIdChanged(gradingSchemeId) {
    if (gradingSchemeId) {
      $('#grading_standard_id').val(gradingSchemeId)
    } else {
      $('#grading_standard_id').val('')
    }
  }
  $course_form
    .find('.grading_standard_checkbox')
    .change(function () {
      $course_form.find('.grading_standard_link').showIf($(this).prop('checked'))
      if (grading_scheme_selector) {
        if ($(this).prop('checked')) {
          $course_form.find('.grading_scheme_selector').show()
          renderGradingSchemeSelector($('#grading_standard_id').val())
        } else {
          ReactDOM.render(<></>, grading_scheme_selector)
          $course_form.find('.grading_scheme_selector').hide()
        }
      }
    })
    .change()
  $course_form
    .find('.sync_enrollments_from_homeroom_checkbox')
    .change(function () {
      $course_form.find('.sync_enrollments_from_homeroom_select').showIf($(this).prop('checked'))
    })
    .change()
  $course_form.find('.sync_enrollments_from_homeroom_progress').each(function () {
    const progress = $(this)
    checkHomeroomSyncProgress(progress)
  })
  $course_form.find('#course_conclude_at').change(function () {
    const $warning = $course_form.find('#course_conclude_at_warning')
    const $parent = $(this).parent()
    const date = $(this).data('unfudged-date')
    const isMidnight_ = isMidnight(date)
    $warning.detach().appendTo($parent).showIf(isMidnight_)
    $(this).attr('aria-describedby', isMidnight_ ? 'course_conclude_at_warning' : null)
  })
  $course_form.formSubmit({
    beforeSubmit(data) {
      // If Restrict Quantitative Data is checked, then the course must have a default grading scheme selected
      const rqdEnabled =
        $course_form.find('#course_restrict_quantitative_data')?.prop('value') === 'true'
      const hasCourseDefaultGradingScheme = !!$course_form
        .find('.grading_standard_checkbox')
        .prop('checked')

      const errorMessages = []
      if (rqdEnabled && !hasCourseDefaultGradingScheme) {
        errorMessages.push(
          I18n.t(
            'If "Restrict view of quantitative data" is enabled, then the course must have a default grading scheme enabled.',
          ),
        )
      }

      if (
        data['course[start_at]'].length > 0 &&
        data['course[conclude_at]'].length > 0 &&
        data['course[conclude_at]'] < data['course[start_at]']
      ) {
        errorMessages.push(
          I18n.t('The course end date can not occur before the course start date.'),
        )
      }

      if (errorMessages.length > 0) {
        renderFlashError(errorMessages.join(' '))
        return false
      }

      $(this).loadingImage()
      $(this).find('.readable_license,.account_name,.term_name,.grading_scheme_set').text('...')
      $(this).find('.storage_quota_mb').text(data['course[storage_quota_mb]'])
      $('.course_form_more_options').hide()
    },
    success(_data) {
      $('#course_reload_form').submit()
    },
    error(_data) {
      renderFlashError(I18n.t('There was an error saving the changes to the course.'))
      $(this).loadingImage('remove')
    },
    disableWhileLoading: 'spin_on_success',
  })
  $('.course_info')
    .not('.uneditable')
    .click(function (event) {
      if (event.target.nodeName === 'INPUT') {
        return
      }
      const $obj = $(this).parents('td').find('.course_form')
      if ($obj.length) {
        $obj.focus().select()
      }
    })
  $enrollment_dialog.find('.cancel_button').click(() => {
    $enrollment_dialog.dialog('close')
  })

  $enrollment_dialog.find('.re_send_invitation_link').click(function (event) {
    event.preventDefault()
    const $link = $(this)
    $link.text(I18n.t('links.re_sending_invitation', 'Re-Sending Invitation...'))
    const url = $link.attr('href')
    $.ajaxJSON(
      url,
      'POST',
      {},
      _data => {
        $enrollment_dialog.fillTemplateData({
          data: {invitation_sent_at: I18n.t('invitation_sent_now', 'Just Now')},
        })
        $link.text(I18n.t('invitation_sent', 'Invitation Sent!'))
        const $user = $enrollment_dialog.data('user')
        if ($user) {
          $user.fillTemplateData({
            data: {invitation_sent_at: I18n.t('invitation_sent_now', 'Just Now')},
          })
        }
      },
      _data => {
        $link.text(I18n.t('errors.invitation', 'Invitation Failed.  Please try again.'))
      },
    )
  })

  const renderFlashError = errorMessage => {
    $.flashError(errorMessage)
  }

  const $default_edit_roles_select = $('#course_default_wiki_editing_roles')
  $default_edit_roles_select.data(
    'current_default_wiki_editing_roles',
    $default_edit_roles_select.val(),
  )
  $default_edit_roles_select.change(function () {
    const $this = $(this)
    $('.changed_default_wiki_editing_roles').showIf(
      $this.val() !== $default_edit_roles_select.data('current_default_wiki_editing_roles'),
    )
    $('.default_wiki_editing_roles_change').text($this.find(':selected').text())
  })

  $('.re_send_invitations_link').click(function (event) {
    event.preventDefault()
    const $button = $(this),
      oldText = I18n.t('links.re_send_all', 'Re-Send All Unaccepted Invitations')

    $button
      .text(I18n.t('buttons.re_sending_all', 'Re-Sending Unaccepted Invitations...'))
      .prop('disabled', true)
    $.ajaxJSON(
      $button.attr('href'),
      'POST',
      {},
      function (_data) {
        $button
          .text(I18n.t('buttons.re_sent_all', 'Re-Sent All Unaccepted Invitations!'))
          .prop('disabled', false)
        $('.user_list .user.pending').each(function () {
          const $user = $(this)
          $user.fillTemplateData({
            data: {invitation_sent_at: I18n.t('invitation_sent_now', 'Just Now')},
          })
        })
        setTimeout(() => {
          $button.text(oldText)
        }, 2500)
      },
      () => {
        $button
          .text(I18n.t('errors.re_send_all', 'Send Failed, Please Try Again'))
          .prop('disabled', false)
      },
    )
  })

  $('.reset_course_content_button')
    .click(event => {
      event.preventDefault()
      $('#reset_course_content_dialog').dialog({
        title: I18n.t('titles.reset_course_content_dialog_help', 'Reset Course Content'),
        width: 500,
        zIndex: 1000,
        modal: true,
      })

      $('.ui-dialog').focus()
    })
    .fixDialogButtons()
  $('#reset_course_content_dialog .cancel_button').click(() => {
    $('#reset_course_content_dialog').dialog('close')
  })

})
