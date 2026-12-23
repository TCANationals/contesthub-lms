/*
 * Copyright (C) 2017 - present Instructure, Inc.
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

import {
  configureAlerts,
  destroyContainer,
  showFlashAlert,
  showFlashError,
  showFlashSuccess,
} from '../FlashAlert'
import injectGlobalAlertContainers from '@canvas/util/react/testing/injectGlobalAlertContainers'

const ok = x => expect(x).toBeTruthy()
const strictEqual = (x, y) => expect(x).toStrictEqual(y)
const notStrictEqual = (x, y) => expect(x).not.toBe(y)

injectGlobalAlertContainers()

describe('FlashAlert', () => {
  beforeEach(() => {
    configureAlerts({timeout: 10000})
    vi.useFakeTimers()
  })

  afterEach(() => {
    // ensure the automatic close timeout (10000ms) has elapsed
    // add 500ms for the animation
    // add 10ms for cushion
    vi.advanceTimersByTime(10510)
    vi.useRealTimers()

    configureAlerts({timeout: 10000})

    destroyContainer()
  })

  function callShowFlashAlert(props = {}, disableToastTimeouts = false) {
    if (disableToastTimeouts) {
      configureAlerts({timeout: 86400000})
    }

    const defaultProps = {
      message: 'Example Message',
    }
    showFlashAlert({...defaultProps, ...props})
  }

  describe('.showFlashAlert', () => {
    it('closes after the configured ten seconds and animation', () => {
      callShowFlashAlert()
      vi.advanceTimersByTime(11000)
      strictEqual(document.querySelector('#flashalert_message_holder').innerHTML, '')
    })

    it('respects a longer timeout configured at runtime', () => {
      callShowFlashAlert({}, true)
      vi.advanceTimersByTime(11000)
      notStrictEqual(document.querySelector('#flashalert_message_holder').innerHTML, '')
    })

    it('has no effect when the container element has been removed', () => {
      callShowFlashAlert()
      destroyContainer()
      vi.advanceTimersByTime(11000)
      expect(document.getElementById('flashalert_message_holder')).toBeNull()
    })

    it('applies the "clickthrough-container" class when creating a container', () => {
      destroyContainer()
      callShowFlashAlert()
      ok(
        document
          .getElementById('flashalert_message_holder')
          .classList.contains('clickthrough-container'),
      )
      vi.advanceTimersByTime(11000)
    })
  })

  describe('.showFlashError', () => {
    it('renders an alert with a default message', () => {
      showFlashError()()
      vi.advanceTimersByTime(600)
      const expectedText = 'An error occurred making a network request'
      ok(document.querySelector('#flashalert_message_holder').innerText.includes(expectedText))
      vi.advanceTimersByTime(500) // tick to close the alert with timeout
    })
  })

  describe('.showFlashSuccess', () => {
    it('renders an alert with a given message', () => {
      const expectedText = 'hello world'
      showFlashSuccess(expectedText)()
      vi.advanceTimersByTime(600)
      ok(document.querySelector('#flashalert_message_holder').innerText.includes(expectedText))
      vi.advanceTimersByTime(500) // tick to close the alert with timeout
    })

    it('renders an alert without "Details"', () => {
      showFlashSuccess('yay!')({body: 'a body'})
      vi.advanceTimersByTime(600)
      strictEqual(
        document.querySelector('#flashalert_message_holder').innerText.includes('Details'),
        false,
      )
      vi.advanceTimersByTime(500) // tick to close the alert with timeout
    })
  })
})
