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

import $ from 'jquery'
import {USER_GROUPS_QUERY} from '@canvas/assignments/graphql/student/Queries'
import FileUpload from '../FileUpload'
import {act, fireEvent, render, screen} from '@testing-library/react'
import {mockAssignmentAndSubmission, mockQuery} from '@canvas/assignments/graphql/studentMocks'
import {MockedProvider} from '@apollo/client/testing'
import React, {createRef} from 'react'

async function createGraphqlMocks(overrides = {}) {
  const userGroupOverrides = [{Node: () => ({__typename: 'User'})}]
  userGroupOverrides.push(overrides)

  const userGroupsResult = await mockQuery(USER_GROUPS_QUERY, userGroupOverrides, {userID: '1'})
  return [
    {
      request: {
        query: USER_GROUPS_QUERY,
        variables: {userID: '1'},
      },
      result: userGroupsResult,
    },
  ]
}

async function makeProps(overrides) {
  const assignmentAndSubmission = await mockAssignmentAndSubmission(overrides)
  const props = {
    ...assignmentAndSubmission,

    // Make these return a promise that will resolve
    onCanvasFileRequested: vi.fn(),
    onUploadRequested: vi.fn(),
    filesToUpload: [],
    uploadingFiles: false,
    focusOnInit: false,
    submitButtonRef: createRef(),
  }
  return props
}

describe('FileUpload - native recordings', () => {
  const restore = []

  function replaceProperty(target, key, value) {
    const original = Object.getOwnPropertyDescriptor(target, key)
    Object.defineProperty(target, key, {configurable: true, writable: true, value})
    restore.push(() => {
      if (original) Object.defineProperty(target, key, original)
      else delete target[key]
    })
  }
  let getUserMedia
  let tracks
  let recorder

  beforeEach(() => {
    tracks = [{stop: vi.fn()}, {stop: vi.fn()}]
    getUserMedia = vi.fn().mockResolvedValue({getTracks: () => tracks})
    replaceProperty(navigator, 'mediaDevices', {getUserMedia})
    replaceProperty(
      window,
      'URL',
      class extends URL {
        static createObjectURL = vi.fn(() => 'blob:preview')
        static revokeObjectURL = vi.fn()
      },
    )
    replaceProperty(
      window,
      'MediaRecorder',
      class {
        static isTypeSupported = type => ['audio/mp4', 'video/webm'].includes(type)
        state = 'inactive'

        constructor(stream, {mimeType}) {
          recorder = this
          this.mimeType = mimeType
        }

        start() {
          this.state = 'recording'
        }

        stop() {
          this.state = 'inactive'
          queueMicrotask(() => {
            const data = new Blob(['clip'], {type: `${this.mimeType};codecs=opus`})
            this.ondataavailable?.({data})
            this.onstop?.()
          })
        }
      },
    )
  })

  afterEach(() => {
    while (restore.length) restore.pop()()
  })

  async function showUpload(allowedExtensions = []) {
    const props = await makeProps({Assignment: {allowedExtensions}})
    const mocks = await createGraphqlMocks()
    const {unmount} = render(
      <MockedProvider mocks={mocks}>
        <FileUpload {...props} />
      </MockedProvider>,
    )
    return {onUpload: props.onUploadRequested, unmount}
  }

  async function click(name) {
    fireEvent.click(await screen.findByRole('button', {name}))
  }

  it('only offers supported assignment-approved formats', async () => {
    await showUpload(['png', 'mp3'])
    expect(screen.getByRole('button', {name: /Webcam Photo/})).toBeInTheDocument()
    expect(screen.queryByRole('button', {name: /Record Audio|Record Video/})).toBeNull()
  })

  it.each([
    ['Audio', 'M4A', 'audio/mp4', false],
    ['Video', 'webm', 'video/webm', true],
  ])('reviews and uploads %s through the submission file handler', async (kind, ext, type, video) => {
    const {onUpload} = await showUpload([ext])
    await click(new RegExp(`Record ${kind}`))
    expect(getUserMedia).not.toHaveBeenCalled()
    await click('Start recording')
    await click('Stop recording')
    const player = await screen.findByLabelText(`${kind} recording preview`)
    expect(player).toHaveAttribute('controls')
    expect(player).toHaveAttribute('src', 'blob:preview')
    expect(getUserMedia).toHaveBeenCalledWith({audio: true, video})
    tracks.forEach(track => expect(track.stop).toHaveBeenCalledTimes(1))
    expect(onUpload).not.toHaveBeenCalled()

    await click('Record again')
    expect(URL.revokeObjectURL).toHaveBeenCalledWith('blob:preview')
    await click('Stop recording')
    await click('Upload recording')
    expect(onUpload).toHaveBeenCalledTimes(1)
    const [{files}] = onUpload.mock.calls[0]
    expect(files[0]).toBeInstanceOf(File)
    expect(files[0].type).toBe(type)
    expect(files[0].name.endsWith(`.${ext.toLowerCase()}`)).toBe(true)
    expect(files[0].size).toBe(4)
    expect(URL.revokeObjectURL).toHaveBeenCalledTimes(2)
  })

  it('discards a live recording on cancel', async () => {
    const {onUpload} = await showUpload()
    await click(/Record Video/)
    await click('Start recording')
    await screen.findByText('Recording in progress')
    await click('Cancel')
    expect(recorder.state).toBe('inactive')
    tracks.forEach(track => expect(track.stop).toHaveBeenCalledTimes(1))
    expect(URL.createObjectURL).not.toHaveBeenCalled()
    expect(onUpload).not.toHaveBeenCalled()
  })

  it('releases a stream granted after dismissal', async () => {
    let grant
    getUserMedia.mockReturnValueOnce(
      new Promise(resolve => {
        grant = resolve
      }),
    )
    const {unmount} = await showUpload()
    await click(/Record Video/)
    await click('Start recording')
    unmount()
    await act(async () => grant({getTracks: () => tracks}))
    tracks.forEach(track => expect(track.stop).toHaveBeenCalledTimes(1))
  })

  it('releases both devices after an encoder failure and allows retry', async () => {
    await showUpload()
    await click(/Record Video/)
    await click('Start recording')
    await screen.findByText('Recording in progress')
    act(() => recorder.onerror())
    expect(await screen.findByText(/Recording failed/)).toBeInTheDocument()
    tracks.forEach(track => expect(track.stop).toHaveBeenCalledTimes(1))
    await click('Start recording')
    expect(await screen.findByText('Recording in progress')).toBeInTheDocument()
  })
})

