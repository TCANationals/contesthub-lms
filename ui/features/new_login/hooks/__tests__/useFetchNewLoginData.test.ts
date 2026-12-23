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

import {waitFor} from '@testing-library/react'
import {renderHook} from '@testing-library/react-hooks'
import {useFetchNewLoginData} from '..'

const createMockContainer = (
  loginHandleName: string | null,
  loginLogoUrl: string | null,
  loginLogoText: string | null,
  bodyBgColor: string | null,
  bodyBgImage: string | null,
  isPreviewMode: string | null,
  recaptchaKey: string | null,
  termsRequired: string | null,
  termsOfUseUrl: string | null,
  privacyPolicyUrl: string | null,
  requireEmail: string | null,
  passwordPolicy: string | null,
  forgotPasswordUrl: string | null,
  invalidLoginFaqUrl: string | null,
  helpLink: string | null,
  requireAup: string | null,
  discoveryEnabled: string | null,
  customMessageLogin?: string | null,
) => {
  const container = document.createElement('div')
  container.id = 'new_login_data'
  if (loginHandleName !== null) {
    container.setAttribute('data-login-handle-name', loginHandleName)
  }
  if (loginLogoUrl !== null) {
    container.setAttribute('data-login-logo-url', loginLogoUrl)
  }
  if (loginLogoText !== null) {
    container.setAttribute('data-login-logo-text', loginLogoText)
  }
  if (bodyBgColor !== null) {
    container.setAttribute('data-body-bg-color', bodyBgColor)
  }
  if (bodyBgImage !== null) {
    container.setAttribute('data-body-bg-image', bodyBgImage)
  }
  if (isPreviewMode !== null) {
    container.setAttribute('data-is-preview-mode', isPreviewMode)
  }
  if (recaptchaKey !== null) {
    container.setAttribute('data-recaptcha-key', recaptchaKey)
  }
  if (termsRequired !== null) {
    container.setAttribute('data-terms-required', termsRequired)
  }
  if (termsOfUseUrl !== null) {
    container.setAttribute('data-terms-of-use-url', termsOfUseUrl)
  }
  if (privacyPolicyUrl !== null) {
    container.setAttribute('data-privacy-policy-url', privacyPolicyUrl)
  }
  if (requireEmail !== null) {
    container.setAttribute('data-require-email', requireEmail)
  }
  if (passwordPolicy !== null) {
    container.setAttribute('data-password-policy', passwordPolicy)
  }
  if (forgotPasswordUrl !== null) {
    container.setAttribute('data-forgot-password-url', forgotPasswordUrl)
  }
  if (invalidLoginFaqUrl !== null) {
    container.setAttribute('data-invalid-login-faq-url', invalidLoginFaqUrl)
  }
  if (helpLink !== null) {
    container.setAttribute('data-help-link', helpLink)
  }
  if (requireAup !== null) {
    container.setAttribute('data-require-aup', requireAup)
  }
  if (discoveryEnabled !== null) {
    container.setAttribute('data-discovery-enabled', discoveryEnabled)
  }
  if (customMessageLogin !== undefined && customMessageLogin !== null) {
    container.setAttribute('data-custom-message-login', customMessageLogin)
  }
  document.body.appendChild(container)
}

