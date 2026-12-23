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

import axios from 'axios'
import {HttpResponse, http} from 'msw'
import {setupServer} from 'msw/node'
import {vi} from 'vitest'
import saveMediaRecording from '../saveMediaRecording'

const server = setupServer()
beforeAll(() => server.listen({onUnhandledRequest: 'error'}))
afterEach(() => server.resetHandlers())
afterAll(() => server.close())

it('posts a recording to authenticated local file endpoints', async () => {
  const clip = new File(['capture'], 'clip.webm', {type: 'video/webm'})
  const done = vi.fn()
  // Inspect the browser FormData before jsdom's XMLHttpRequest serializes the File.
  const posts = []
  const previous = axios.defaults.adapter
  axios.defaults.adapter = async config => {
    posts.push(config)
    const data = posts.length === 1
      ? {upload_url: '/files_api', file_param: 'file', upload_params: {token: 'signed'}}
      : {id: 17, media_entry_id: 'm-recording', 'content-type': 'video/webm'}
    return {data, status: 200, config, headers: {}}
  }
  try {
    await saveMediaRecording(clip, {}, done)
  } finally {
    axios.defaults.adapter = previous
  }
  expect(posts.map(({method, url}) => [method, url])).toEqual([
    ['post', '/api/v1/users/self/files'], ['post', '/files_api'],
  ])
  expect(JSON.parse(posts[0].data)).toMatchObject({content_type: 'video/webm', size: clip.size})
  expect(posts[1].data.get('token')).toBe('signed')
  expect(posts[1].data.get('file').name).toBe('clip.webm')
  expect(done).toHaveBeenCalledWith(null, expect.objectContaining({
    mediaObject: expect.objectContaining({embedded_iframe_url: '/media_attachments_iframe/17'}),
  }))
})

it('rejects a preflight pointing outside local file storage', async () => {
  server.use(http.post('/api/v1/courses/2/files', () => HttpResponse.json({
    upload_url: 'https://example.org/files_api', upload_params: {}, file_param: 'file',
  })))
  const done = vi.fn()
  const clip = new File(['clip'], 'audio.webm', {type: 'audio/webm'})
  await saveMediaRecording(clip, {contextType: 'course', contextId: 2}, done)
  expect(done).toHaveBeenCalledWith(expect.objectContaining({message: 'Expected a local file upload endpoint'}), {uploadedFile: clip})
})
