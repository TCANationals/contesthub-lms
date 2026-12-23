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

import formatMessage from '../format-message'
import {showFlashAlert} from '../common/FlashAlert'
import {loadDocPreview, removeLoadingImage, showLoadingImage} from './doc_previews'
import {show} from './jqueryish_funcs'
import psl from 'psl'

export function getTld(hostname) {
  hostname = (hostname || '').split(':')[0]
  if (hostname.includes('inseng.test')) {
    const parts = hostname.split('.')
    return parts.slice(-3).join('.')
  }

  const parsed = psl.parse(hostname)
  return parsed.domain || hostname
}

export function isExternalLink(element, canvasOrigin = window.location.origin) {
  let canvasHost
  try {
    canvasHost = new URL(canvasOrigin).hostname
  } catch (_ex) {
    canvasHost = window.location.hostname
  }
  const href = element.getAttribute('href')
  // if a browser doesnt support <a>.hostname then just dont mark anything as external, better to not get false positives.
  return !!(
    href &&
    href.length &&
    !href.match(/^(mailto\:|javascript\:)/) &&
    element.hostname &&
    getTld(element.hostname) !== getTld(canvasHost)
  )
}

export function showFilePreview(event, opts = {}) {
  event.stopPropagation()

  const {canvasOrigin} = {...opts}
  let target = null
  if (event.target?.href) {
    target = event.target
  } else if (event.currentTarget?.href) {
    target = event.currentTarget
  } else {
    return
  }

  if (target.classList.contains('no_preview')) {
    return
  }
  if (
    target.classList.contains('inline_disabled') ||
    target.classList.contains('preview_in_overlay')
  ) {
    showFilePreviewInOverlay(event, canvasOrigin)
  } else {
    showFilePreviewInline(event)
  }
}

function localFileId(link) {
  if (link?.origin !== window.location.origin) return null
  const path = /^\/(?:(?:courses|users|groups|assignments|assessment_questions)\/[\d~]+\/)?files\/((?:\d+~)?\d+)(?:\/(?:download|preview))?$/
  return link.pathname.match(path)?.[1]
}

export function showFilePreviewInOverlay(event, canvasOrigin) {
  let target = null
  if (event.target?.href) {
    target = event.target
  } else if (event.currentTarget?.href) {
    target = event.currentTarget
  }
  const file_id = localFileId(target)
  if (file_id) {
    if (event.ctrlKey || event.altKey || event.metaKey || event.shiftKey) {
      // if any modifier keys are pressed, do the browser default thing
      return
    }
    event.preventDefault()
    const url = new URL(target.href)
    const verifier = url?.searchParams.get('verifier')
    const location = url.searchParams.get('location')
    const params = {subject: 'preview_file', file_id}
    if (verifier) params.verifier = verifier
    if (location) {
      params.location = location
    }
    // TODO:
    // 1. what window should we be using
    // 2. is that the right origin?
    // 3. this is temporary until we can decouple the file previewer from canvas
    window.top.postMessage(params, canvasOrigin)
  }
}

export function showFilePreviewInline(event) {
  if (event.ctrlKey || event.altKey || event.metaKey || event.shiftKey) {
    // if any modifier keys are pressed, do the browser default thing
    return
  }
  const $link = event.currentTarget || event.target
  if (!localFileId($link)) return
  const url = new URL($link.href)
  event.preventDefault()
  if ($link.getAttribute('aria-expanded') === 'true') {
    // close the preview by clicking the "Minimize File Preview" link
    const $preview = document.getElementById($link.getAttribute('aria-controls'))
    $preview.querySelector('.hide_file_preview_link').click()
    return
  }
  showLoadingImage($link)
  const metadata = new URL(url.pathname.replace(/\/(download|preview)$/, ''), window.location.origin)
  for (const key of ['verifier', 'location']) {
    if (url.searchParams.has(key)) metadata.searchParams.set(key, url.searchParams.get(key))
  }
  fetch(metadata.href, {
    headers: {Accept: 'application/json'},
    redirect: 'error',
  })
    .then(response => {
      if (!response.ok) throw new Error(`${response.status}: ${response.statusText}`)
      return response
    })
    .then(response => response.json())
    .then(data => {
      const attachment = data && data.attachment
      removeLoadingImage($link)

      if (attachment?.document_preview_url) {
        $link.setAttribute('aria-expanded', 'true')

        const $div = document.querySelector(`[id="${$link.getAttribute('aria-controls')}"]`)
        $div.style.display = 'block'
        loadDocPreview($div, {
          document_preview_url: attachment.document_preview_url,
          mimeType: attachment.content_type,
          attachment_preview_processing:
            attachment.workflow_state === 'pending_upload' ||
            attachment.workflow_state === 'processing',
          attachment_name: attachment.display_name,
        })
        const $minimizeLink = document.createElement('a')
        $minimizeLink.setAttribute('href', '#')
        $minimizeLink.setAttribute('style', 'font-size: 0.8em;')
        $minimizeLink.setAttribute('class', 'hide_file_preview_link')
        $minimizeLink.textContent = formatMessage('Minimize File Preview')
        $minimizeLink.addEventListener('click', event2 => {
          event2.preventDefault()
          resetInlinePreview($link, $div)
        })
        $div.prepend($minimizeLink)
        if (Object.prototype.hasOwnProperty.call(event, 'originalEvent')) {
          // Only focus this link if the open preview link was initiated by a real browser event
          // If it was triggered by our auto_open stuff it shouldn't focus here.
          $minimizeLink.focus()
        }
      }
    })
    .catch(ex => {
      showFlashAlert({
        message: formatMessage('Failed getting file contents'),
        type: 'error',
      })

      console.error(ex)
      resetInlinePreview($link)

      removeLoadingImage($link)
    })
}

function resetInlinePreview($link, $previewContainer) {
  $link.setAttribute('aria-expanded', 'false')
  show($link)
  $link.focus()
  if ($previewContainer) {
    $previewContainer.innerHTML = ''
    $previewContainer.style.display = 'none'
  }
}
