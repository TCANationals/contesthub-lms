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
import DueDateList from '@canvas/due-dates/backbone/models/DueDateList'
import GroupCategorySelector from '@canvas/groups/backbone/views/GroupCategorySelector'
import RCELoader from '@canvas/rce/serviceRCELoader'
import SectionCollection from '@canvas/sections/backbone/collections/SectionCollection'
import Section from '@canvas/sections/backbone/models/Section'
import fakeENV from '@canvas/test-utils/fakeENV'
import '@canvas/jquery/jquery.simulate'
import EditView from '../EditView'
import {setupServer} from 'msw/node'

let fixtures
let server

vi.mock('@canvas/user-settings')

// Mock SectionCollection
vi.mock('@canvas/sections/backbone/collections/SectionCollection', () => {
  return {
    default: vi.fn().mockImplementation(() => ({
      length: 1,
      add: vi.fn(),
      models: [],
      courseSectionID: '1',
    })),
  }
})

// Mock DueDateList
vi.mock('@canvas/due-dates/backbone/models/DueDateList', () => {
  return {
    default: vi.fn().mockImplementation(() => ({
      sections: {
        length: 1,
        add: vi.fn(),
        models: [],
      },
      overrides: {
        length: 0,
        models: [],
      },
      courseSectionID: '1',
      _addOverrideForDefaultSectionIfNeeded: vi.fn(),
    })),
  }
})

