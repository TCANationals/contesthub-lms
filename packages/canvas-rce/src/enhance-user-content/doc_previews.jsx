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

import React from 'react'
import {createRoot} from 'react-dom/client'
import formatMessage from '../format-message'
import {Spinner} from '@instructure/ui-spinner'
import {getData, setData} from './jqueryish_funcs'
import {defaultFetchOptions} from '../rce/plugins/shared/do-fetch-api-effect/defaultFetchOptions'

// Show a loading spinner
// The typical use is to show the spinner next to a canvas file link
// while the inline preview is loading. It's also used when previewing
// student submitted files in speedgrader, in which case $link is really
// the div containing the preview iframe. We handle these 2 cases by
// telling the function to put the spinner adjacent to $link,
// or to put it in the center of the preview container.
//
// $link: the DOM node that serves as the reference for locating the spinner
// position: one of 'adjacent' or 'centered'
export function showLoadingImage($link, position = 'adjacent') {
  const dir = ($link && window.getComputedStyle($link).direction) || 'ltr'
  const boundingBox = $link.getBoundingClientRect()
  const offsetLeft =
    boundingBox.left +
    (position === 'adjacent' ? (dir === 'ltr' ? boundingBox.width : -24) : boundingBox.width / 2)
  $link.style.marginInlineEnd = '28px'
  const imageMarginInlineStart = position === 'adjacent' ? '5px' : '-12px'
  const imageMarginTop = position === 'adjacent' ? 0 : '-12px'
  const zIndex = parseInt($link.style.zIndex || 0, 10) + 1
  const $imageHolder = document.createElement('div')
  $imageHolder.setAttribute('class', 'loading_image_holder')
  const list = getData($link, 'loading_images') || []
  list.push($imageHolder)
  setData($link, 'loading_images', list)

  if (!$link.style.position || $link.style.position === 'static') {
    const top = `${
      boundingBox.top + window.scrollY + (position === 'adjacent' ? 0 : boundingBox.height / 2)
    }px`
    const left = `${offsetLeft}px`

    $imageHolder.setAttribute(
      'style',
      `z-index: ${zIndex}; position: absolute; top: ${top}; left: ${left}; margin-inline-start: ${imageMarginInlineStart}; margin-top: ${imageMarginTop}`,
    )
    document.body.appendChild($imageHolder)
  } else {
    const top = `${position === 'adjacent' ? 0 : boundingBox.height / 2}px`
    const left = `${offsetLeft}px`
    $imageHolder.setAttribute(
      'style',
      `z-index:${zIndex}; position: absolute; top: ${top}; left: ${left}; margin-inline-start:${imageMarginInlineStart}; margin-top: ${imageMarginTop}`,
    )
    $link.appendChild($imageHolder)
  }
  const root = createRoot($imageHolder)
  root.render(<Spinner size="x-small" renderTitle={formatMessage('Loading')} />)
  return $link
}

export function removeLoadingImage($link) {
  $link.querySelector('.loading_image')?.remove()
  const list = getData($link, 'loading_images') || []
  list.forEach(item => {
    if (item) {
      const root = item._reactRoot
      if (root) {
        root.unmount()
      }
      item.remove()
    }
  })
  setData($link, 'loading_images', null)
  $link.style.marginInlineEnd = ''
  return $link
}

export function loadDocPreview($container, options) {
  const opts = {
    width: '100%',
    height: '400px',
    ...getData($container),
    ...options,
  }

  if (!$container) return // an issue in specs

  if (!($container instanceof HTMLElement)) {
    throw new Error('loadDocPreview requires a DOM element as first argument')
  }

  function tellAppIViewedThisInline() {
    // if I have a url to ping back to the app that I viewed this file inline, ping it.
    if (/^\/(?:assignments|courses|users|groups)\/[\d~]+\/files\/[\d~]+\/inline_view$/.test(opts.attachment_view_inline_ping_url)) {
      fetch(opts.attachment_view_inline_ping_url, {
        ...defaultFetchOptions(),
        method: 'POST',
        mode: 'same-origin',
        redirect: 'error',
      })
    }
  }

  const iframeAriaLabel = opts.attachment_name
    ? formatMessage('File preview for {fileName}', {fileName: opts.attachment_name})
    : formatMessage('File preview')

  const previewPath = /^\/private_documents\/(?:\d+~)?\d+(?:\?(?:attempt|submission_id)=[\d~]+(?:&(?:attempt|submission_id)=[\d~]+)?)?$/
  if (previewPath.test(opts.document_preview_url)) {
    const previewWrapper = document.createElement('div')
    previewWrapper.setAttribute(
      'style',
      'overflow: auto; resize: vertical; border: 1px solid transparent; height: 100%;',
    )
    $container.appendChild(previewWrapper)

    const minHeight = opts.iframe_min_height !== undefined ? opts.iframe_min_height : '800px'
    const iframe = document.createElement('iframe')

    iframe.addEventListener('load', () => {
      tellAppIViewedThisInline()
      if (typeof opts.ready === 'function') opts.ready()
    })
    iframe.setAttribute('aria-label', iframeAriaLabel)
    iframe.setAttribute('src', opts.document_preview_url)
    iframe.setAttribute('width', opts.width)
    iframe.setAttribute('allowfullscreen', '1')
    iframe.setAttribute('style', `border: 0; overflow: auto; height: 99%; min-height: ${minHeight}`)
    iframe.id = opts.id
    previewWrapper.appendChild(iframe)
  } else {
    // else fall back with a message that the document can't be viewed inline
    const paragraph = document.createElement('p')
    if (opts.attachment_preview_processing) {
      paragraph.textContent = formatMessage(
        'The document preview is currently being processed. Please try again later.',
      )
    } else {
      paragraph.textContent = formatMessage('This document cannot be displayed within Canvas.')
    }
    $container.replaceChildren()
    $container.appendChild(paragraph)
  }
}
