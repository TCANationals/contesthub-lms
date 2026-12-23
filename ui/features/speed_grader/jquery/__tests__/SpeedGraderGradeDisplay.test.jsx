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

import 'jquery-migrate'
import fakeENV from '@canvas/test-utils/fakeENV'
import SpeedGrader from '../speed_grader'
import '@canvas/jquery/jquery.ajaxJSON'
import {setupServer} from 'msw/node'
import {http, HttpResponse} from 'msw'

// Mock SpeedGraderSettingsMenu
vi.mock('../../react/SpeedGraderSettingsMenu', () => ({
  __esModule: true,
  default: () => null,
}))

const server = setupServer()

describe('SpeedGrader', () => {
  let fixtures

  beforeAll(() => server.listen())
  afterEach(() => server.resetHandlers())
  afterAll(() => server.close())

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

  beforeAll(() => {
    fixtures = document.createElement('div')
    fixtures.id = 'fixtures'
    document.body.appendChild(fixtures)
  })

  afterAll(() => {
    fixtures.remove()
  })

  describe('Grade Display', () => {
    beforeEach(() => {
      fakeENV.setup()
      fixtures.innerHTML = requiredDOMFixtures

      server.use(
        http.get('/api/v1/courses/:courseId/grading_periods', () => {
          return HttpResponse.json({
            grading_periods: [],
          })
        }),
        http.get('*', () => {
          return HttpResponse.json({})
        }),
        http.post('*', () => {
          return HttpResponse.json({})
        }),
        http.put('*', () => {
          return HttpResponse.json({})
        }),
      )

      SpeedGrader.setup()
    })

    afterEach(() => {
      SpeedGrader.teardown()
      fakeENV.teardown()
      fixtures.innerHTML = ''
    })

    it('returns an empty string for "entered" if submission is null', () => {
      const grade = SpeedGrader.EG.getGradeToShow(null)
      expect(grade.entered).toBe('')
    })

    it('returns an empty string for "entered" if submission is undefined', () => {
      const grade = SpeedGrader.EG.getGradeToShow(undefined)
      expect(grade.entered).toBe('')
    })

    it('returns an empty string for "entered" if submission has no excused or grade', () => {
      const grade = SpeedGrader.EG.getGradeToShow({})
      expect(grade.entered).toBe('')
    })

    it('returns excused for "entered" if excused is true', () => {
      const grade = SpeedGrader.EG.getGradeToShow({excused: true})
      expect(grade.entered).toBe('EX')
    })

    it('returns negated points_deducted for "pointsDeducted"', () => {
      const grade = SpeedGrader.EG.getGradeToShow({
        points_deducted: 123,
      })
      expect(grade.pointsDeducted).toBe('-123')
    })

    it('returns values based on grades if submission has no excused and grade is not a float', () => {
      const grade = SpeedGrader.EG.getGradeToShow({
        grade: 'some_grade',
        entered_grade: 'entered_grade',
      })
      expect(grade.entered).toBe('entered_grade')
      expect(grade.adjusted).toBe('some_grade')
    })

    it('returns values based on grades', () => {
      const grade = SpeedGrader.EG.getGradeToShow({
        grade: 15,
        score: 25,
        entered_grade: 30,
        points_deducted: 15,
      })
      expect(grade.entered).toBe('30')
      expect(grade.adjusted).toBe('15')
      expect(grade.pointsDeducted).toBe('-15')
    })
  })
})
