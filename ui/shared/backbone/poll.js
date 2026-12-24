//
// Copyright (C) 2014 - present Instructure, Inc.
//
// This file is part of Canvas.
//
// Canvas is free software: you can redistribute it and/or modify it under
// the terms of the GNU Affero General Public License as published by the Free
// Software Foundation, version 3 of the License.
//
// Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
// WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
// A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
// details.
//
// You should have received a copy of the GNU Affero General Public License along
// with this program. If not, see <http://www.gnu.org/licenses/>.

// Schedule the next fetch only after the previous request finishes.
export default function poll(interval, fetchUpdate) {
  let timer
  let stopped = false

  function next() {
    if (!stopped) timer = setTimeout(fetchUpdate, interval, next, stop)
  }

  function stop() {
    stopped = true
    clearTimeout(timer)
    window.removeEventListener('beforeunload', stop)
  }

  window.addEventListener('beforeunload', stop)
  next()
  return stop
}
