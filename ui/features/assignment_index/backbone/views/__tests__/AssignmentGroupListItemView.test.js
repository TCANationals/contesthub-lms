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

import Backbone from '@canvas/backbone'
import AssignmentGroupCollection from '@canvas/assignments/backbone/collections/AssignmentGroupCollection'
import AssignmentGroupListItemView from '../AssignmentGroupListItemView'
import $ from 'jquery'
import 'jquery-migrate'

const buildAssignment = (options = {}) => {
  const base = {
    assignment_group_id: 1,
    due_at: null,
    grading_type: 'points',
    points_possible: 5,
    position: 2,
    course_id: 1,
    name: 'Science Quiz',
    submission_types: [],
    html_url: `http://localhost:3000/courses/1/assignments/${options.id}`,
    needs_grading_count: 0,
    all_dates: [],
    published: true,
  }
  return {...base, ...options}
}

const assignment1 = () => {
  const date1 = {
    due_at: '2013-08-28T23:59:00-06:00',
    title: 'Summer Session',
  }
  const date2 = {
    due_at: '2013-08-28T23:59:00-06:00',
    title: 'Winter Session',
  }

  return buildAssignment({
    id: 1,
    name: 'History Quiz',
    description: 'test',
    due_at: '2013-08-21T23:59:00-06:00',
    points_possible: 2,
    position: 1,
    all_dates: [date1, date2],
  })
}

const assignment2 = () =>
  buildAssignment({
    id: 3,
    name: 'Math Quiz',
    due_at: '2013-08-23T23:59:00-06:00',
    points_possible: 10,
    position: 2,
  })

const assignment3 = () =>
  buildAssignment({
    id: 2,
    name: 'Science Quiz',
    points_possible: 5,
    position: 3,
  })

const buildGroup = (options = {}) => {
  const assignments = [assignment1(), assignment2(), assignment3()]
  const base = {
    id: 1,
    name: 'Assignments',
    position: 1,
    rules: {},
    group_weight: 1,
    assignments,
  }
  return {...base, ...options}
}

const createAssignmentGroup = (group = buildGroup()) => {
  const groups = new AssignmentGroupCollection([group])
  return groups.models[0]
}

const createView = (model, options = {}) => {
  options = {
    canManage: true,
    ...options,
  }

  ENV.PERMISSIONS = {
    manage: options.canManage,
    manage_assignments_add: options.canAdd ?? options.canManage,
    manage_assignments_delete: options.canDelete ?? options.canManage,
  }
  ENV.SETTINGS = {}

  const view = new AssignmentGroupListItemView({
    model,
    course: new Backbone.Model({id: 1}),
    userIsAdmin: options.userIsAdmin,
  })
  view.$el.appendTo($('#fixtures'))
  view.render()

  return view
}

describe('AssignmentGroupListItemView', () => {
  let model
  let view

  beforeEach(() => {
    ENV.URLS = {sort_url: 'test'}
    document.body.innerHTML = '<div id="fixtures"></div>'
    model = createAssignmentGroup()
  })

  afterEach(() => {
    view?.collection?.each(m => m.view?.remove())
    view?.remove()
    const fixtures = document.getElementById('fixtures')
    if (fixtures) fixtures.innerHTML = ''
  })

  describe('group management', () => {
    it('initializes with a collection', () => {
      view = createView(model)
      expect(view.collection).toBeTruthy()
    })

    it('allows deleting groups with assignments due in closed grading periods for admins', () => {
      model.set('any_assignment_in_closed_grading_period', true)
      view = createView(model, {userIsAdmin: true})

      const deleteButton = document.querySelector(
        `#assignment_group_${model.id} a.delete_group:not(.disabled)`,
      )
      expect(deleteButton).toBeInTheDocument()
    })

    it('provides delete option when canDelete is true', () => {
      vi.spyOn(model, 'canDelete').mockReturnValue(true)
      model.set('any_assignment_in_closed_grading_period', true)
      view = createView(model)

      const deleteButton = document.querySelector(`#assignment_group_${model.id} a.delete_group`)
      expect(deleteButton).toBeInTheDocument()
      expect(deleteButton).not.toHaveClass('disabled')
    })
  })

  describe('renderCreateEditAssignmentModal focus management', () => {
    beforeEach(() => {
      const mountPoint = document.createElement('div')
      mountPoint.id = 'create-edit-mount-point'
      document.body.appendChild(mountPoint)

      view = createView(model)
    })

    afterEach(() => {
      const mountPoint = document.getElementById('create-edit-mount-point')
      if (mountPoint) {
        mountPoint.remove()
      }
    })

    // TODO: React modal focus management - mockRoot.render not being called
    it.skip('focuses on add assignment link when modal closes', () => {
      const addAssignmentLink = document.createElement('a')
      addAssignmentLink.id = `ag_${model.id}_add_assignment_link`
      document.body.appendChild(addAssignmentLink)

      const focusSpy = vi.spyOn(addAssignmentLink, 'focus')

      let capturedOnClose
      const mockRender = vi.fn(element => {
        if (element && element.props && element.props.closeHandler) {
          capturedOnClose = element.props.closeHandler
        }
      })
      const mockRoot = {
        render: mockRender,
        unmount: vi.fn(),
      }

      vi.spyOn(require('react-dom/client'), 'createRoot').mockReturnValue(mockRoot)

      view.renderCreateEditAssignmentModal()

      expect(mockRoot.render).toHaveBeenCalled()

      if (capturedOnClose) {
        capturedOnClose()
      }

      expect(focusSpy).toHaveBeenCalled()

      addAssignmentLink.remove()
    })
  })
})
