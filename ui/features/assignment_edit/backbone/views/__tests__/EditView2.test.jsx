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

import $ from 'jquery'
import 'jquery-migrate'
import Assignment from '@canvas/assignments/backbone/models/Assignment'
import AssignmentGroupSelector from '@canvas/assignments/backbone/views/AssignmentGroupSelector'
import GradingTypeSelector from '@canvas/assignments/backbone/views/GradingTypeSelector'
import DueDateOverrideView from '@canvas/due-dates'
import DueDateList from '@canvas/due-dates/backbone/models/DueDateList'
import GroupCategorySelector from '@canvas/groups/backbone/views/GroupCategorySelector'
import RCELoader from '@canvas/rce/serviceRCELoader'
import SectionCollection from '@canvas/sections/backbone/collections/SectionCollection'
import Section from '@canvas/sections/backbone/models/Section'
import fakeENV from '@canvas/test-utils/fakeENV'
import {unfudgeDateForProfileTimezone} from '@instructure/moment-utils'
import EditView from '../EditView'
import '@canvas/jquery/jquery.simulate'
import {setupServer} from 'msw/node'
import {http, HttpResponse} from 'msw'

const currentOrigin = window.location.origin

// Mock RCE initialization
EditView.prototype._attachEditorToDescription = () => {}

// MSW server setup
const server = setupServer(
  http.get('/api/v1/courses/1/settings', () => {
    return HttpResponse.json({})
  }),
  http.get('/api/v1/courses/1/sections', () => {
    return HttpResponse.json([])
  }),
  http.post(/.*\/api\/graphql/, () => {
    return HttpResponse.json({})
  }),
)

const editView = (assignmentOpts = {}) => {
  const defaultAssignmentOpts = {
    name: 'Test Assignment',
    assignment_overrides: [],
  }
  assignmentOpts = {
    ...defaultAssignmentOpts,
    ...assignmentOpts,
  }
  const assignment = new Assignment(assignmentOpts)

  const sectionList = new SectionCollection([Section.defaultDueDateSection()])
  const dueDateList = new DueDateList(
    assignment.get('assignment_overrides'),
    sectionList,
    assignment,
  )

  const assignmentGroupSelector = new AssignmentGroupSelector({
    parentModel: assignment,
    assignmentGroups: ENV?.ASSIGNMENT_GROUPS || [],
  })
  const gradingTypeSelector = new GradingTypeSelector({
    parentModel: assignment,
    canEditGrades: ENV?.PERMISSIONS.can_edit_grades,
  })
  const groupCategorySelector = new GroupCategorySelector({
    parentModel: assignment,
    groupCategories: ENV?.GROUP_CATEGORIES || [],
    inClosedGradingPeriod: assignment.inClosedGradingPeriod(),
  })
  const app = new EditView({
    model: assignment,
    assignmentGroupSelector,
    gradingTypeSelector,
    groupCategorySelector,
    views: {
      'js-assignment-overrides': new DueDateOverrideView({
        model: dueDateList,
        views: {},
      }),
    },
    canEditGrades: ENV.PERMISSIONS.can_edit_grades || !assignment.gradedSubmissionsExist(),
  })

  return app.render()
}

const disableCheckbox = id => {
  document.getElementById(id).disabled = true
}

