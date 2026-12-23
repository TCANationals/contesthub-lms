/*
 * Copyright (C) 2018 - present Instructure, Inc.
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

import normalizeLocale from '../../src/rce/normalizeLocale'

describe('normalizeLocale', () => {
  it("returns 'en' for null/undefined", () => {
    expect(normalizeLocale(null)).toEqual('en')
    expect(normalizeLocale(undefined)).toEqual('en')
  })

  it.each(['en-US', 'en_GB', 'en-GB-x-ukhe', 'he-IL', 'fa', 'zh-HK'])(
    'uses US English for %s',
    locale => expect(normalizeLocale(locale)).toEqual('en'),
  )

  it.each(['es', 'es-MX', 'es_419', 'ES-ES', 'es-x-custom'])(
    'uses Latin American Spanish for %s',
    locale => expect(normalizeLocale(locale)).toEqual('es'),
  )

  it('otherwise just return en', () => {
    expect(normalizeLocale('some-locale')).toEqual('en')
  })
})
