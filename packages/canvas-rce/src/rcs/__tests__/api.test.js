/*
 * Copyright (C) 2021 - present Instructure, Inc.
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

import fetchMock from 'fetch-mock'
import RceApiSource from '../api'

let apiSource

beforeEach(() => {
  apiSource = new RceApiSource({
    jwt: 'theJWT',
    refreshToken: callback => {
      callback('freshJWT')
    },
    alertFunc: jest.fn(),
  })

  apiSource.fetchPage = jest.fn()

  fetchMock.mock('/api/session', '{}')
})

afterEach(() => {
  fetchMock.restore()
})

describe('fetchImages()', () => {
  let props
  const standardProps = {
    contextType: 'course',
    images: {
      course: {},
    },
    sortBy: 'date',
  }

  const subject = () => apiSource.fetchImages(props)

  beforeEach(() => {
    apiSource.hasSession = true
    fetchMock.mock(/\/api\/documents*/, '{"files": []}')
  })

  describe('with "category" set', () => {
    props = {
      category: 'uncategorized',
      ...standardProps,
    }
  })

  it('sends the category', async () => {
    await subject()
    expect(
      fetchMock.called(
        '/api/documents?contextType=course&contextId=undefined&content_types=image&sort=undefined&order=undefined&category=uncategorized',
      ),
    ).toEqual(true)
  })
})

describe('fetchFilesForFolder()', () => {
  let apiProps

  const subject = () => apiSource.fetchFilesForFolder(apiProps)

  beforeEach(() => {
    apiProps = {host: 'test.com', jwt: 'asd.asdf.asdf', filesUrl: '/api/files'}
    fetchMock.mock('/api/files', '{"files": []}')
  })

  it('fetches folder files without query params if none supplied in props', async () => {
    apiProps = {...apiProps}
    await subject()
    expect(apiSource.fetchPage).toHaveBeenCalledWith('/api/files', 'theJWT')
  })

  it('fetches folder files using the per_page query param', async () => {
    apiProps = {...apiProps, perPage: 5}
    await subject()
    expect(apiSource.fetchPage).toHaveBeenCalledWith('/api/files?per_page=5', 'theJWT')
  })

  it('fetches folder files using the encoded searchString query param', async () => {
    apiProps = {...apiProps, perPage: 5, searchString: 'an awesome file'}
    const encodedSearchString = encodeURIComponent(apiProps.searchString)
    await subject()
    expect(apiSource.fetchPage).toHaveBeenCalledWith(
      `/api/files?per_page=5&search_term=${encodedSearchString}`,
      'theJWT',
    )
  })
})

describe('fetchMedia', () => {
  it('uses the same-origin attachment API and treats next links only as page numbers', async () => {
    fetchMock.get('begin:/api/v1/courses/1/media_attachments?', {
      body: [{id: '42', content_type: 'video/mp4'}],
      headers: {Link: '<https://example.org/elsewhere?page=2>; rel="next"'},
    })
    const result = await apiSource.fetchMedia({contextType: 'course', contextId: 1, media: {course: {}}})
    expect(result.files[0].id).toBe('42')
    expect(result.bookmark).toBe('2')
  })
})
