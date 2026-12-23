/*
 * Copyright (C) 2019 - present Instructure, Inc.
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

/**
 * Match the literal cookie name, decoding only its value.
 * @param {string} cookieName
 * @returns {string | undefined} cookie value
 */
export function getCookie(cookieName) {
  const cookies = document.cookie
  const prefix = `${cookieName}=`
  let start = 0
  while (start < cookies.length) {
    while (cookies[start] === ' ' || cookies[start] === '\t') start++
    const end = cookies.indexOf(';', start)
    if (cookies.startsWith(prefix, start)) {
      return decodeURIComponent(cookies.slice(start + prefix.length, end === -1 ? undefined : end))
    }
    if (end === -1) break
    start = end + 1
  }
  return undefined
}
