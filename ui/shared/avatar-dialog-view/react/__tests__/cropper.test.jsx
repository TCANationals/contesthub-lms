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

import React from 'react'
import {fireEvent, render} from '@testing-library/react'
import Cropper from '../cropper'

describe('CanvasCropper', () => {
  let ref, preview, image, drawImage, encode

  beforeEach(() => {
    vi.stubGlobal(
      'URL',
      class extends URL {
        static createObjectURL = vi.fn(() => 'blob:preview')
        static revokeObjectURL = vi.fn()
      },
    )
    drawImage = vi.fn()
    vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockReturnValue({drawImage, fillRect: vi.fn()})
    encode = vi.spyOn(HTMLCanvasElement.prototype, 'toBlob').mockImplementation((callback, type) => {
      callback(new Blob([], {type}))
    })

    ref = React.createRef()
    preview = render(<Cropper imgFile={new Blob()} width={128} height={128} ref={ref} />)
    image = preview.getByRole('img')
    Object.defineProperties(image, {
      naturalWidth: {value: 400},
      naturalHeight: {value: 200},
    })
  })

  afterEach(() => {
    preview.unmount()
    vi.restoreAllMocks()
    vi.unstubAllGlobals()
  })

  test('centers the initial square in the original image and encodes at avatar size', async () => {
    fireEvent.load(image)
    const blob = await ref.current.crop()
    expect(blob.type).toBe('image/jpeg')
    expect(drawImage).toHaveBeenCalledWith(image, 100, 0, 200, 200, 0, 0, 128, 128)
    expect(encode.mock.contexts[0]).toMatchObject({width: 128, height: 128})
  })

  test('scales keyboard resizing and movement from preview to original pixels', async () => {
    const bounds = {width: 200, height: 100, x: 0, y: 0}
    vi.spyOn(image, 'getBoundingClientRect').mockReturnValue(bounds)
    vi.spyOn(image.parentElement, 'getBoundingClientRect').mockReturnValue(bounds)
    fireEvent.load(image)
    const selection = document.activeElement
    fireEvent.keyDown(selection, {key: 'ArrowLeft', shiftKey: true})
    fireEvent.keyDown(selection, {key: 'ArrowRight'})
    await ref.current.crop()
    expect(drawImage).toHaveBeenCalledWith(image, 102, 0, 198, 198, 0, 0, 128, 128)
  })

  test('rejects saving before load and failed image encoding', async () => {
    await expect(ref.current.crop()).rejects.toThrow()
    fireEvent.load(image)
    encode.mockImplementationOnce(callback => callback(null))
    await expect(ref.current.crop()).rejects.toThrow()
  })

  test('releases the preview when the dialog closes', () => {
    expect(image.src).toBe('blob:preview')
    preview.unmount()
    expect(URL.revokeObjectURL).toHaveBeenCalledWith('blob:preview')
  })
})
