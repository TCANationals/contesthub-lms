/*
 * Copyright (C) 2015 - present Instructure, Inc.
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

import AuthenticationProviders from '../index'

const equal = (x: unknown, y: unknown) => expect(x).toBe(y)
const strictEqual = (x: unknown, y: unknown) => expect(x).toStrictEqual(y)

const container = document.createElement('div')
container.setAttribute('id', 'fixtures')
document.body.appendChild(container)

describe('AuthenticationProviders', () => {
  describe('.changedAuthType()', () => {
    let $container: HTMLDivElement

    beforeEach(() => {
      vi.useFakeTimers()
      $container = document.createElement('div')
      document.body.appendChild($container)
      $container.innerHTML = `
        <form class="auth-form-container--new" id='saml_form''>
          <span>SAML Auth</span>
          <input id="saml-auth-input" />
        </form>
        <form class="auth-form-container--new" id='canvas_form''>
          <span>Canvas Auth</span>
          <input id="canvas-auth-input" />
        </form>
      `
    })

    afterEach(() => {
      vi.advanceTimersByTime(100)
      vi.useRealTimers()
      $container.remove()
    })

    function showAllForms() {
      $container.querySelectorAll<HTMLFormElement>('form').forEach($form => {
        $form.style.display = ''
      })
    }

    test('hides the "no authentication providers" message when present', () => {
      $container.innerHTML = '<div id="no_auth">No Authentication Providers</div>'
      AuthenticationProviders.changedAuthType('invalid')
      const $div = $container.querySelector<HTMLDivElement>('#no_auth')
      equal($div!.style.display, 'none')
    })

    test('hides all new auth forms', () => {
      showAllForms()
      AuthenticationProviders.changedAuthType('unrelated')
      $container.querySelectorAll<HTMLFormElement>('form').forEach($form => {
        equal($form.style.display, 'none')
      })
    })

    test('shows the form for the matching auth type', () => {
      AuthenticationProviders.changedAuthType('canvas')
      const $form = $container.querySelector<HTMLFormElement>('#canvas_form')
      strictEqual($form!.style.display, '')
    })

    test('does not show unrelated forms', () => {
      AuthenticationProviders.changedAuthType('canvas')
      const $form = $container.querySelector<HTMLFormElement>('#saml_form')
      equal($form!.style.display, 'none')
    })

    // jQuery UI's :focusable selector doesn't work in jsdom
    test.skip('sets focus on the first focusable element of the visible form', () => {
      AuthenticationProviders.changedAuthType('saml')
      vi.advanceTimersByTime(100)
      const $input = $container.querySelector<HTMLInputElement>('#saml-auth-input')
      strictEqual(document.activeElement, $input)
    })
  })
})
