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

import {setupServer} from 'msw/node'
import {http, HttpResponse} from 'msw'
import fakeENV from '@canvas/test-utils/fakeENV'
import I18n, {registerTranslations} from '@canvas/i18n'
import i18next, {initI18next} from '@canvas/i18next'
import fallbacks from 'translations/en.json'
import {Translations} from '../index'

vi.mock('@canvas/i18n', () => ({
  default: {locale: 'en'},
  registerTranslations: vi.fn(),
}))

vi.mock('../../../lifecycle', () => ({
  oncePerPage: (_key: string, fn: () => unknown) => fn,
}))

const server = setupServer()

beforeAll(() => {
  server.listen({onUnhandledRequest: 'error'})
})

afterEach(() => {
  server.resetHandlers()
  initI18next('en')
  vi.clearAllMocks()
})

afterAll(() => {
  server.close()
})

describe('Translations capability', () => {
  beforeEach(() => {
    fakeENV.setup({
      RAILS_ENVIRONMENT: 'production',
      LOCALE: 'es',
      LOCALES: ['es', 'en'],
      LOCALE_TRANSLATION_FILE: '/translations/es.json',
    })
  })

  afterEach(() => {
    fakeENV.teardown()
  })

  it.each(['en', 'en-US', 'fr'])('uses bundled English for %s without fetching', async locale => {
    const request = vi.fn()
    server.use(http.get('/translations/es.json', request))
    ENV.LOCALE = locale

    await Translations.up()

    expect(request).not.toHaveBeenCalled()
    expect(registerTranslations).toHaveBeenCalledWith('en', fallbacks)
    expect(ENV.LOCALE).toBe('en')
    expect(I18n.locale).toBe('en')
    expect(i18next.language).toBe('en')
  })

  it('loads Spanish translations for both translation APIs', async () => {
    const translations = {hello: 'Hola'}
    server.use(http.get('/translations/es.json', () => HttpResponse.json(translations)))

    await Translations.up()

    expect(registerTranslations).toHaveBeenCalledWith('es', translations)
    expect(I18n.locale).toBe('es')
    expect(i18next.t('Cancel', {ns: 'ConfirmationDialog'})).toBe('Cancelar')
  })

  it('uses the first Rails locale when LOCALE is absent', async () => {
    fakeENV.setup({
      RAILS_ENVIRONMENT: 'production',
      LOCALES: ['es', 'en'],
      LOCALE_TRANSLATION_FILE: '/translations/es.json',
    })
    server.use(http.get('/translations/es.json', () => HttpResponse.json({hello: 'Hola'})))

    await Translations.up()

    expect(ENV.LOCALE).toBe('es')
    expect(registerTranslations).toHaveBeenCalledWith('es', {hello: 'Hola'})
  })

  it('defaults to English without a Rails locale', async () => {
    fakeENV.setup({RAILS_ENVIRONMENT: 'production'})

    await Translations.up()

    expect(registerTranslations).toHaveBeenCalledWith('en', fallbacks)
  })

  it('uses bundled translations in the test environment', async () => {
    fakeENV.setup({RAILS_ENVIRONMENT: 'test', LOCALE: 'es'})

    await Translations.up()

    expect(registerTranslations).toHaveBeenCalledWith('es', fallbacks)
  })

  it.each([
    ['failed fetch', () => HttpResponse.error()],
    ['null response', () => HttpResponse.json(null)],
    ['non-object response', () => HttpResponse.json('invalid')],
    ['array response', () => HttpResponse.json([])],
  ] as const)('falls back to English on a %s', async (_reason, respond) => {
    server.use(http.get('/translations/es.json', respond))

    await Translations.up()

    expect(registerTranslations).toHaveBeenCalledWith('es', fallbacks)
  })
})
