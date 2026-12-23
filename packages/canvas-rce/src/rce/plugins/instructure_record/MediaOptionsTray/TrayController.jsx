/*
 * Copyright (C) 2011 - present Instructure, Inc.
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
import ReactDOM from 'react-dom'
import {AUDIO_PLAYER_SIZE as audioSize} from '@instructure/canvas-media'
import bridge from '../../../../bridge'
import {asAudioElement, asVideoElement} from '../../shared/ContentSelection'
import {findMediaPlayerIframe} from '../../shared/iframeUtils'
import MediaOptionsTray from '.'

export const videoDefaultSize = () => ({height: '300px', width: '480px'})
export const AUDIO_PLAYER_SIZE = {width: audioSize.width + 'px', height: audioSize.height + 'px'}

export default class TrayController {
  showTrayForEditor(editor, audio = false) {
    const frame = findMediaPlayerIframe(editor.selection.getNode())
    const options = audio ? asAudioElement(frame) : asVideoElement(frame)
    if (!frame || !options) return
    if (this.editor) this.hideTrayForEditor(this.editor)
    if (bridge.focusedEditor) bridge.hideTrays()
    this.editor = editor
    this.container = document.body.appendChild(document.createElement('div'))
    const save = ({titleText, appliedWidth, appliedHeight, asLink}) => {
      const shim = frame.parentElement
      if (asLink) {
        const link = document.createElement('a')
        link.href = options.attachmentId ? '/media_attachments_iframe/' + options.attachmentId : '/media_objects_iframe/' + options.id
        link.textContent = titleText
        editor.dom.replace(link, shim)
        editor.selection.select(link)
      } else {
        const style = {width: appliedWidth + 'px', height: appliedHeight + 'px'}
        editor.dom.setStyles(shim, style)
        editor.dom.setStyles(frame, style)
        editor.dom.setAttrib(shim, 'data-mce-p-title', titleText)
        editor.dom.setAttrib(frame, 'title', titleText)
        editor.dispatch('ObjectResized', {target: frame, width: appliedWidth, height: appliedHeight})
        editor.selection.select(frame)
        frame.contentWindow?.location.reload()
      }
      this.hideTrayForEditor(editor)
    }
    ReactDOM.render(<MediaOptionsTray options={options} audio={audio} onDismiss={() => this.hideTrayForEditor(editor)} onSave={save} />, this.container)
  }

  hideTrayForEditor(editor) {
    if (editor !== this.editor) return
    ReactDOM.unmountComponentAtNode(this.container)
    this.container.remove()
    this.editor = null
    bridge.focusActiveEditor(false)
  }
}
