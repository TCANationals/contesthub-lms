/*
 * Copyright (C) 2016 - present Instructure, Inc.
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

import React, {forwardRef, useEffect, useImperativeHandle, useRef, useState} from 'react'
import {useScope as createI18nScope} from '@canvas/i18n'
import ReactCrop, {
  centerCrop,
  containCrop,
  convertToPercentCrop,
  convertToPixelCrop,
  makeAspectCrop,
  nudgeCrop,
} from 'react-image-crop'
import 'react-image-crop/dist/ReactCrop.css'

const I18n = createI18nScope('profile')
const MIN_SIZE = 16

const CanvasCropper = forwardRef(function CanvasCropper(
  {imgFile, width = 270, height = 270, onImageLoaded},
  ref,
) {
  const image = useRef(null)
  const wrapper = useRef(null)
  const [selection, setSelection] = useState()
  const aspect = width / height
  const hasSelection = Boolean(selection)

  useEffect(() => {
    setSelection(undefined)
    if (!imgFile) return
    const url = URL.createObjectURL(imgFile)
    image.current.src = url
    return () => URL.revokeObjectURL(url)
  }, [imgFile])

  useEffect(() => {
    if (hasSelection) wrapper.current.querySelector('.ReactCrop__crop-selection').focus()
  }, [hasSelection])

  function imageLoaded({currentTarget: img}) {
    const {naturalWidth: w, naturalHeight: h} = img
    const crop = makeAspectCrop({unit: '%', width: 100}, aspect, w, h)
    setSelection(centerCrop(crop, w, h))
    onImageLoaded?.(img)
  }

  // Canvas documents Shift+arrows on the selection as a resize shortcut.
  function resize(event) {
    if (!event.shiftKey || !event.key.startsWith('Arrow')) return
    if (!event.target.matches('.ReactCrop__crop-selection')) return
    event.preventDefault()
    event.stopPropagation()
    const {width: w, height: h} = image.current.getBoundingClientRect()
    const crop = convertToPixelCrop(selection, w, h)
    const next = nudgeCrop(crop, event.key, 1, 'se')
    const bounded = containCrop(next, aspect, 'se', w, h, MIN_SIZE, MIN_SIZE)
    setSelection(convertToPercentCrop(bounded, w, h))
  }

  useImperativeHandle(ref, () => ({
    async crop() {
      if (!selection) throw new Error(I18n.t('The picture is not ready to crop.'))
      const img = image.current
      const crop = convertToPixelCrop(selection, img.naturalWidth, img.naturalHeight)
      const canvas = document.createElement('canvas')
      canvas.width = width
      canvas.height = height
      const context = canvas.getContext('2d')
      // Profile uploads reserve profile.jpg. Flatten transparent pixels onto
      // white before encoding so they don't become black in the JPEG.
      context.fillStyle = '#fff'
      context.fillRect(0, 0, width, height)
      context.drawImage(img, crop.x, crop.y, crop.width, crop.height, 0, 0, width, height)
      return new Promise((resolve, reject) => {
        canvas.toBlob(blob => {
          if (blob) resolve(blob)
          else reject(new Error(I18n.t('Failed to crop picture.')))
        }, 'image/jpeg')
      })
    },
  }))

  return (
    <div className="CanvasCropper" ref={wrapper} onKeyDownCapture={resize}>
      {imgFile && (
        <ReactCrop
          aspect={aspect}
          circularCrop
          keepSelection
          minWidth={MIN_SIZE}
          minHeight={MIN_SIZE}
          crop={selection}
          onChange={(_pixels, percent) => setSelection(percent)}
        >
          <img ref={image} alt={I18n.t('Profile picture preview')} onLoad={imageLoaded} />
        </ReactCrop>
      )}
    </div>
  )
})

export default CanvasCropper