describe('FileUpload - Webcam photo upload', () => {
  beforeAll(() => {
    $('body').append('<div role="alert" id="flash_screenreader_holder" />')
  })

  it('is available when the assignment has no file extension restrictions', async () => {
    const mocks = await createGraphqlMocks()
    const props = await makeProps()

    const {findByRole} = render(
      <MockedProvider mocks={mocks}>
        <FileUpload {...props} />
      </MockedProvider>,
    )
    expect(await findByRole('button', {name: /Webcam/})).toBeInTheDocument()
  })

  it('is available when the assignment allows PNG files', async () => {
    const mocks = await createGraphqlMocks()
    const props = await makeProps({
      Assignment: {allowedExtensions: ['jpg', 'png']},
    })

    const {findByRole} = render(
      <MockedProvider mocks={mocks}>
        <FileUpload {...props} />
      </MockedProvider>,
    )
    expect(await findByRole('button', {name: /Webcam/})).toBeInTheDocument()
  })

  it('is not available when the assignment does not allow PNG files', async () => {
    const mocks = await createGraphqlMocks()
    const props = await makeProps({
      Assignment: {allowedExtensions: ['xls']},
    })

    const {queryByRole} = render(
      <MockedProvider mocks={mocks}>
        <FileUpload {...props} />
      </MockedProvider>,
    )
    expect(queryByRole('button', {name: /Webcam/})).not.toBeInTheDocument()
  })
})