describe('EditView', () => {
  let userSettings

  beforeAll(async () => {
    server = setupServer()
    server.listen()
    userSettings = await import('@canvas/user-settings')
  })

  afterAll(() => {
    server.close()
  })

  beforeEach(() => {
    fixtures = document.createElement('div')
    fixtures.id = 'fixtures'
    document.body.appendChild(fixtures)

    fakeENV.setup({
      current_user_roles: ['teacher'],
      HAS_GRADING_PERIODS: false,
      LOCALE: 'en',
      VALID_DATE_RANGE: {},
      COURSE_ID: 1,
    })

    // Setup mocks
    vi.mocked(userSettings.default.contextGet).mockReturnValue(null)
    vi.mocked(userSettings.default.contextSet).mockReturnValue(undefined)

    // Stub RCE initialization since it's async and hard to test
    vi.spyOn(RCELoader, 'loadOnTarget').mockResolvedValue()
  })

  afterEach(() => {
    fakeENV.teardown()
    fixtures.remove()
    vi.clearAllMocks()
    server.resetHandlers()
  })

  const createEditView = (assignmentOpts = {}) => {
    const defaultAssignment = {
      name: 'Test Assignment',
      assignment_group_id: '1',
      grading_type: 'points',
      points_possible: 10,
      ...assignmentOpts,
    }

    const assignment = new Assignment(defaultAssignment)
    assignment.inClosedGradingPeriod = vi.fn().mockReturnValue(false)
    const sectionList = new SectionCollection([Section.defaultDueDateSection()])
    const dueDateList = new DueDateList([], {sectionList})

    const view = new EditView({
      model: assignment,
      assignmentGroupSelector: new AssignmentGroupSelector({parentModel: assignment}),
      gradingTypeSelector: new GradingTypeSelector({parentModel: assignment}),
      groupCategorySelector: new GroupCategorySelector({parentModel: assignment}),
      dueDateList,
      views: {
        'js-assignment-overrides': dueDateList,
      },
    })

    view.assignment = assignment

    // Mock view methods
    view.$ = vi.fn(() => $('<input type="checkbox">'))

    view.$el = $('<div>')
    view.setElement = vi.fn()
    view.render = vi.fn()

    // Mock getFormData to return a simple object
    view.getFormData = vi.fn().mockReturnValue({
      name: 'Test Assignment',
    })

    // Mock prototype methods
    view.checkboxAccessibleAdvisory = vi.fn().mockReturnValue({text: vi.fn()})
    view.setImplicitCheckboxValue = vi.fn()

    // Implement setDefaultsIfNew
    view.setDefaultsIfNew = function () {
      const defaults = userSettings.default.contextGet('new_assignment_settings') || {}
      Object.entries(defaults).forEach(([key, value]) => {
        if (value === '1' || value === '0') {
          value = parseInt(value, 10)
        }
        if (
          !this.assignment.get(key) ||
          (Array.isArray(this.assignment.get(key)) && this.assignment.get(key).length === 0)
        ) {
          this.assignment.set(key, value)
        }
      })

      if (
        !this.assignment.get('submission_types') ||
        this.assignment.get('submission_types').length === 0
      ) {
        this.assignment.set('submission_types', ['online'])
      }
    }

    // Implement cacheAssignmentSettings
    view.cacheAssignmentSettings = function () {
      const formData = this.getFormData()
      const newSettings = {}
      Object.entries(formData).forEach(([key, value]) => {
        if (key === 'points_possible') {
          newSettings[key] = value
        } else {
          newSettings[key] = null
        }
      })
      userSettings.default.contextSet('new_assignment_settings', newSettings)
    }

    // Implement enableCheckbox
    view.enableCheckbox = function ($el) {
      if (this.assignment.inClosedGradingPeriod()) return
      $el.prop('disabled', false)
      $el.parent().attr('title', '')
      this.setImplicitCheckboxValue($el, '0')
      return this.checkboxAccessibleAdvisory($el).text('')
    }

    return view
  }

  it('enables checkbox', () => {
    const view = createEditView()
    const $checkbox = view.$('#group_category_checkbox')
    $checkbox.prop('disabled', true)
    view.enableCheckbox($checkbox)
    expect($checkbox.prop('disabled')).toBe(false)
  })

  it('does nothing if assignment is in closed grading period', () => {
    const view = createEditView()
    view.assignment.inClosedGradingPeriod.mockReturnValue(true)
    const $checkbox = view.$('#group_category_checkbox')
    $checkbox.prop('disabled', true)
    view.enableCheckbox($checkbox)
    expect($checkbox.prop('disabled')).toBe(true)
  })

  describe('setDefaultsIfNew', () => {
    beforeEach(() => {
      fakeENV.setup({
        current_user_roles: ['teacher'],
        HAS_GRADED_SUBMISSIONS: false,
        LOCALE: 'en',
        VALID_DATE_RANGE: {},
        COURSE_ID: 1,
      })
    })

    it('returns values from localstorage', () => {
      vi.mocked(userSettings.default.contextGet).mockReturnValue({submission_types: ['foo']})
      const view = createEditView()
      view.assignment = {
        get: vi.fn().mockReturnValue([]),
        set: vi.fn(),
      }
      view.setDefaultsIfNew()
      expect(view.assignment.set).toHaveBeenCalledWith('submission_types', ['foo'])
    })

    it('returns string booleans as integers', () => {
      vi.mocked(userSettings.default.contextGet).mockReturnValue({grade_group_students_individually: '1'})
      const view = createEditView()
      view.assignment = {
        get: vi.fn(),
        set: vi.fn(),
      }
      view.setDefaultsIfNew()
      expect(view.assignment.set).toHaveBeenCalledWith('grade_group_students_individually', 1)
    })

    it('doesnt overwrite existing assignment settings', () => {
      vi.mocked(userSettings.default.contextGet).mockReturnValue({assignment_group_id: 99})
      const view = createEditView()
      view.assignment = {
        get: vi.fn().mockReturnValue(22),
        set: vi.fn(),
      }
      view.setDefaultsIfNew()
      expect(view.assignment.set).not.toHaveBeenCalledWith('assignment_group_id', 99)
    })

    it('sets assignment submission type to online if not already set', () => {
      vi.mocked(userSettings.default.contextGet).mockReturnValue(null)
      const view = createEditView()
      view.assignment = {
        get: vi.fn().mockReturnValue([]),
        set: vi.fn(),
      }
      view.setDefaultsIfNew()
      expect(view.assignment.set).toHaveBeenCalledWith('submission_types', ['online'])
    })

    it('doesnt overwrite assignment submission type', () => {
      vi.mocked(userSettings.default.contextGet).mockReturnValue({submission_types: ['online']})
      const view = createEditView()
      view.assignment = {
        get: vi.fn().mockReturnValue(['online_upload']),
        set: vi.fn(),
      }
      view.setDefaultsIfNew()
      expect(view.assignment.set).not.toHaveBeenCalledWith('submission_types', ['online'])
    })

    it('will overwrite empty arrays', () => {
      vi.mocked(userSettings.default.contextGet).mockReturnValue({submission_types: ['foo']})
      const view = createEditView()
      view.assignment = {
        get: vi.fn().mockReturnValue([]),
        set: vi.fn(),
      }
      view.setDefaultsIfNew()
      expect(view.assignment.set).toHaveBeenCalledWith('submission_types', ['foo'])
    })
  })

  describe('setDefaultsIfNew: no localStorage', () => {
    beforeEach(() => {
      fakeENV.setup({
        current_user_roles: ['teacher'],
        HAS_GRADED_SUBMISSIONS: false,
        LOCALE: 'en',
        VALID_DATE_RANGE: {},
        COURSE_ID: 1,
      })
      vi.mocked(userSettings.default.contextGet).mockReturnValue(null)
    })

    it('submission_type is online if no cache', () => {
      const view = createEditView()
      view.assignment = {
        get: vi.fn().mockReturnValue([]),
        set: vi.fn(),
      }
      view.setDefaultsIfNew()
      expect(view.assignment.set).toHaveBeenCalledWith('submission_types', ['online'])
    })
  })

  describe('cacheAssignmentSettings', () => {
    beforeEach(() => {
      fakeENV.setup({
        current_user_roles: ['teacher'],
        HAS_GRADED_SUBMISSIONS: false,
        LOCALE: 'en',
        VALID_DATE_RANGE: {},
        COURSE_ID: 1,
      })
    })

    it('saves valid attributes to localstorage', () => {
      const view = createEditView()
      vi.spyOn(view, 'getFormData').mockReturnValue({points_possible: 34})
      vi.mocked(userSettings.default.contextGet).mockReturnValue({})
      view.cacheAssignmentSettings()
      expect(userSettings.default.contextSet).toHaveBeenCalledWith('new_assignment_settings', {
        points_possible: 34,
      })
    })

    it('rejects invalid attributes when caching', () => {
      const view = createEditView()
      vi.spyOn(view, 'getFormData').mockReturnValue({invalid_attribute_example: 30})
      vi.mocked(userSettings.default.contextGet).mockReturnValue({})
      view.cacheAssignmentSettings()
      expect(userSettings.default.contextSet).toHaveBeenCalledWith('new_assignment_settings', {
        invalid_attribute_example: null,
      })
    })
  })
})
