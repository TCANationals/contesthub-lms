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

import ProfileShow from '../ProfileShow'
import 'jquery-migrate'
import {destroyContainer, showFlashAlert} from '@canvas/alerts'

vi.mock('@canvas/alerts', async () => {
  const actual = await vi.importActual('@canvas/alerts')
  return {
    ...actual,
    destroyContainer: vi.fn(),
    showFlashAlert: vi.fn(),
  }
})

describe('ProfileShow', () => {
  let view
  let container

  beforeEach(() => {
    vi.useFakeTimers()

    container = document.createElement('div')
    document.body.appendChild(container)

    container.innerHTML = `
      <textarea id="profile_bio" data-testid="profile-bio"></textarea>
    `

    view = new ProfileShow()
  })

  afterEach(() => {
    // Clean up flash alerts and their timers before restoring real timers
    destroyContainer()
    vi.runOnlyPendingTimers()
    vi.useRealTimers()
    container.remove()
  })

  // Skip accessibility test for now since we need to update the assertions utility
  it.skip('should be accessible', done => {
    expect(true).toBe(true)
    done()
  })

  describe('form focus management', () => {
    it('focuses name input when available and edit is clicked', () => {
      // Arrange
      const nameInput = document.createElement('input')
      nameInput.id = 'name_input'
      container.appendChild(nameInput)

      // Act
      view.editProfile()

      // Assert
      expect(document.activeElement).toBe(nameInput)
    })

    it('focuses bio textarea when name input is not available and edit is clicked', () => {
      // Act
      view.editProfile()

      // Assert
      expect(document.activeElement).toBe(document.querySelector('#profile_bio'))
    })
  })

  describe('form validation', () => {
    beforeEach(() => {
      container.innerHTML = `
        <form id="profile_form">
          <input id="user_short_name" name="user[short_name]" value="John Doe" />
          <input id="profile_title" name="user_profile[title]" />
          <textarea id="profile_bio" name="user_profile[bio]"></textarea>
        </form>
      `
    })

    describe('name', () => {
      describe('valid input', () => {
        it('succeeds', () => {
          // Arrange
          const form = document.querySelector('#profile_form')
          const preventDefault = vi.fn()

          // Act & Assert
          view.validateForm({preventDefault, target: form})
          expect(preventDefault).not.toHaveBeenCalled()
        })
      })

      describe('invalid input', () => {
        it('fails', () => {
          // Arrange
          const form = document.querySelector('#profile_form')
          const nameInput = document.querySelector('#user_short_name')
          nameInput.value = ''
          const preventDefault = vi.fn()

          // Act & Assert
          view.validateForm({preventDefault, target: form})
          expect(preventDefault).toHaveBeenCalled()
        })
      })

      describe('input field is not in the DOM', () => {
        it('succeeds', () => {
          // Arrange
          const form = document.querySelector('#profile_form')
          const nameInput = document.querySelector('#user_short_name')
          nameInput.remove()
          const preventDefault = vi.fn()

          // Act & Assert
          view.validateForm({preventDefault, target: form})
          expect(preventDefault).not.toHaveBeenCalled()
        })
      })
    })

    it('validates title input length', () => {
      // Arrange
      const form = document.querySelector('#profile_form')
      const titleInput = document.querySelector('#profile_title')
      const preventDefault = vi.fn()

      // Act & Assert - Valid input
      titleInput.value = 'a'.repeat(255)
      view.validateForm({preventDefault, target: form})
      expect(preventDefault).not.toHaveBeenCalled()

      // Act & Assert - Invalid input
      titleInput.value = 'a'.repeat(256)
      view.validateForm({preventDefault, target: form})
      expect(preventDefault).toHaveBeenCalled()
    })

    it('validates bio input length', () => {
      // Arrange
      const form = document.querySelector('#profile_form')
      const bioInput = document.querySelector('#profile_bio')
      const preventDefault = vi.fn()

      // Act & Assert - Valid input
      bioInput.value = 'a'.repeat(65536)
      view.validateForm({preventDefault, target: form})
      expect(preventDefault).not.toHaveBeenCalled()

      // Act & Assert - Invalid input
      bioInput.value = 'a'.repeat(65537)
      view.validateForm({preventDefault, target: form})
      expect(preventDefault).toHaveBeenCalled()
    })
  })

  describe('profile update notifications', () => {
    it('shows success message when success container is present', () => {
      view.renderAlert('Profile has been saved successfully', 'error')
      expect(showFlashAlert).toHaveBeenCalledWith(
        expect.objectContaining({message: 'Profile has been saved successfully'}),
      )
    })

    it('shows failure message when failed container is present', () => {
      view.renderAlert('Profile save was unsuccessful', 'error')
      expect(showFlashAlert).toHaveBeenCalledWith(
        expect.objectContaining({message: 'Profile save was unsuccessful'}),
      )
    })
  })
})
