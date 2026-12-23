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

import fakeENV from '@canvas/test-utils/fakeENV'
import {act, fireEvent, screen} from '@testing-library/react'
import userSettings from '@canvas/user-settings'
import '@canvas/jquery/jquery.ajaxJSON'
import $ from 'jquery'
import SpeedGrader from '../speed_grader'

describe('SpeedGrader Rubric Warning', () => {
  let fixtures

  const requiredDOMFixtures = `
    <div id="hide-assignment-grades-tray"></div>
    <div id="post-assignment-grades-tray"></div>
    <span id="speed_grader_post_grades_menu_mount_point"></span>
    <span id="speed_grader_settings_mount_point"></span>
    <div id="speed_grader_rubric_assessment_tray_wrapper"><div>
    <div id="speed_grader_hidden_submission_pill_mount_point"></div>
    <div id="grades-loading-spinner"></div>
    <div id="grading"></div>
    <div id="settings_form">
      <select id="eg_sort_by" name="eg_sort_by">
        <option value="alphabetically"></option>
        <option value="submitted_at"></option>
        <option value="submission_status"></option>
        <option value="randomize"></option>
      </select>
      <input id="hide_student_names" type="checkbox" name="hide_student_names">
      <input id="enable_speedgrader_grade_by_question" type="checkbox" name="enable_speedgrader_grade_by_question">
      <button type="submit" class="submit_button"></button>
    </div>
  `

  const setupFixtures = (domStrings = '') => {
    fixtures = document.createElement('div')
    fixtures.id = 'fixtures'
    document.body.appendChild(fixtures)
    fixtures.innerHTML = `${requiredDOMFixtures}${domStrings}`
    return fixtures
  }

  const teardownFixtures = () => {
    fixtures?.remove()
  }

  beforeEach(() => {
    fakeENV.setup({
      assignment_id: '17',
      course_id: '29',
      RUBRIC_ASSESSMENT: {},
      rubric: {
        criteria: [
          {
            points: 5,
            id: '123',
            criterion_use_range: false,
            ratings: [
              {points: 5, criterion_id: '123', id: '1'},
              {points: 0, criterion_id: '123', id: '2'},
            ],
            long_description: '',
          },
        ],
        points_possible: 5,
        title: 'Homework 1',
        free_form_criterion_comments: false,
      },
      nonScoringRubrics: true,
    })

    setupFixtures(`
      <div id="rubric_full">
        <div id="rubric_holder">
          <div class="rubric assessing"></div>
          <button class='save_rubric_button'></button>
        </div>
      </div>
    `)

    window.jsonData = {
      rubric_association: {},
    }
  })

  afterEach(() => {
    teardownFixtures()
    fakeENV.teardown()
    delete window.jsonData
  })

  describe('another judge saved first', () => {
    let request

    beforeEach(() => {
      vi.useFakeTimers()
      request = vi.spyOn($, 'ajaxJSON').mockReturnValue($.Deferred())
      fixtures.insertAdjacentHTML('beforeend', '<div id="grade_container"><input /></div>')
      SpeedGrader.setup()
      request.mockClear()
      vi.clearAllTimers()
      vi.useRealTimers()
      ENV.grading_type = 'points'
      SpeedGrader.EG.currentStudent = {id: '5', submission: {grade: '2', grading_revision: 'r1'}}
    })

    afterEach(() => {
      const dismiss = screen.queryByRole('button', {name: 'Dismiss'})
      if (dismiss) fireEvent.click(dismiss)
      SpeedGrader.teardown()
      vi.restoreAllMocks()
    })

    const conflict = async () => {
      const [, , body, , reject] = request.mock.calls[0]
      expect(body.grading_revision).toBe('r1')
      act(() => reject({error: 'stale_grading_revision'}, {status: 409}))
      const reload = (await screen.findByText('Reload in a new tab')).closest('a')
      expect(reload).toHaveAttribute('target', '_blank')
      expect(reload).toHaveAttribute('href', window.location.href)
      expect(SpeedGrader.EG.currentStudent.submission.grading_revision).toBe('r1')
      return screen.getByLabelText('Unsaved draft')
    }

    it('keeps the manual override in the grade input', async () => {
      const input = $('#grade_container input').val('4')
      SpeedGrader.EG.handleGradeSubmit(null, false)
      expect(await conflict()).toHaveValue('4')
      expect(input.val()).toBe('4')
    })

    it.each([true, false])('keeps rubric points and comments with masking %s', async masked => {
      vi.spyOn(userSettings, 'get').mockReturnValue(masked)
      const toggle = vi.spyOn(SpeedGrader.EG, 'toggleFullRubric')
      SpeedGrader.EG.saveRubricAssessment({
        'rubric_assessment[criterion_123][points]': 0,
        'rubric_assessment[criterion_123][comments]': 'Keep this note',
      })
      expect(request.mock.calls[0][2].graded_anonymously).toBe(masked)
      expect((await conflict()).value).toContain('0 — Keep this note')
      expect(toggle).not.toHaveBeenCalled()
    })
  })

  describe('hasUnsubmittedRubric', () => {
    it('returns false when rubric has no unsaved changes', () => {
      const $container = $('#rubric_full').find('.rubric')

      // Initial assessment
      const assessment = {
        data: [{criterion_id: '123', points: 4}],
      }
      $('#rubric_full').hide()
      window.rubricAssessment.populateNewRubric($container, assessment)
      const originalRubric = SpeedGrader.EG.getOriginalRubricInfo()

      // Same assessment
      const unchangedAssessment = {
        data: [{criterion_id: '123', points: 4}],
      }
      window.rubricAssessment.populateNewRubric($container, unchangedAssessment)
      $('#rubric_full').show()

      expect(SpeedGrader.EG.hasUnsubmittedRubric(originalRubric)).toBe(false)
    })
  })
})
