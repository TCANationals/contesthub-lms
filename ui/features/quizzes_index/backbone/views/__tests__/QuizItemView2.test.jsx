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
import Quiz from '@canvas/quizzes/backbone/models/Quiz'
import QuizItemView from '../QuizItemView'
import PublishIconView from '@canvas/publish-icon-view'
import fakeENV from '@canvas/test-utils/fakeENV'

// Mock jQuery methods
$.fn.tooltip = vi.fn()
$.fn.simulate = vi.fn()

const createQuiz = (options = {}) => {
  const permissions = {
    delete: true,
    ...options.permissions,
  }
  return new Quiz({
    permissions,
    ...options,
  })
}

const createView = (quiz, options = {}) => {
  if (!quiz) {
    quiz = createQuiz({
      id: 1,
      title: 'Foo',
    })
  }

  const icon = new PublishIconView({model: quiz})

  ENV.PERMISSIONS = {
    manage: options.canManage,
    create: options.canCreate || options.canManage,
  }
  ENV.FEATURES = ENV.FEATURES || {}

  ENV.FLAGS = {
    DIRECT_SHARE_ENABLED: options.DIRECT_SHARE_ENABLED || false,
    show_additional_speed_grader_link: true,
  }

  ENV.context_asset_string = 'course_1'
  ENV.SHOW_SPEED_GRADER_LINK = true

  const view = new QuizItemView({model: quiz, publishIconView: icon})
  const $fixtures = $('<div id="fixtures" />').appendTo(document.body)
  view.$el.appendTo($fixtures)
  return view.render()
}

describe.skip('QuizItemView', () => {
  let $fixtures

  beforeEach(() => {
    $fixtures = $('<div id="fixtures" />').appendTo(document.body)
    fakeENV.setup({})
  })

  afterEach(() => {
    $fixtures.remove()
    fakeENV.teardown()
  })

  describe('quiz duplication', () => {
    it('can duplicate when a quiz can be duplicated', () => {
      const quiz = createQuiz({
        id: 1,
        title: 'Foo',
        can_duplicate: true,
        can_update: true,
      })
      Object.assign(window.ENV, {current_user_roles: ['admin']})
      const view = createView(quiz, {canManage: true})
      expect(view.$('.duplicate_assignment')).toHaveLength(1)
    })

    it('duplicate option is not available when a quiz cannot be duplicated', () => {
      const quiz = createQuiz({
        id: 1,
        title: 'Foo',
        can_update: true,
        can_duplicate: false,
      })
      Object.assign(window.ENV, {current_user_roles: ['admin']})
      const view = createView(quiz, {})
      expect(view.$('.duplicate_assignment')).toHaveLength(0)
    })

    it('can duplicate when a user has permissions to create quizzes', () => {
      const quiz = createQuiz({
        id: 1,
        title: 'Foo',
        can_duplicate: true,
        can_update: true,
      })
      Object.assign(window.ENV, {current_user_roles: ['teacher']})
      const view = createView(quiz, {canManage: true})
      expect(view.$('.duplicate_assignment')).toHaveLength(1)
    })

    it.skip('cannot duplicate when user is not admin', () => {
      const quiz = createQuiz({
        id: 1,
        title: 'Foo',
        can_duplicate: true,
        can_update: true,
      })
      Object.assign(window.ENV, {current_user_roles: ['user']})
      const view = createView(quiz, {})
      expect(view.$('.duplicate_assignment')).toHaveLength(0)
    })
  })

  describe('retry functionality', () => {
    it('clicks on Retry button to trigger another duplicating request', () => {
      const quiz = createQuiz({
        id: 2,
        title: 'Foo Copy',
        original_assignment_name: 'Foo',
        workflow_state: 'failed_to_duplicate',
      })
      const view = createView(quiz)
      const mockDeferred = {
        always: vi.fn().mockReturnThis(),
        then: vi.fn().mockReturnThis(),
      }
      const duplicateFailedSpy = vi.spyOn(quiz, 'duplicate_failed').mockReturnValue(mockDeferred)
      view.$('.duplicate-failed-retry').trigger('click')
      expect(duplicateFailedSpy).toHaveBeenCalled()
    })

  })
})
