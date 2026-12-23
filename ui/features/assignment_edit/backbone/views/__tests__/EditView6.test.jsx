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
import SectionCollection from '@canvas/sections/backbone/collections/SectionCollection'
import Section from '@canvas/sections/backbone/models/Section'
import fakeENV from '@canvas/test-utils/fakeENV'
import EditView from '../EditView'
import '@canvas/jquery/jquery.simulate'
import {setupServer} from 'msw/node'
import {http, HttpResponse} from 'msw'

// MSW server setup
const server = setupServer(
  http.get(/\/api\/v1\/courses\/\d+\/assignments\/\d+/, () => {
    return HttpResponse.json([])
  }),
  http.get(/\/api\/v1\/courses\/\d+\/settings/, () => {
    return HttpResponse.json({})
  }),
  http.get(/\/api\/v1\/courses\/\d+\/sections/, () => {
    return HttpResponse.json([])
  }),
  http.post('http://localhost/api/graphql', () => {
    return HttpResponse.json({
      data: {
        legacyNode: {
          id: '1',
          name: 'Test Course',
          enrollmentsConnection: {
            edges: [],
          },
        },
      },
    })
  }),
)

vi.mock('@canvas/rce/serviceRCELoader')
vi.mock('@canvas/jquery/jquery.instructure_misc_helpers', () => ({}))
vi.mock('@canvas/common/activateTooltips', () => ({
  __esModule: true,
  default: vi.fn(),
}))
vi.mock('@canvas/grading-scheme', () => ({
  GradingSchemesSelector: vi.fn(() => null),
}))

// Mock jQuery UI components
$.fn.dialog = vi.fn()
$.fn.tooltip = vi.fn()

// Mock jQuery Widget Factory
const widgetPrototype = {
  _createWidget: vi.fn(),
  destroy: vi.fn(),
  option: vi.fn(),
}

$.Widget = vi.fn(() => widgetPrototype)
$.Widget.prototype = widgetPrototype

// Mock widget creation
$.widget = vi.fn((name, base, prototype = {}) => {
  const [namespace, widgetName] = name.split('.')
  $[namespace] = $[namespace] || {}
  $[namespace][widgetName] = vi.fn()
  $.fn[widgetName] = vi.fn()
})

// Mock RCE initialization
EditView.prototype._attachEditorToDescription = () => {}
const createEditView = (assignmentOpts = {}) => {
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
    assignmentGroups: window.ENV?.ASSIGNMENT_GROUPS || [],
  })
  const gradingTypeSelector = new GradingTypeSelector({
    parentModel: assignment,
    canEditGrades: window.ENV?.PERMISSIONS?.can_edit_grades,
  })
  const groupCategorySelector = new GroupCategorySelector({
    parentModel: assignment,
    groupCategories: window.ENV?.GROUP_CATEGORIES || [],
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
    canEditGrades: window.ENV.PERMISSIONS.can_edit_grades || !assignment.gradedSubmissionsExist(),
  })

  return app.render()
}

beforeAll(() => server.listen())
afterAll(() => server.close())
afterEach(() => server.resetHandlers())