describe('useFetchNewLoginData', () => {
  afterEach(() => {
    const container = document.getElementById('new_login_data')
    if (container) {
      container.remove()
    }
  })

  it('mounts without crashing', () => {
    const {result} = renderHook(() => useFetchNewLoginData())
    expect(result.current).toBeDefined()
  })

  it('ensures the attributes in useFetchNewLoginData match those in createMockContainer', async () => {
    createMockContainer(
      '', // loginHandleName
      '', // loginLogoUrl
      '', // loginLogoText
      '', // bodyBgColor
      '', // bodyBgImage
      '', // isPreviewMode
      '', // recaptchaKey
      '', // termsRequired
      '', // termsOfUseUrl
      '', // privacyPolicyUrl
      '', // requireEmail
      '', // passwordPolicy
      '', // forgotPasswordUrl
      '', // invalidLoginFaqUrl
      '', // helpLink
      '', // requireAup
      '', // discoveryEnabled
      '', // customMessageLogin
    )
    const {result} = renderHook(() => useFetchNewLoginData())
    await waitFor(() => {
      const hookAttributes = Object.keys(result.current.data)
      const expectedAttributes = [
        'loginHandleName',
        'loginLogoUrl',
        'loginLogoText',
        'bodyBgColor',
        'bodyBgImage',
        'isPreviewMode',
        'recaptchaKey',
        'termsRequired',
        'termsOfUseUrl',
        'privacyPolicyUrl',
        'requireEmail',
        'passwordPolicy',
        'forgotPasswordUrl',
        'invalidLoginFaqUrl',
        'helpLink',
        'requireAup',
        'discoveryEnabled',
        'customMessageLogin',
      ]
      expect(hookAttributes.sort()).toEqual(expectedAttributes.sort())
    })
  })

  it('returns default undefined values when container is not present', () => {
    const {result} = renderHook(() => useFetchNewLoginData())
    expect(result.current.data).toEqual({
      loginHandleName: undefined,
      loginLogoUrl: undefined,
      loginLogoText: undefined,
      bodyBgColor: undefined,
      bodyBgImage: undefined,
      isPreviewMode: undefined,
      recaptchaKey: undefined,
      termsRequired: undefined,
      termsOfUseUrl: undefined,
      privacyPolicyUrl: undefined,
      requireEmail: undefined,
      passwordPolicy: undefined,
      forgotPasswordUrl: undefined,
      invalidLoginFaqUrl: undefined,
      helpLink: undefined,
      requireAup: undefined,
      discoveryEnabled: undefined,
      customMessageLogin: undefined,
    })
  })

  it('returns parsed values from the container when attributes are present', () => {
    createMockContainer(
      'Username', // loginHandleName
      'https://example.com/logo.png', // loginLogoUrl
      'Custom Alt Text', // loginLogoText
      '#ffffff', // bodyBgColor
      'https://example.com/bg.png', // bodyBgImage
      'true', // isPreviewMode
      'recaptcha_key_value', // recaptchaKey
      'true', // termsRequired
      '/acceptable_use_policy', // termsOfUseUrl
      'https://example.com/privacy', // privacyPolicyUrl
      'true', // requireEmail
      JSON.stringify({
        minimum_character_length: 8,
        require_number_characters: 'false',
        require_symbol_characters: 'false',
      }), // passwordPolicy
      'https://example.com/password-reset', // forgotPasswordUrl
      'https://example.com/faq', // invalidLoginFaqUrl
      JSON.stringify({
        text: 'Help Center',
        trackCategory: 'login',
        trackLabel: 'help',
      }), // helpLink
      'true', // requireAup
      'true', // discoveryEnabled
      'Welcome to our platform!', // customMessageLogin
    )
    const {result} = renderHook(() => useFetchNewLoginData())
    expect(result.current.data).toEqual({
      loginHandleName: 'Username',
      loginLogoUrl: 'https://example.com/logo.png',
      loginLogoText: 'Custom Alt Text',
      bodyBgColor: '#ffffff',
      bodyBgImage: 'https://example.com/bg.png',
      isPreviewMode: true,
      recaptchaKey: 'recaptcha_key_value',
      termsRequired: true,
      termsOfUseUrl: '/acceptable_use_policy',
      privacyPolicyUrl: 'https://example.com/privacy',
      requireEmail: true,
      passwordPolicy: {
        minimumCharacterLength: 8,
        requireNumberCharacters: false,
        requireSymbolCharacters: false,
      },
      forgotPasswordUrl: 'https://example.com/password-reset',
      invalidLoginFaqUrl: 'https://example.com/faq',
      helpLink: {
        text: 'Help Center',
        trackCategory: 'login',
        trackLabel: 'help',
      },
      requireAup: true,
      discoveryEnabled: true,
      customMessageLogin: 'Welcome to our platform!',
    })
  })

  it('returns false for boolean attributes when set to "false"', () => {
    createMockContainer(
      null, // loginHandleName
      null, // loginLogoUrl
      null, // loginLogoText
      null, // bodyBgColor
      null, // bodyBgImage
      'false', // isPreviewMode
      null, // recaptchaKey
      null, // termsRequired
      null, // termsOfUseUrl
      null, // privacyPolicyUrl
      'false', // requireEmail
      null, // passwordPolicy
      null, // forgotPasswordUrl
      null, // invalidLoginFaqUrl
      null, // helpLink
      'false', // requireAup
      'false', // discoveryEnabled
      null, // customMessageLogin
    )
    const {result} = renderHook(() => useFetchNewLoginData())
    expect(result.current.data.isPreviewMode).toBe(false)
    expect(result.current.data.requireEmail).toBe(false)
    expect(result.current.data.requireAup).toBe(false)
    expect(result.current.data.discoveryEnabled).toBe(false)
  })

  it('returns undefined for empty string attributes', () => {
    createMockContainer(
      '', // loginHandleName
      '', // loginLogoUrl
      '', // loginLogoText
      '', // bodyBgColor
      '', // bodyBgImage
      '', // isPreviewMode
      '', // recaptchaKey
      '', // termsRequired
      '', // termsOfUseUrl
      '', // privacyPolicyUrl
      '', // requireEmail
      '', // passwordPolicy
      '', // forgotPasswordUrl
      '', // invalidLoginFaqUrl
      '', // helpLink
      '', // requireAup
      '', // discoveryEnabled
      '', // customMessageLogin
    )
    const {result} = renderHook(() => useFetchNewLoginData())
    expect(result.current.data).toEqual({
      loginHandleName: undefined,
      loginLogoUrl: undefined,
      loginLogoText: undefined,
      bodyBgColor: undefined,
      bodyBgImage: undefined,
      isPreviewMode: undefined,
      recaptchaKey: undefined,
      termsRequired: undefined,
      termsOfUseUrl: undefined,
      privacyPolicyUrl: undefined,
      requireEmail: undefined,
      passwordPolicy: undefined,
      forgotPasswordUrl: undefined,
      invalidLoginFaqUrl: undefined,
      helpLink: undefined,
      requireAup: undefined,
      discoveryEnabled: undefined,
      customMessageLogin: undefined,
    })
  })

  it('returns empty structures for present but empty object-like attributes', () => {
    createMockContainer(
      null, // loginHandleName
      null, // loginLogoUrl
      null, // loginLogoText
      null, // bodyBgColor
      null, // bodyBgImage
      null, // isPreviewMode
      null, // recaptchaKey
      null, // termsRequired
      null, // termsOfUseUrl
      null, // privacyPolicyUrl
      null, // requireEmail
      JSON.stringify({}), // passwordPolicy
      null, // forgotPasswordUrl
      null, // invalidLoginFaqUrl
      JSON.stringify({}), // helpLink
      null, // requireAup
      null, // discoveryEnabled
      null, // customMessageLogin
    )
    const {result} = renderHook(() => useFetchNewLoginData())
    const data = result.current.data
    expect(data.passwordPolicy).toEqual({
      minimumCharacterLength: undefined,
      requireNumberCharacters: false,
      requireSymbolCharacters: false,
    })
    expect(data.helpLink).toEqual({text: '', trackCategory: '', trackLabel: ''})
  })

  it('returns undefined for object-like attributes that are missing from the DOM', () => {
    createMockContainer(
      null, // loginHandleName
      null, // loginLogoUrl
      null, // loginLogoText
      null, // bodyBgColor
      null, // bodyBgImage
      null, // isPreviewMode
      null, // recaptchaKey
      null, // termsRequired
      null, // termsOfUseUrl
      null, // privacyPolicyUrl
      null, // requireEmail
      null, // passwordPolicy
      null, // forgotPasswordUrl
      null, // invalidLoginFaqUrl
      null, // helpLink
      null, // requireAup
      null, // discoveryEnabled
      null, // customMessageLogin
    )
    const {result} = renderHook(() => useFetchNewLoginData())
    const data = result.current.data
    expect(data.passwordPolicy).toBeUndefined()
    expect(data.helpLink).toBeUndefined()
  })

  describe('escaping and sanitizing responsibility', () => {
    // returns raw values; escaping/sanitizing is the responsibility of the rendering layer
    it('returns potentially unsafe-looking strings without decoding or sanitizing', () => {
      const xssString = '" onmouseover="alert(\'xss\')'
      const xssScript = '<script>alert("xss")</script>'
      const weirdUnicode = 'string with 𝒲𝒺𝒾𝓇𝒹 chars 💣'
      const helpLink = {
        text: xssScript,
        trackCategory: 'category',
        trackLabel: 'label',
      }
      const container = document.createElement('div')
      container.id = 'new_login_data'
      container.setAttribute('data-login-handle-name', xssString)
      container.setAttribute('data-login-logo-text', `${xssScript} ${weirdUnicode}`)
      container.setAttribute('data-help-link', JSON.stringify(helpLink))
      document.body.appendChild(container)
      const {result} = renderHook(() => useFetchNewLoginData())
      expect(result.current.data.loginHandleName).toBe(xssString)
      expect(result.current.data.loginLogoText).toBe(`${xssScript} ${weirdUnicode}`)
      expect(result.current.data.helpLink).toEqual(helpLink)
    })

    it('returns potentially unsafe-looking custom message strings without decoding or sanitizing', () => {
      const xssStrings = [
        `" onclick="alert('xss')`,
        `" onmouseover="alert(1)`,
        `&quot;onclick&quot;=&quot;alert(1)&quot;`,
        `<script>alert('xss')</script>`,
        `<img src=x onerror=alert(1)>`,
        '`alert(1)`',
        'javascript:alert(1)',
        'test',
        '<img src=x onerror=alert(1)>',
      ]
      createMockContainer(
        null, // loginHandleName
        null, // loginLogoUrl
        null, // loginLogoText
        null, // bodyBgColor
        null, // bodyBgImage
        null, // isPreviewMode
        null, // recaptchaKey
        null, // termsRequired
        null, // termsOfUseUrl
        null, // privacyPolicyUrl
        null, // requireEmail
        null, // passwordPolicy
        null, // forgotPasswordUrl
        null, // invalidLoginFaqUrl
        null, // helpLink
        null, // requireAup
        null, // discoveryEnabled
        xssStrings[0], // customMessageLogin
      )
      const {result} = renderHook(() => useFetchNewLoginData())
      expect(result.current.data.customMessageLogin).toBe(xssStrings[0])
    })
  })
})
