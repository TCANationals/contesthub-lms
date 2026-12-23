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

import React, {useEffect, useState} from 'react'
import {Button, CloseButton} from '@instructure/ui-buttons'
import {Heading} from '@instructure/ui-heading'
import {TextInput} from '@instructure/ui-text-input'
import {Tray} from '@instructure/ui-tray'
import {View} from '@instructure/ui-view'
import {ClosedCaptionPanel, CONSTANTS, saveClosedCaptions, saveClosedCaptionsForAttachment} from '@instructure/canvas-media'
import Bridge from '../../../../bridge'
import formatMessage from '../../../../format-message'
import {instuiPopupMountNodeFn} from '../../../../util/fullscreenHelpers'
import {defaultFetchOptions} from '../../shared/do-fetch-api-effect/defaultFetchOptions'

export default function MediaOptionsTray({options, audio = false, forBlockEditor = false, onDismiss, onSave}) {
  const {id, attachmentId} = options
  const [title, setTitle] = useState(options.titleText || '')
  const [width, setWidth] = useState(Math.round(options.appliedWidth || options.containerDimensions?.width || 480))
  const [height, setHeight] = useState(Math.round(options.appliedHeight || options.containerDimensions?.height || (audio ? 54 : 300)))
  const [asLink, setAsLink] = useState(false)
  const [subtitles, setSubtitles] = useState([])
  const [modified, setModified] = useState(false)
  const [media, setMedia] = useState(null)
  const [error, setError] = useState('')
  const [saving, setSaving] = useState(false)
  const resource = attachmentId ? 'media_attachments/' + attachmentId : 'media_objects/' + id

  useEffect(() => {
    if (!(attachmentId ? /^\d+$/.test(attachmentId) : id && /^[\w-]+$/.test(id))) {
      setError(formatMessage('Invalid media attachment.'))
      return
    }
    const controller = new AbortController()
    fetch('/' + resource + '/info', {...defaultFetchOptions(), signal: controller.signal})
      .then(response => {
        if (!response.ok) throw new Error(response.statusText)
        return response.json()
      })
      .then(data => {
        setSubtitles(data.media_tracks.map(track => ({...track, file: {name: track.locale}})))
        setTitle(current => current || data.title)
        setMedia(data)
      })
      .catch(() => {
        if (!controller.signal.aborted) setError(formatMessage('Could not load media.'))
      })
    return () => controller.abort()
  }, [resource, id, attachmentId])

  async function save(event) {
    event.preventDefault()
    setSaving(true)
    try {
      if (media.can_add_captions && modified) {
        const upload = attachmentId ? saveClosedCaptionsForAttachment : saveClosedCaptions
        await upload(attachmentId || id, subtitles, CONSTANTS.CC_FILE_MAX_BYTES)
      }
      if (media.can_add_captions && title !== media.title) {
        const response = await fetch('/api/v1/' + resource + '?user_entered_title=' + encodeURIComponent(title), {
          ...defaultFetchOptions(), method: 'PUT',
        })
        if (!response.ok) throw new Error(response.statusText)
      }
      onSave({titleText: title, appliedWidth: Number(width), appliedHeight: Number(height), asLink})
    } catch {
      setError(formatMessage('Could not save media options.'))
      setSaving(false)
    }
  }

  const label = audio ? formatMessage('Audio Options') : formatMessage('Video Options')
  return (
    <Tray open placement="end" label={label} onDismiss={onDismiss} shouldContainFocus shouldReturnFocus mountNode={instuiPopupMountNodeFn}>
      <View as="div" padding="medium">
        <CloseButton placement="end" onClick={onDismiss} screenReaderLabel={formatMessage('Close')} />
        <Heading as="h2">{label}</Heading>
        {error && <p role="alert">{error}</p>}
        {!media && !error && <p role="status">{formatMessage('Loading')}</p>}
        {media && (
          <form onSubmit={save}>
            <TextInput renderLabel={formatMessage('Title')} value={title} onChange={(_, value) => setTitle(value)} />
            {!forBlockEditor && <label><input type="checkbox" checked={asLink} onChange={event => setAsLink(event.target.checked)} />{formatMessage('Display as link')}</label>}
            {!asLink && (
              <p>
                <label>{formatMessage('Width')} <input type="number" min="1" required value={width} onChange={event => setWidth(event.target.value)} /></label>
                <label>{formatMessage('Height')} <input type="number" min="1" required value={height} onChange={event => setHeight(event.target.value)} /></label>
              </p>
            )}
            {media.can_add_captions && (
              <fieldset>
                <legend>{formatMessage('Closed Captions/Subtitles')}</legend>
                <ClosedCaptionPanel
                  subtitles={subtitles}
                  updateSubtitles={next => {setModified(true); setSubtitles(next)}}
                  uploadMediaTranslations={Bridge.uploadMediaTranslations}
                  userLocale={Bridge.userLocale}
                  liveRegion={() => document.getElementById('flash_screenreader_holder')}
                />
              </fieldset>
            )}
            <Button type="submit" color="primary" disabled={saving || !title.trim()}>{formatMessage('Done')}</Button>
          </form>
        )}
      </View>
    </Tray>
  )
}