describe('EditView#handleMessageEvent', () => {
  let view

  beforeEach(() => {
    document.body.innerHTML = `
      <div id="fixtures">
        <div id="editor_tabs"></div>
        <div id="annotated_document_chooser_container"></div>
        <div id="assignment_annotated_document_info" style="display: none;"></div>
        <input type="checkbox" id="assignment_annotated_document" />
        <div id="annotated_document_usage_rights_container"></div>
        <div id="assignment_graded_assignment_fields"></div>
        <div id="assignment_group_selector"></div>
        <div id="grading_type_selector"></div>
        <div id="group_category_selector"></div>
      </div>
    `

    fakeENV.setup({
      current_user_roles: ['teacher'],
      HAS_GRADED_SUBMISSIONS: false,
      LOCALE: 'en',
      VALID_DATE_RANGE: {},
      COURSE_ID: 1,
      PERMISSIONS: {
        can_edit_grades: true,
      },
      SETTINGS: {
        suppress_assignments: false,
      },
      context_asset_string: 'course_1',
      ASSIGNMENT_GROUPS: [],
      GROUP_CATEGORIES: [],
      USAGE_RIGHTS_REQUIRED: false,
      ROOT_FOLDER_ID: '1',
    })

    view = createEditView()
  })

  afterEach(() => {
    fakeENV.teardown()
    document.body.innerHTML = ''
  })

  it('sets ab_guid when subject is assignment.set_ab_guid and the ab_guid is formatted correctly', () => {
    const mockEvent = {
      data: {
        subject: 'assignment.set_ab_guid',
        data: ['1E20776E-7053-11DF-8EBF-BE719DFF4B22', '1e20776e-7053-11df-8eBf-Be719dff4b22'],
      },
    }

    view.handleMessageEvent(mockEvent)

    expect(view.assignment.get('ab_guid')).toEqual([
      '1E20776E-7053-11DF-8EBF-BE719DFF4B22',
      '1e20776e-7053-11df-8eBf-Be719dff4b22',
    ])
  })

  it('does not set ab_guid when subject is not assignment.set_ab_guid', () => {
    const mockEvent = {
      data: {
        subject: 'some.other.subject',
        data: ['1E20776E-7053-11DF-8EBF-BE719DFF4B22', '1e20776e-7053-11df-8eBf-Be719dff4b22'],
      },
    }

    view.handleMessageEvent(mockEvent)

    expect(view.assignment.has('ab_guid')).toBe(false)
  })

  it('does not set ab_guid when the ab_guid is not formatted correctly', () => {
    const mockEvent = {
      data: {
        subject: 'assignment.set_ab_guid',
        data: ['not_an_ab_guid', '1e20776e-7053-11df-8eBf-Be719dff4b22'],
      },
    }

    view.handleMessageEvent(mockEvent)

    expect(view.assignment.has('ab_guid')).toBe(false)
  })

})

describe('EditView#handlesuppressFromGradebookChange', () => {
  let view

  beforeEach(() => {
    fakeENV.setup({
      current_user_roles: ['teacher'],
      COURSE_ID: 1,
      SETTINGS: {
        suppress_assignments: true,
      },
      PERMISSIONS: {can_edit_grades: true},
      ASSIGNMENT_GROUPS: [],
      GROUP_CATEGORIES: [],
    })

    document.body.innerHTML = `<div id="fixtures"></div>`
    view = createEditView()
    view.render()

    view.$suppressAssignment = view.$el.find('#assignment_suppress_from_gradebook')

    $('#fixtures').append(view.$el)
  })

  afterEach(() => {
    fakeENV.teardown()
    document.body.innerHTML = ''
  })

  it('registers the suppressAssignment element manually', () => {
    expect(view.$suppressAssignment).toHaveLength(1)
  })

  it('calls suppressAssignment on the model when checkbox is changed', () => {
    const spy = vi.spyOn(view.model, 'suppressAssignment').mockImplementation(() => {})

    view.$suppressAssignment = view.$el.find('#assignment_suppress_from_gradebook')
    expect(view.$suppressAssignment).toHaveLength(1)
    view.$suppressAssignment.prop('checked', true)

    view.handlesuppressFromGradebookChange()

    expect(spy).toHaveBeenCalledWith(true)
  })

  it('sets model.suppressAssignment to false when unchecked', () => {
    const spy = vi.spyOn(view.model, 'suppressAssignment').mockImplementation(() => {})

    view.$suppressAssignment = view.$el.find('#assignment_suppress_from_gradebook')
    expect(view.$suppressAssignment).toHaveLength(1)
    view.$suppressAssignment.prop('checked', false)

    view.handlesuppressFromGradebookChange()

    expect(spy).toHaveBeenCalledWith(false)
  })
})
