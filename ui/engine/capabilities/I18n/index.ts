/*
 * Copyright (C) 2022 - present Instructure, Inc.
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

import IntlPolyfills from '../IntlPolyfills'
import type {Capability} from '../../lifecycle'
import {oncePerPage} from '../../lifecycle'
import canvasI18n, {registerTranslations} from '@canvas/i18n'
import {initI18next, loadI18nextTranslations} from '@canvas/i18next'
import doFetchApi from '@canvas/do-fetch-api-effect'
import fallbacks from 'translations/en.json'

declare const ENV: {
  RAILS_ENVIRONMENT: 'development' | 'test' | 'production'
  LOCALE?: string
  readonly LOCALE_TRANSLATION_FILE: string
  readonly LOCALES: string[]
  readonly MOMENT_LOCALE: string
  [propName: string]: unknown
}

// Load the date dictionary alongside translations, before the date parser starts.
const MomentLocale: Capability = {
  up: oncePerPage('moment-locale', async () => {
    if (ENV.MOMENT_LOCALE === 'es') {
      // Importing this statically would switch Moment to Spanish on English pages.
      // @ts-expect-error Moment's locale modules have no type declarations.
      await import(/* webpackChunkName: "moment/locale/es" */ 'moment/locale/es')
    }
  }),
  requires: [],
}

const Translations: Capability = {
  up: oncePerPage('translations', async () => {
    const locale = (ENV.LOCALE || ENV.LOCALES?.[0]) === 'es' ? 'es' : 'en'
    ENV.LOCALE = locale
    canvasI18n.locale = locale
    initI18next(locale)

    if (ENV.RAILS_ENVIRONMENT === 'test' || locale === 'en') {
      registerTranslations(locale, fallbacks)
    } else {
      try {
        // This file should have already been put as a preload tag in <head>
        // so this request will typically resolve almost immediately.
        const {json} = await doFetchApi({
          path: ENV.LOCALE_TRANSLATION_FILE,
          includeCSRFToken: false,
        })
        if (typeof json !== 'object' || json === null || Array.isArray(json)) {
          throw new TypeError('Invalid translation dictionary')
        }
        registerTranslations(locale, json)
        try {
          // Only Spanish pages need this namespace bundle.
          const i18nextModule = await import(
            /* webpackChunkName: "i18next-es" */
            '@instructure/translations/lib/canvas-lms/es.json'
          )
          loadI18nextTranslations(locale, i18nextModule.default)
        } catch {
          console.warn(`[i18next] No translations for locale "${locale}" — using English fallback`)
        }
      } catch {
        registerTranslations(locale, fallbacks)

        console.error(
          `CAUTION could not load translations for "${ENV.LOCALE}", falling back to US English`,
        )
      }
    }
  }),
  requires: [],
}

const I18n: Capability = {
  up: () => {},
  requires: [IntlPolyfills, Translations, MomentLocale],
}

export {I18n, Translations}
