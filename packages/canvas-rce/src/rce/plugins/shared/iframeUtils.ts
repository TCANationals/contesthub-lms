/*
 * Copyright (C) 2025 - present Instructure, Inc.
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

import type {Editor} from 'tinymce'

// Only the script-free Canvas player needs the session origin for private media and tracks.
// Never grant scripts, or exempt an entire host from TinyMCE's iframe sandbox.
export const MEDIA_PLAYER_SANDBOX = 'allow-same-origin'

function isLocalPlayer(src: string | null | undefined) {
  if (!src) return false
  const {origin} = window.location
  const path = src.startsWith(`${origin}/`) ? src.slice(origin.length) : src
  return /^\/(?:media_attachments_iframe\/\d+|media_objects_iframe\/[\w-]+)(?:\?|$)/.test(path)
}

export function setupMediaSandbox(editor: Editor) {
  // Register before the media plugin wraps the parsed iframe in a live preview.
  editor.parser.addNodeFilter('iframe', nodes => {
    for (const node of nodes) {
      if (node.attr('srcdoc') === undefined && isLocalPlayer(node.attr('src'))) {
        node.attr('sandbox', MEDIA_PLAYER_SANDBOX)
      }
    }
  })

  // TinyMCE 8's media serializer reparses the wrapper with a separate parser,
  // resetting sandbox to empty even when the preview already has the right policy.
  editor.on('PostProcess', event => {
    if (!event.content.includes('_iframe/') || !event.content.includes('<iframe')) return
    const template = document.createElement('template')
    template.innerHTML = event.content
    let changed = false
    for (const frame of template.content.querySelectorAll('iframe[src]:not([srcdoc])')) {
      if (
        isLocalPlayer(frame.getAttribute('src')) &&
        frame.getAttribute('sandbox') !== MEDIA_PLAYER_SANDBOX
      ) {
        frame.setAttribute('sandbox', MEDIA_PLAYER_SANDBOX)
        changed = true
      }
    }
    if (changed) event.content = template.innerHTML
  })
}

export function findMediaPlayerIframe(elem: Element | null) {
  if (!elem) return null

  if (elem.tagName === 'IFRAME') {
    // we have the iframe
    return elem
  }
  if (elem.firstElementChild?.tagName === 'IFRAME') {
    // we have the shim tinymce puts around the iframe
    return elem.firstElementChild
  }
  if (elem.classList.contains('mce-shim')) {
    // tinymce puts a <span class='mce-shin'> after the iframe (since v5, I think)
    const prevSibling = elem.previousSibling
    if (prevSibling && 'tagName' in prevSibling && (prevSibling as Element).tagName === 'IFRAME') {
      return prevSibling as HTMLIFrameElement
    }
  }
  return null
}
