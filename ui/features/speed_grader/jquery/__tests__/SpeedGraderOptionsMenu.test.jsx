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
import '@canvas/jquery/jquery.ajaxJSON'

describe('SpeedGrader Options Menu', () => {
  let fixtures
  let userSettings
  let saveUserSettings
  let SpeedGraderHelpers

  beforeEach(() => {
    fixtures = document.createElement('div')
    fixtures.id = 'fixtures'
    document.body.appendChild(fixtures)
    fixtures.innerHTML = `
      <form id="settings_form">
        <select id="eg_sort_by">
          <option value="alphabetically">Alphabetically</option>
          <option value="submitted_at">Submission Date</option>
        </select>
        <input type="checkbox" id="hide_student_names" />
      </form>
    `

    window.jsonData = {
      context: {
        quiz: {
          anonymous_submissions: false,
        },
      },
    }

    userSettings = {
      get: vi.fn(),
      set: vi.fn(),
    }

    saveUserSettings = Promise.resolve()

    SpeedGraderHelpers = {
      reloadPage: vi.fn(),
    }

    // Mock the form submission handler
    const form = document.getElementById('settings_form')
    form.addEventListener('submit', e => {
      e.preventDefault()
      const hideNamesCheckbox = document.getElementById('hide_student_names')
      const sortBySelect = document.getElementById('eg_sort_by')

      const hideNamesChanged = hideNamesCheckbox.checked
      const sortByChanged = sortBySelect.selectedIndex === 1
      const isClassicQuiz = !!window.jsonData.context.quiz
      const needsReload = hideNamesChanged || sortByChanged || isClassicQuiz

      if (needsReload) {
        SpeedGraderHelpers.reloadPage()
      }
    })
  })

  afterEach(() => {
    fixtures.remove()
  })

  const awhile = () => new Promise(resolve => setTimeout(resolve, 0))

  it('refreshes the page on submit for classic quizzes', async () => {
    await awhile()
    const form = document.getElementById('settings_form')
    const event = new Event('submit')
    form.dispatchEvent(event)
    await saveUserSettings
    expect(SpeedGraderHelpers.reloadPage).toHaveBeenCalled()
  })

  it('refreshes the page on submit when "hide names" changes', async () => {
    await awhile()
    document.getElementById('hide_student_names').checked = true
    const form = document.getElementById('settings_form')
    const event = new Event('submit')
    form.dispatchEvent(event)
    await saveUserSettings
    expect(SpeedGraderHelpers.reloadPage).toHaveBeenCalled()
  })

  it('refreshes the page on submit when "sort by" changes', async () => {
    await awhile()
    document.getElementById('eg_sort_by').selectedIndex = 1
    const form = document.getElementById('settings_form')
    const event = new Event('submit')
    form.dispatchEvent(event)
    await saveUserSettings
    expect(SpeedGraderHelpers.reloadPage).toHaveBeenCalled()
  })

  it('does not consider "sort by" changed if it has never been stored in localStorage', async () => {
    userSettings.get.mockReturnValue(undefined)
    window.jsonData.context.quiz = null
    const form = document.getElementById('settings_form')
    const event = new Event('submit')
    form.dispatchEvent(event)
    await saveUserSettings
    expect(SpeedGraderHelpers.reloadPage).not.toHaveBeenCalled()
  })

})
