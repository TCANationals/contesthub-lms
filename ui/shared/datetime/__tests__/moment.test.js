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

import moment from 'moment'
import es_ES from 'timezone/es_ES'
import {format} from '@instructure/moment-utils'
import {up, down} from '../configureDateTime'

describe('moment date formatting', () => {
  const initialLocale = moment.locale()
  const originalEnv = window.ENV
  const originalData = window.__PRELOADED_TIMEZONE_DATA__

  afterEach(() => {
    down()
    moment.locale(initialLocale)
    window.ENV = originalEnv
    window.__PRELOADED_TIMEZONE_DATA__ = originalData
  })

  it.each([
    ['es', 'es_ES', 'agosto'],
    ['en', 'en_US', 'August'],
  ])('uses the same month name for Moment and timezone in %s', async (locale, bigeasy, month) => {
    // The Spanish module sets Moment's global locale when loaded.
    if (locale === 'es') await import('moment/locale/es')
    window.ENV = {LOCALE: locale, BIGEASY_LOCALE: bigeasy, MOMENT_LOCALE: locale}
    window.__PRELOADED_TIMEZONE_DATA__ = {es_ES}
    up()

    const date = new Date('2025-08-03T12:00:00Z')
    expect(moment.utc(date).locale(locale).format('MMMM')).toBe(month)
    expect(format(date, '%B')).toBe(month)
  })
})
