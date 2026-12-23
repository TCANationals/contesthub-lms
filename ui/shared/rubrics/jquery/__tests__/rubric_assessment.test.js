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
import fakeENV from '@canvas/test-utils/fakeENV'
import rubric_assessment from '../rubric_assessment'

describe('RubricAssessment', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    document.body.innerHTML = ''
  })

  afterEach(() => {
    document.body.innerHTML = ''
  })

  describe('roundAndFormat', () => {
    it('rounds given number to two decimal places', () => {
      expect(rubric_assessment.roundAndFormat(42.325)).toBe('42.33')
      expect(rubric_assessment.roundAndFormat(42.324)).toBe('42.32')
    })

    it('returns empty string when passed null, undefined or empty string', () => {
      expect(rubric_assessment.roundAndFormat(null)).toBe('')
      expect(rubric_assessment.roundAndFormat(undefined)).toBe('')
      expect(rubric_assessment.roundAndFormat('')).toBe('')
    })
  })

  describe('highlightCriterionScore', () => {
    it('adds the "selected" class to a rating when score is equal', () => {
      const $criterion = $(`
        <div class="criterion">
          <div class="rating">
            <span class="points">5</span>
          </div>
          <div class="rating">
            <span class="points">3</span>
          </div>
          <div class="rating">
            <span class="points">0</span>
          </div>
        </div>
      `)
      document.body.appendChild($criterion[0])

      rubric_assessment.highlightCriterionScore($criterion, 3)
      expect($criterion.find('.rating').eq(1).hasClass('selected')).toBe(true)
    })

    it('adds the "selected" class to proper rating when score is in range', () => {
      const $criterion = $(`
        <div class="criterion">
          <input type="checkbox" class="criterion_use_range" checked="checked" />
          <div class="rating">
            <span class="points">5</span>
          </div>
          <div class="rating">
            <span class="points">3</span>
          </div>
          <div class="rating">
            <span class="points">0</span>
          </div>
        </div>
      `)
      document.body.appendChild($criterion[0])

      rubric_assessment.highlightCriterionScore($criterion, 4)
      expect($criterion.find('.rating').eq(0).hasClass('selected')).toBe(true)
      expect($criterion.find('.rating').eq(1).hasClass('selected')).toBe(false)
      expect($criterion.find('.rating').eq(2).hasClass('selected')).toBe(false)
    })
  })

  describe('getCriteriaAssessmentId', () => {
    it('returns undefined if id is null', () => {
      expect(rubric_assessment.getCriteriaAssessmentId(null)).toBeUndefined()
    })

    it('returns undefined if id is "null"', () => {
      expect(rubric_assessment.getCriteriaAssessmentId('null')).toBeUndefined()
    })

    it('returns the id if id is not null and not "null"', () => {
      expect(rubric_assessment.getCriteriaAssessmentId(5)).toBe(5)
    })
  })

  describe('assessmentData', () => {
    const createRubric = (contents = '') => $(`<div class="rubric">${contents}</div>`)

    beforeEach(() => {
      fakeENV.setup()
      ENV.RUBRIC_ASSESSMENT = {}
    })

    afterEach(() => {
      fakeENV.teardown()
    })

    it('retains a clicked reference rating and its label without adding its points', () => {
      const $rubric = createRubric(`
        <div class="criterion" id="criterion_1"><input class="criterion_points" value="3" /></div>
        <div class="criterion ignore_criterion_for_scoring" id="criterion_2">
          <div class="rating"><span class="points">5</span><span class="description">Great</span></div>
          <input class="criterion_points" />
        </div>
        <span class="rubric_total"></span>
      `).addClass('assessing').appendTo(document.body)
      // Give jQuery :visible the layout dimensions that JSDOM does not compute.
      $rubric.find('.criterion').each(function () {
        Object.defineProperty(this, 'offsetWidth', {value: 100})
      })
      vi.useFakeTimers()
      try {
        rubric_assessment.init()
        $rubric.find('.rating .description').trigger('click')
        expect($rubric.find('.rubric_total').text()).toBe('3')
        expect(rubric_assessment.assessmentData($rubric)).toMatchObject({
          'rubric_assessment[criterion_2][points]': 5,
          'rubric_assessment[criterion_2][description]': 'Great',
        })
      } finally {
        vi.useRealTimers()
      }
    })

    it('returns the user ID if assessment_user_id exists in the environment', () => {
      ENV.RUBRIC_ASSESSMENT.assessment_user_id = '123'
      const data = rubric_assessment.assessmentData(createRubric())
      expect(data['rubric_assessment[user_id]']).toBe('123')
    })

    it('returns the user ID if one exists in the submitted rubric', () => {
      const rubric = createRubric(`<div class="user_id">234</div>`)
      const data = rubric_assessment.assessmentData(rubric)
      expect(data['rubric_assessment[user_id]']).toBe('234')
    })

  })

  describe('populateRubric', () => {
    let $rubric

    beforeEach(() => {
      fakeENV.setup()
      ENV.RUBRIC_ASSESSMENT = {}
      $rubric = $(`
        <div class="rubric" id="this_is_not_actually_used">
          <div class="user_id"></div>
        </div>
      `)
    })

    afterEach(() => {
      fakeENV.teardown()
    })

    it('populates the user_id element with ENV.assessment_user_id if present', () => {
      ENV.RUBRIC_ASSESSMENT.assessment_user_id = '123'
      rubric_assessment.populateRubric($rubric, {})
      expect($rubric.find('.user_id').text()).toBe('123')
    })

    it('populates the user_id element with the value from the passed-in data if present', () => {
      rubric_assessment.populateRubric($rubric, {user_id: '432'})
      expect($rubric.find('.user_id').text()).toBe('432')
    })

    it('populates the user_id element when the user ID is provided', () => {
      rubric_assessment.populateRubric($rubric, {user_id: '77'})
      expect($rubric.find('.user_id').text()).toBe('77')
    })

  })
})