describe('EditView', () => {
  let fixtures

  beforeAll(() => server.listen())
  afterAll(() => server.close())

  beforeEach(() => {
    fixtures = document.createElement('div')
    fixtures.id = 'fixtures'
    fixtures.innerHTML = `
      <input id="annotatable_attachment_id" type="hidden" />
      <div id="annotated_document_usage_rights_container"></div>
    `
    document.body.appendChild(fixtures)

    fakeENV.setup({
      current_user_roles: ['teacher'],
      HAS_GRADED_SUBMISSIONS: false,
      LOCALE: 'en',
      VALID_DATE_RANGE: {},
      use_rce_enhancements: true,
      COURSE_ID: 1,
      USAGE_RIGHTS_REQUIRED: true,
      SETTINGS: {},
      FEATURES: {},
    })

    RCELoader.RCE = null
    return RCELoader.loadRCE()
  })

  afterEach(() => {
    fakeENV.teardown()
    $('.ui-dialog').remove()
    $('ul[id^=ui-id-]').remove()
    $('.form-dialog').remove()
    fixtures.remove()
    server.resetHandlers()
    vi.clearAllMocks()
  })

  it('routes to return_to', () => {
    const view = editView({html_url: currentOrigin + '/foo'})
    expect(view.locationAfterSave({return_to: currentOrigin + '/bar'})).toBe(currentOrigin + '/bar')
  })

  it('does not route to return_to with javascript protocol', () => {
    const view = editView({html_url: currentOrigin + '/foo'})
    expect(view.locationAfterSave({return_to: 'javascript:alert(1)'})).toBe(currentOrigin + '/foo')
  })

  it('cancels to env normally', () => {
    ENV.CANCEL_TO = currentOrigin + '/foo'
    const view = editView()
    expect(view.locationAfterCancel({})).toBe(currentOrigin + '/foo')
  })

  it('cancels to referrer if allowed', () => {
    Object.defineProperty(document, 'referrer', {
      value: currentOrigin + '/foo',
      configurable: true,
    })
    ENV.CAN_CANCEL_TO = [currentOrigin + '/foo']
    ENV.CANCEL_TO = currentOrigin + '/bar'
    const view = editView()
    expect(view.locationAfterCancel({})).toBe(currentOrigin + '/foo')
  })

  it('cancels to CANCEL_TO if referrer not allowed', () => {
    Object.defineProperty(document, 'referrer', {
      value: 'http://evil.com',
      configurable: true,
    })
    ENV.CAN_CANCEL_TO = [currentOrigin + '/foo']
    ENV.CANCEL_TO = currentOrigin + '/bar'
    const view = editView()
    expect(view.locationAfterCancel({})).toBe(currentOrigin + '/bar')
  })

  it('cancels to return_to', () => {
    ENV.CANCEL_TO = currentOrigin + '/foo'
    const view = editView()
    expect(view.locationAfterCancel({return_to: currentOrigin + '/bar'})).toBe(
      currentOrigin + '/bar',
    )
  })

  it('does not cancel to return_to with javascript protocol', () => {
    ENV.CANCEL_TO = currentOrigin + '/foo'
    const view = editView()
    expect(view.locationAfterCancel({return_to: 'javascript:alert(1)'})).toBe(
      currentOrigin + '/foo',
    )
  })

  it('does not follow a cross-origin return_to', () => {
    ENV.CANCEL_TO = currentOrigin + '/foo'
    const view = editView()
    expect(view.locationAfterCancel({return_to: 'http://evil.com'})).toBe(currentOrigin + '/foo')
  })

  it('disableCheckbox is called for a disabled checkbox', () => {
    const view = editView({in_closed_grading_period: true})
    view.$el.appendTo($(fixtures))
    $('<input type="checkbox" id="checkbox_fixture"/>').appendTo($(view.$el))
    disableCheckbox('checkbox_fixture')
    expect(document.getElementById('checkbox_fixture').disabled).toBe(true)
  })

  it('keeps original due_at seconds if only the seconds value has changed', () => {
    const view = editView({
      due_at: unfudgeDateForProfileTimezone(new Date('2000-08-29T11:59:23')),
    })
    view.dueDateOverrideView.getDefaultDueDate().set('due_at', unfudgeDateForProfileTimezone(new Date('2000-08-29T11:59:00')))
    expect(view.getFormData().due_at).toBe('2000-08-29T11:59:23.000Z')
  })

  describe('group assignment settings', () => {
    it('locks down group category after students submit', () => {
      const view = editView({has_submitted_submissions: true})
      expect(view.$('.group_category_locked_explanation').length).toBeTruthy()
    })

    it('does not lock down group category if no students have submitted', () => {
      const view = editView({has_submitted_submissions: false})
      expect(view.$('.group_category_locked_explanation').length).toBeFalsy()
    })
  })

  it('disables the group category checkbox if the assignment is in a closed grading period', () => {
    const view = editView({in_closed_grading_period: true})
    view.$el.appendTo($(fixtures))
    $('<input type="checkbox" id="group_category_checkbox"/>').appendTo($(view.$el))
    disableCheckbox('group_category_checkbox')
    expect(document.getElementById('group_category_checkbox').disabled).toBe(true)
  })

  it('disables the group category checkbox if the assignment has graded submissions', () => {
    const view = editView({has_graded_submissions: true})
    view.$el.appendTo($(fixtures))
    $('<input type="checkbox" id="group_category_checkbox"/>').appendTo($(view.$el))
    disableCheckbox('group_category_checkbox')
    expect(document.getElementById('group_category_checkbox').disabled).toBe(true)
  })

  it('disables the group category checkbox if the assignment has submitted submissions', () => {
    const view = editView({has_submitted_submissions: true})
    view.$el.appendTo($(fixtures))
    $('<input type="checkbox" id="group_category_checkbox"/>').appendTo($(view.$el))
    disableCheckbox('group_category_checkbox')
    expect(document.getElementById('group_category_checkbox').disabled).toBe(true)
  })

  it('rounds points_possible', () => {
    const view = editView()
    view.$assignmentPointsPossible.val('1.234')
    const data = view.getFormData()
    expect(data.points_possible).toBe(1.23)
  })

  describe.each(['due_at', 'unlock_at', 'lock_at'])('common %s', field => {
    it.each([
      ['11:58:23', '11:59:23', '11:59:59'],
      ['11:59:23', '11:58:23', '11:58:00'],
    ])('changes %s to %s and saves %s', (before, after, expected) => {
      const date = time => unfudgeDateForProfileTimezone(new Date(`2000-08-28T${time}`))
      const view = editView({[field]: date(before)})
      view.dueDateOverrideView.getDefaultDueDate().set(field, date(after))
      expect(view.getFormData()[field]).toBe(`2000-08-28T${expected}.000Z`)
    })
  })

  it('disables fields when inClosedGradingPeriod', () => {
    ENV.current_user_is_admin = false
    const view = editView({in_closed_grading_period: true})
    view.$el.appendTo($(fixtures))

    expect(view.$el.find('#assignment_name').attr('readonly')).toBeTruthy()
    expect(view.$el.find('#assignment_points_possible').attr('readonly')).toBeTruthy()
    expect(view.$el.find('#assignment_group_id').attr('readonly')).toBeTruthy()
    expect(view.$el.find('#assignment_group_id').attr('aria-readonly')).toBe('true')
    expect(view.$el.find('#assignment_grading_type').attr('readonly')).toBeTruthy()
    expect(view.$el.find('input[name="grading_type"]').attr('type')).toBe('hidden')
    expect(view.$el.find('#has_group_category').attr('readonly')).toBeTruthy()
    expect(view.$el.find('#has_group_category').attr('aria-readonly')).toBe('true')
  })

  it('disables fields when user does not have Grade - edit permissions and submissions have been graded', () => {
    ENV.PERMISSIONS = {can_edit_grades: false}
    const view = editView({graded_submissions_exist: true})
    view.$el.appendTo($(fixtures))

    expect(view.$el.find('#assignment_points_possible').attr('readonly')).toBeTruthy()
    expect(view.$el.find('#assignment_grading_type').attr('readonly')).toBeTruthy()
  })

  it('does not disable fields when user does not have Grade - edit permissions and submissions have not been graded', () => {
    ENV.PERMISSIONS = {can_edit_grades: false}
    const view = editView({graded_submissions_exist: false})
    view.$el.appendTo($(fixtures))

    expect(view.$el.find('#assignment_points_possible').attr('readonly')).toBeFalsy()
    expect(view.$el.find('#assignment_grading_type').attr('readonly')).toBeFalsy()
  })

  it('does not disable fields when user has Grade - edit permissions', () => {
    ENV.PERMISSIONS = {can_edit_grades: true}
    const view = editView({graded_submissions_exist: true})
    view.$el.appendTo($(fixtures))

    expect(view.$el.find('#assignment_points_possible').attr('readonly')).toBeFalsy()
    expect(view.$el.find('#assignment_grading_type').attr('readonly')).toBeFalsy()
  })

  it('disables grading type field when frozen', () => {
    const view = editView({frozen_attributes: ['grading_type']})
    view.$el.appendTo($(fixtures))

    expect(view.$el.find('#assignment_grading_type').attr('readonly')).toBeTruthy()
    expect(view.$el.find('input[name="grading_type"]').attr('type')).toBe('hidden')
  })

  it('ignoreClickHandler is called for a disabled radio', () => {
    const view = editView({in_closed_grading_period: true})
    view.$el.appendTo($(fixtures))
    $('<input type="radio" id="fixture_radio"/>').appendTo($(view.$el))

    const ignoreClickHandlerSpy = vi.spyOn(view, 'ignoreClickHandler')
    view.disableFields()

    view.$el.find('#fixture_radio').click()
    expect(ignoreClickHandlerSpy).toHaveBeenCalledTimes(1)
  })

  it('lockSelectValueHandler is called for a disabled select', () => {
    const view = editView({in_closed_grading_period: true})
    view.$el.html('')
    $(
      '<select id="select_fixture"><option selected>1</option></option>2</option></select>',
    ).appendTo($(view.$el))
    view.$el.appendTo($(fixtures))

    const lockSelectValueHandlerSpy = vi.spyOn(view, 'lockSelectValueHandler')
    view.disableFields()
    expect(lockSelectValueHandlerSpy).toHaveBeenCalledTimes(1)
  })

  it('lockSelectValueHandler freezes selected value', () => {
    const view = editView({in_closed_grading_period: true})
    view.$el.html('')
    $(
      '<select id="select_fixture"><option selected>1</option></option>2</option></select>',
    ).appendTo($(view.$el))
    view.$el.appendTo($(fixtures))

    const selectedValue = view.$el.find('#fixture_select').val()
    view.$el.find('#fixture_select').val(2).trigger('change')
    expect(view.$el.find('#fixture_select').val()).toBe(selectedValue)
  })

  it('fields are enabled when not inClosedGradingPeriod', () => {
    const view = editView()
    view.$el.appendTo($(fixtures))

    expect(view.$el.find('#assignment_name').attr('readonly')).toBeFalsy()
    expect(view.$el.find('#assignment_points_possible').attr('readonly')).toBeFalsy()
    expect(view.$el.find('#assignment_group_id').attr('readonly')).toBeFalsy()
    expect(view.$el.find('#assignment_group_id').attr('aria-readonly')).toBeFalsy()
    expect(view.$el.find('#assignment_grading_type').attr('readonly')).toBeFalsy()
    expect(view.$el.find('#assignment_grading_type').attr('aria-readonly')).toBeFalsy()
    expect(view.$el.find('#has_group_category').attr('readonly')).toBeFalsy()
    expect(view.$el.find('#has_group_category').attr('aria-readonly')).toBeFalsy()
  })
})
